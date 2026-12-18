// WaitPet desktop pet — Electron main process (Windows/Linux/macOS).
// Mirrors the native macOS app in ../Sources/WaitPet.
const { app, BrowserWindow, Tray, Menu, globalShortcut, ipcMain, screen, nativeImage, dialog, shell } = require('electron');
const path = require('node:path');
const fs = require('node:fs');
const { execSync } = require('node:child_process');
const petdex = require('./petdex.js');
const unread = require('./unread.js');
const quotes = require('./quotes.js');

// ---- Never coexist with the installed native app or another dev instance ----
// Duplicate tray icons were caused by a leftover `npm run start` process plus
// /Applications/WaitPet.app. Refuse to start in both cases.
if (!app.requestSingleInstanceLock()) {
  console.warn('[waitpet] another Electron instance is already running; exiting');
  process.exit(0);
}
function nativeAppRunning() {
  if (process.platform !== 'darwin') return false;
  try {
    const out = execSync('pgrep -f "/Applications/WaitPet.app/Contents/MacOS/WaitPet" || true', { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] });
    return out.trim().split(/\s+/).some(Boolean);
  } catch { return false; }
}
if (nativeAppRunning() && process.env.WAITPET_ALLOW_DEV !== '1') {
  console.warn('[waitpet] native WaitPet.app is running; dev build will not start (avoids duplicate tray icons). Exit WaitPet from the menu bar first, or set WAITPET_ALLOW_DEV=1 to override.');
  process.exit(0);
}
// Smoke tests set this so they never add a menu-bar icon at all.
const NO_TRAY = process.env.WAITPET_TEST_NO_TRAY === '1';

const SUPPORT_DIR = app.getPath('userData');
const CONFIG_PATH = path.join(SUPPORT_DIR, 'pet.json');
const WORDBOOK_PATH = path.join(SUPPORT_DIR, 'words.json');

const DEFAULT_CONFIG = {
  name: '小鲸灵', accentColor: '#5279D8', scale: 1.0, opacity: 1.0,
  alwaysOnTop: true, snapToEdges: true, draggable: true, clickShowsCard: true,
  idleTriggerSeconds: 0, hotkeyEnabled: true, hotkey: 'CommandOrControl+Alt+V',
  atlasPath: '', frameWidth: 192, frameHeight: 208, framesIdle: 6,
  petdexSlug: '', petdexDir: '',
  unreadWatcherEnabled: false, unreadApps: '企业微信,微信,WeChat,WeCom', unreadPollSeconds: 3,
  petdexAutoSwitch: true,
  quoteWatcherEnabled: false, watchlist: 'sh588000,sh512480,sz159949', quotePollSeconds: 60, selectedQuote: '',
  alertPercent: 2.0, quoteTradingHoursOnly: true, westockPath: '',
};

let config = { ...DEFAULT_CONFIG };
let tray = null;
let petWin = null;
let cardWin = null;
let cardVisible = false;
let wordbook = { words: [], phrases: [] };
let mode = 'word';
let language = 'zh';
let deck = { order: [], position: 0 };
let currentIndex = 0;
let typing = { target: '', typed: 0, revealed: false, completed: false };
let frameIndex = 0;
let frameTimer = null;
let idleTimer = null;
let lastActivity = Date.now();
let idleFired = false;
let dragging = null;
let petdexPet = null;
let petState = 'idle';
let stateReset = null;
let importWin = null;
let badgeWin = null;

// ---------- config ----------
function ensureDirs() { fs.mkdirSync(SUPPORT_DIR, { recursive: true }); }

function readConfig() {
  try {
    const raw = JSON.parse(fs.readFileSync(CONFIG_PATH, 'utf8'));
    return clampConfig({ ...DEFAULT_CONFIG, ...raw });
  } catch { return { ...DEFAULT_CONFIG }; }
}
function clampConfig(c) {
  return {
    ...c,
    scale: Math.min(2, Math.max(0.5, Number(c.scale) || 1)),
    opacity: Math.min(1, Math.max(0.3, Number(c.opacity) || 1)),
    idleTriggerSeconds: Math.min(3600, Math.max(0, Number(c.idleTriggerSeconds) || 0)),
    frameWidth: Math.min(1024, Math.max(16, parseInt(c.frameWidth, 10) || 192)),
    frameHeight: Math.min(1024, Math.max(16, parseInt(c.frameHeight, 10) || 208)),
    framesIdle: Math.min(32, Math.max(1, parseInt(c.framesIdle, 10) || 6)),
    unreadPollSeconds: Math.min(60, Math.max(2, Number(c.unreadPollSeconds) || 3)),
    quotePollSeconds: Math.min(600, Math.max(30, Number(c.quotePollSeconds) || 60)),
    alertPercent: Math.min(20, Math.max(0.1, Number(c.alertPercent) || 2)),
  };
}
function saveConfig(next) {
  config = clampConfig({ ...config, ...next });
  ensureDirs();
  try { fs.writeFileSync(CONFIG_PATH, JSON.stringify(config, null, 2)); } catch (e) { console.warn('[waitpet] save config failed', e); }
  applyConfig();
  broadcastConfig();
}
function broadcastConfig() {
  for (const win of BrowserWindow.getAllWindows()) {
    if (!win.isDestroyed() && win.webContents) win.webContents.send('waitpet:config', config);
  }
}

// ---------- wordbook ----------
function readWordbook() {
  const candidates = [WORDBOOK_PATH, path.join(process.resourcesPath || '', 'words.json'), path.join(__dirname, '..', 'assets', 'words.json')];
  let words = [], phrases = [];
  for (const file of candidates) {
    try {
      const data = JSON.parse(fs.readFileSync(file, 'utf8'));
      if (Array.isArray(data)) { words = normalize(data); }
      else { if (Array.isArray(data.words)) words = normalize(data.words); if (Array.isArray(data.phrases)) phrases = normalize(data.phrases); }
      if (words.length) break;
    } catch { /* next */ }
  }
  // Phrases may live in a separate sibling file.
  if (!phrases.length) {
    for (const file of [path.join(process.resourcesPath || '', 'phrases.json'), path.join(__dirname, '..', 'assets', 'phrases.json')]) {
      try { const data = JSON.parse(fs.readFileSync(file, 'utf8')); phrases = normalize(Array.isArray(data) ? data : data.phrases || []); if (phrases.length) break; } catch { /* next */ }
    }
  }
  return { words, phrases };
}
function normalize(list) {
  return (Array.isArray(list) ? list : []).map((x) => {
    if (Array.isArray(x)) return { word: String(x[0] || ''), zh: String(x[1] || ''), en: String(x[2] || '') };
    if (x && typeof x === 'object') return { word: String(x.word || x.name || ''), zh: Array.isArray(x.trans) ? x.trans.join('；') : String(x.zh || ''), en: String(x.en || '') };
    return { word: String(x || ''), zh: '', en: '' };
  }).filter((x) => x.word);
}
function installFirstRunWordbook() {
  ensureDirs();
  if (fs.existsSync(WORDBOOK_PATH)) return;
  const words = readFirstRunPart('words.json');
  const phrases = readFirstRunPart('phrases.json');
  if (!words.length && !phrases.length) return;
  fs.writeFileSync(WORDBOOK_PATH, JSON.stringify({ words, phrases }, null, 2));
}
function readFirstRunPart(name) {
  for (const file of [path.join(process.resourcesPath || '', name), path.join(__dirname, '..', 'assets', name), path.join(__dirname, '..', '..', 'Resources', name)]) {
    try { const data = JSON.parse(fs.readFileSync(file, 'utf8')); return normalize(Array.isArray(data) ? data : data[name.replace('.json', '')] || []); } catch { /* next */ }
  }
  return [];
}
function reloadWordbook() {
  wordbook = readWordbook();
  deck = { order: shuffle([...Array(wordbook.words.length).keys()]), position: 0 };
  currentIndex = 0;
  refreshCard();
}
function shuffle(arr) { for (let i = arr.length - 1; i > 0; i--) { const j = Math.floor(Math.random() * (i + 1)); [arr[i], arr[j]] = [arr[j], arr[i]]; } return arr; }

// ---------- card state ----------
function list() { return mode === 'phrase' ? wordbook.phrases : wordbook.words; }
function currentEntry() { const l = list(); if (!l.length) return null; return l[currentIndex % l.length]; }
function resetTyping() { const e = currentEntry(); typing = { target: e ? e.word : '', typed: 0, revealed: false, completed: false }; }
function refreshCard() { resetTyping(); if (!deck.order.length || deck.order.length !== list().length) { deck = { order: shuffle([...Array(list().length).keys()]), position: 0 }; currentIndex = 0; } sendCard(); }
function sendCard() { if (cardWin && !cardWin.isDestroyed()) cardWin.webContents.send('waitpet:card', { entry: currentEntry(), language, mode, index: currentIndex, total: list().length, typing, notice: '', quotes: lastQuotes, quoteWatcherEnabled: config.quoteWatcherEnabled, selectedQuote: config.selectedQuote }); }

// ---------- windows ----------
// A tray app keeps running after its windows die (GPU/renderer crash, closed helper).
// Recreate them on demand instead of letting showCard throw on a null petWin.
function ensureWindows() {
  if (!petWin || petWin.isDestroyed()) createPetWindow();
  if (!cardWin || cardWin.isDestroyed()) createCardWindow();
  if (petWin && !petWin.isDestroyed()) applyPet();
  return !!(petWin && !petWin.isDestroyed() && cardWin && !cardWin.isDestroyed());
}

function createPetWindow() {
  const size = Math.round(112 * config.scale);
  const display = screen.getPrimaryDisplay().workArea;
  const x = display.x + display.width - size - 40;
  const y = display.y + display.height - size - 60;
  petWin = new BrowserWindow({
    width: size, height: size, x, y, resizable: false, frame: false, transparent: true,
    alwaysOnTop: config.alwaysOnTop, skipTaskbar: true, hasShadow: false, acceptFirstMouse: true,
    show: false, backgroundColor: '#00000000', focusable: false,
    webPreferences: { preload: path.join(__dirname, 'preload.js'), contextIsolation: true, nodeIntegration: false },
  });
  petWin.setIgnoreMouseEvents(false);
  if (process.platform === 'darwin') petWin.setVisibleOnAllWorkspaces(true, { visibleOnFullScreen: true });
  petWin.loadFile(path.join(__dirname, 'pet.html'));
  petWin.once('ready-to-show', () => {
    if (!petWin || petWin.isDestroyed()) return;
    petWin.showInactive();
    petWin.webContents.send('waitpet:config', config);
    broadcastPet();
  });
  petWin.on('closed', () => { petWin = null; });
}
function createCardWindow() {
  cardWin = new BrowserWindow({
    width: 300, height: 236, frame: false, transparent: true, resizable: false, show: false,
    alwaysOnTop: true, skipTaskbar: true, hasShadow: false, focusable: true,
    webPreferences: { preload: path.join(__dirname, 'preload.js'), contextIsolation: true, nodeIntegration: false },
  });
  if (process.platform === 'darwin') cardWin.setVisibleOnAllWorkspaces(true, { visibleOnFullScreen: true });
  cardWin.loadFile(path.join(__dirname, 'card.html'));
  cardWin.on('close', (e) => { if (!app.isQuitting) { e.preventDefault(); hideCard(); } });
  cardWin.on('blur', () => { typing.revealed = false; sendCard(); });
}
function showCard() {
  if (cardVisible) { refreshCard(); return; }
  try {
    if (!ensureWindows()) return;
    const pf = petWin.getBounds();
    const cw = 300, ch = 236;
    let x = Math.round(pf.x + pf.width / 2 - cw / 2);
    let y = Math.round(pf.y - ch + 24);
    const area = screen.getDisplayMatching(pf).workArea;
    x = Math.min(Math.max(x, area.x + 8), area.x + area.width - cw - 8);
    y = Math.min(Math.max(y, area.y + 8), area.y + area.height - ch - 8);
    cardWin.setBounds({ x, y, width: cw, height: ch });
    cardVisible = true;
    setState('waiting');
    refreshCard();
    cardWin.show();
    cardWin.focus();
  } catch (error) {
    console.error('[waitpet] showCard failed:', error);
  }
}
function hideCard() { cardVisible = false; if (cardWin && !cardWin.isDestroyed()) cardWin.hide(); if (petWin && !petWin.isDestroyed()) petWin.showInactive(); flashState('review'); }
function toggleCard() { if (cardVisible) hideCard(); else showCard(); }

function applyConfig() {
  if (petWin && !petWin.isDestroyed()) {
    const b = petWin.getBounds(); const size = Math.round(112 * config.scale);
    petWin.setBounds({ x: b.x, y: b.y, width: size, height: size });
    petWin.setOpacity(config.opacity);
    petWin.setAlwaysOnTop(config.alwaysOnTop, 'pop-up-menu');
    if (process.platform === 'darwin') petWin.setVisibleOnAllWorkspaces(config.alwaysOnTop, { visibleOnFullScreen: true });
    petWin.webContents.send('waitpet:config', config);
  }
  registerHotkey();
  applyPet();
  unread.start(config, unreadChanged);
  quotes.start(config, quotesChanged);
  updateQuoteBadge();
}

// ---------- Petdex pet & nine animation states ----------
function applyPet() {
  petdexPet = config.petdexSlug ? petdex.loadPet(config.petdexSlug, SUPPORT_DIR, config.petdexDir) : null;
  broadcastPet();
}
function broadcastPet() {
  const payload = petdexPet ? {
    sheetPath: petdexPet.sheetPath, columns: petdexPet.columns, rows: petdexPet.rows,
    frameWidth: petdexPet.frameWidth, frameHeight: petdexPet.frameHeight,
    frames: petdexPet.frames, row: petdex.stateRow(petState, petdexPet),
    frameCount: petdex.frameCount(petState, petdexPet), legacyStrip: false,
  } : { legacyStrip: true, atlasPath: config.atlasPath, frameWidth: config.frameWidth,
        frameHeight: config.frameHeight, frames: config.framesIdle };
  if (petWin && !petWin.isDestroyed()) petWin.webContents.send('waitpet:pet', payload);
}
function setState(next) {
  petState = next;
  broadcastPet();
}
function flashState(next) {
  clearTimeout(stateReset);
  setState(next);
  stateReset = setTimeout(() => setState(cardVisible ? 'waiting' : 'idle'), 1300);
}
function createImportWindow() {
  if (importWin && !importWin.isDestroyed()) { importWin.focus(); return; }
  importWin = new BrowserWindow({
    width: 420, height: 420, resizable: false, title: '导入 Petdex 宠物',
    webPreferences: { preload: path.join(__dirname, 'preload.js'), contextIsolation: true, nodeIntegration: false },
  });
  importWin.loadFile(path.join(__dirname, 'import.html'));
  importWin.on('closed', () => { importWin = null; });
}
function importStatus(text) { if (importWin && !importWin.isDestroyed()) importWin.webContents.send('waitpet:import-status', { text }); }
async function doInstallSlug(input) {
  const slug = petdex.parseSlug(input);
  if (!slug) { importStatus('无法识别：请输入 slug、npx petdex install <slug> 或宠物页链接'); return; }
  try {
    importStatus('正在从 petdex.dev 下载…');
    const pet = await petdex.installSlug(slug, SUPPORT_DIR);
    saveConfig({ petdexSlug: pet.slug });
    applyPet();
    setState('waving');
    importStatus(`已导入 ${pet.name}（${pet.columns}×${pet.rows} 图集），已设为当前宠物`);
  } catch (e) { importStatus('导入失败：' + e.message); }
}
function registerHotkey() {
  globalShortcut.unregisterAll();
  if (process.platform === 'darwin') return; // Cmd+Alt+V collides with macOS defaults; use tray/click there
  if (config.hotkeyEnabled) { try { globalShortcut.register(config.hotkey, () => toggleCard()); } catch { /* ignore */ } }
}

// ---------- idle trigger ----------
function idleTick() {
  if (config.idleTriggerSeconds <= 0 || idleFired) return;
  // Electron has no idle API: rely on our own captured activity events from the renderer.
  if (Date.now() - lastActivity >= config.idleTriggerSeconds * 1000) { idleFired = true; showCard(); }
}

// ---------- New-message awareness (metadata only) ----------
function unreadChanged(total, hasNew) {
  if (tray) tray.setToolTip(total > 0 ? `WaitPet — 检测到 ${total} 条未读角标（只读窗口标题数字）` : 'WaitPet — 点击宠物开始拼写');
  if (hasNew) flashState('waving');
  else if (total === 0 && petState === 'waving') setState(cardVisible ? 'waiting' : 'idle');
}

// ---------- Auto-detect pets installed by `npx petdex install` ----------
let petdexScanTimer = null;
let knownPetdexSlugs = new Set();
function startPetdexScanner() {
  knownPetdexSlugs = new Set(petdex.installedSlugs(SUPPORT_DIR, config.petdexDir));
  if (petdexScanTimer) clearInterval(petdexScanTimer);
  petdexScanTimer = setInterval(() => {
    const slugs = new Set(petdex.installedSlugs(SUPPORT_DIR, config.petdexDir));
    const added = [...slugs].filter((s) => !knownPetdexSlugs.has(s));
    knownPetdexSlugs = slugs;
    if (!config.petdexAutoSwitch || !added.length) return;
    const newest = added[added.length - 1];
    saveConfig({ petdexSlug: newest });
    applyPet();
    setState('waving');
    if (tray) tray.setToolTip('WaitPet — 已自动切换到新宠物 ' + newest);
  }, 3000);
}

// ---------- Market watch (westock CLI) ----------
let lastQuotes = [];
function quotesChanged(quotesList, state) {
  lastQuotes = quotesList;
  if (cardVisible) sendCard();
  updateQuoteBadge();
  const strongest = quotesList.reduce((a, b) => Math.abs(b.changePercent) > Math.abs(a?.changePercent || 0) ? b : a, null);
  const focused = config.selectedQuote ? quotesList.find((q) => q.code === config.selectedQuote) : null;
  if (tray) {
    tray.setToolTip(focused ? '当前展示：' + focused.name + ' ' + focused.price.toFixed(3) + ' ' + (focused.changePercent >= 0 ? '+' : '') + focused.changePercent.toFixed(2) + '%' : (quotesList.length
      ? quotesList.map((q) => q.name + " " + q.price.toFixed(2) + " " + (q.changePercent >= 0 ? "+" : "") + q.changePercent.toFixed(2) + "%").join("  ·  ")
      : "WaitPet — 盯盘模式已开启（暂无行情）"));
    tray.setContextMenu(Menu.buildFromTemplate(trayTemplate()));
  }
  if (state) setState(state);
  else if (["jumping", "failed", "waving"].includes(petState)) setState(cardVisible ? "waiting" : "idle");
}

// ---------- Selected-quote badge above the pet ----------
function ensureQuoteBadge() {
  if (badgeWin && !badgeWin.isDestroyed()) return badgeWin;
  badgeWin = new BrowserWindow({ width: 230, height: 32, frame: false, transparent: true, resizable: false,
    alwaysOnTop: true, skipTaskbar: true, hasShadow: false, focusable: false, show: false, backgroundColor: '#00000000',
    webPreferences: { preload: path.join(__dirname, 'preload.js'), contextIsolation: true, nodeIntegration: false } });
  if (process.platform === 'darwin') badgeWin.setVisibleOnAllWorkspaces(true, { visibleOnFullScreen: true });
  badgeWin.loadFile(path.join(__dirname, 'badge.html'));
  return badgeWin;
}
function updateQuoteBadge() {
  const code = config.selectedQuote;
  if (!config.quoteWatcherEnabled || !code || !petWin || petWin.isDestroyed()) { if (badgeWin && !badgeWin.isDestroyed()) badgeWin.hide(); return; }
  const q = lastQuotes.find((x) => x.code === code);
  if (!q) { if (badgeWin && !badgeWin.isDestroyed()) badgeWin.hide(); return; }
  const win = ensureQuoteBadge();
  const b = petWin.getBounds();
  let x = Math.round(b.x + b.width / 2 - 115), y = Math.round(b.y - 40);
  const area = screen.getDisplayMatching(b).workArea;
  x = Math.min(Math.max(x, area.x + 8), area.x + area.width - 238);
  y = Math.min(Math.max(y, area.y + 8), area.y + area.height - 40);
  win.setBounds({ x, y, width: 230, height: 32 });
  const text = q.name + '  ' + q.price.toFixed(3) + '  ' + (q.changePercent >= 0 ? '+' : '') + q.changePercent.toFixed(2) + '%';
  win.webContents.send('waitpet:badge', { text });
  win.showInactive();
}

// ---------- tray & menu ----------
function trayTemplate() {
  return [
    { label: "显示 / 隐藏单词卡", click: toggleCard },
    { type: "separator" },
    { label: "单词模式", type: "radio", checked: mode === "word", click: () => switchMode("word") },
    { label: "口语模式", type: "radio", checked: mode === "phrase", click: () => switchMode("phrase") },
    { type: "separator" },
    { label: "行情快照（westock）", submenu: lastQuotes.length
      ? lastQuotes.map((q) => ({ label: q.name + "  " + q.price.toFixed(2) + "  " + (q.changePercent >= 0 ? "+" : "") + q.changePercent.toFixed(2) + "%" }))
      : [{ label: "开启盯盘模式后显示", enabled: false }] },
    { label: "盯盘模式（westock 行情）", type: "checkbox", checked: config.quoteWatcherEnabled, click: (item) => saveConfig({ quoteWatcherEnabled: item.checked }) },
    { label: "立即刷新行情", click: () => quotes.refresh() },
    { label: "新消息感应（只读窗口标题角标）", type: "checkbox", checked: config.unreadWatcherEnabled, click: (item) => saveConfig({ unreadWatcherEnabled: item.checked }) },
    { label: "自动切换到新安装的 Petdex 宠物", type: "checkbox", checked: config.petdexAutoSwitch, click: (item) => saveConfig({ petdexAutoSwitch: item.checked }) },
    { label: "打开 Codex 宠物目录", click: () => { const dir = path.join(require("node:os").homedir(), ".codex", "pets"); fs.mkdirSync(dir, { recursive: true }); shell.openPath(dir); } },
    { type: "separator" },
    { label: "重新加载词库", click: reloadWordbook },
    { label: "导入 Petdex 宠物…", click: createImportWindow },
    { label: "打开配置目录", click: () => shell.openPath(SUPPORT_DIR) },
    { label: "退出 WaitPet", click: () => { app.isQuitting = true; app.quit(); } },
  ];
}

function buildTray() {
  if (NO_TRAY) return;
  const icon = nativeImage.createFromPath(path.join(__dirname, '..', 'assets', 'trayTemplate.png'));
  tray = new Tray(icon.resize({ width: 18, height: 18 }));
  tray.setToolTip(process.env.WAITPET_ALLOW_DEV === '1' ? 'WaitPet (dev) — 点击宠物开始拼写' : 'WaitPet — 点击宠物开始拼写');
  tray.setContextMenu(Menu.buildFromTemplate(trayTemplate()));
  tray.on('click', () => { try { toggleCard(); } catch (error) { console.error('[waitpet] tray click failed:', error); } });
}
function switchMode(next) { if (next === mode) return; mode = next; refreshCard(); broadcastConfig(); }

// ---------- ipc ----------
function registerIpc() {
  ipcMain.on('waitpet:action', (_event, action) => {
    switch (action && action.type) {
      case 'toggle-card': toggleCard(); setState(cardVisible ? 'waiting' : 'idle'); break;
      case 'hide-card': hideCard(); break;
      case 'show-card': showCard(); break;
      case 'type': typeChar(action.char); break;
      case 'erase': eraseChar(); break;
      case 'clear': resetTyping(); sendCard(); break;
      case 'peek': togglePeek(); break;
      case 'language': language = language === 'zh' ? 'both' : language === 'both' ? 'en' : 'zh'; sendCard(); break;
      case 'mode': switchMode(action.mode); break;
      case 'refresh': reloadWordbook(); break;
      case 'open-config': shell.openPath(SUPPORT_DIR); break;
      case 'petdex-install': doInstallSlug(action.slug); break;
      case 'petdex-select': saveConfig({ petdexSlug: action.slug }); applyPet(); setState('waving'); broadcastConfig(); break;
      case 'petdex-list': {
        const slugs = petdex.installedSlugs(SUPPORT_DIR, config.petdexDir);
        if (importWin && !importWin.isDestroyed()) importWin.webContents.send('waitpet:petdex-list', { slugs });
        break;
      }
      case 'petdex-choose-local': {
        dialog.showOpenDialog({ properties: ['openDirectory'], title: '选择宠物目录' }).then(({ canceled, filePaths }) => {
          if (canceled || !filePaths.length) return;
          try {
            const found = petdex.installLocal(filePaths[0], SUPPORT_DIR);
            saveConfig({ petdexDir: found.dir, petdexSlug: found.slug });
            applyPet(); setState('waving');
            importStatus(`已导入本地宠物 ${found.pet.name}（${found.pet.columns}×${found.pet.rows} 图集）`);
          } catch (e) { importStatus('导入失败：' + e.message); }
        });
        break;
      }
      case 'close-import': if (importWin && !importWin.isDestroyed()) importWin.close(); break;
      case 'activity': lastActivity = Date.now(); idleFired = false; break;
      case 'drag-start': dragging = action.pointer; break;
      case 'drag-move': if (dragging && petWin) { const b = petWin.getBounds(); petWin.setBounds({ x: Math.round(b.x + action.dx), y: Math.round(b.y + action.dy), width: b.width, height: b.height }); setState(action.dx < 0 ? 'running-left' : 'running-right'); updateQuoteBadge(); dragging = action.pointer; } break;
      case 'select-quote': { const code = action.code; saveConfig({ selectedQuote: config.selectedQuote === code ? '' : code }); updateQuoteBadge(); if (cardVisible) sendCard(); } break;
      case 'drag-end': if (dragging && config.snapToEdges && petWin) { const b = petWin.getBounds(); const area = screen.getDisplayMatching(petWin.getBounds()).workArea; const leftX = area.x + 12, rightX = area.x + area.width - b.width - 12; const x = Math.abs(b.x - leftX) < Math.abs(b.x - rightX) ? leftX : rightX; petWin.setBounds({ x, y: Math.min(Math.max(b.y, area.y + 12), area.y + area.height - b.height - 12), width: b.width, height: b.height }); } dragging = null; break;
      case 'get-config': broadcastConfig(); broadcastPet(); sendCard(); break;
      default: break;
    }
  });
}

// ---------- typing logic ----------
function nextExpected(target, from) { let i = from; while (i < target.length && target[i] === ' ') i += 1; return i; }
function typeChar(ch) {
  if (!cardVisible || typing.revealed || typing.completed) return;
  const target = typing.target;
  const pos = nextExpected(target, typing.typed);
  if (pos >= target.length) return;
  const correct = String(ch).toLowerCase() === target[pos].toLowerCase();
  if (!correct) flashState('failed');
  if (correct) {
    let next = pos + 1;
    while (next < target.length && target[next] === ' ') next += 1;
    typing.typed = next;
    if (typing.typed >= target.length) {
      typing.completed = true;
      const count = list().length;
      deck.position = (deck.position + 1) % Math.max(1, count);
      if (deck.position === 0) deck.order = shuffle([...Array(count).keys()]);
      currentIndex = deck.order[deck.position % Math.max(1, count)] || 0;
      resetTyping();
      flashState('jumping');
    }
  } else { typing.typed = 0; }
  sendCard();
}
function eraseChar() { if (typing.completed) return; typing.revealed = false; let n = Math.max(0, typing.typed - 1); while (n > 0 && typing.target[n] === ' ') n -= 1; typing.typed = n; sendCard(); }
function togglePeek() { typing.revealed = !typing.revealed; typing.typed = 0; sendCard(); }

// ---------- app lifecycle ----------
app.whenReady().then(() => {
  ensureDirs();
  config = readConfig();
  installFirstRunWordbook();
  wordbook = readWordbook();
  recalibrate();
  createPetWindow();
  createCardWindow();
  buildTray();
  registerIpc();
  applyConfig();
  frameTimer = setInterval(() => {
    frameIndex += 1;
    const count = petdexPet ? petdex.frameCount(petState, petdexPet) : config.framesIdle;
    const frame = petdexPet ? Math.floor(frameIndex / 6) % Math.max(1, count) : frameIndex % Math.max(1, count);
    if (petWin && !petWin.isDestroyed()) petWin.webContents.send('waitpet:frame', frame);
  }, 160);
  idleTimer = setInterval(idleTick, 1000);
  startPetdexScanner();
});

function recalibrate() {
  deck = { order: shuffle([...Array(list().length).keys()]), position: 0 };
  currentIndex = 0;
  resetTyping();
}

app.on('window-all-closed', () => { setTimeout(() => { try { ensureWindows(); } catch (error) { console.error('[waitpet] window rebuild failed:', error); } }, 300); });
app.on('will-quit', () => { globalShortcut.unregisterAll(); clearInterval(frameTimer); clearInterval(idleTimer); if (petdexScanTimer) clearInterval(petdexScanTimer); unread.stop(); quotes.stop(); });

// Electron's default uncaught handler opens showErrorBox dialogs repeatedly.
// Log to a local file instead so a dead window never turns into a modal loop.
function logError(kind, error) {
  console.error('[waitpet] ' + kind + ':', error);
  try { fs.appendFileSync(path.join(SUPPORT_DIR, 'error.log'), new Date().toISOString() + ' ' + kind + ': ' + (error && error.stack ? error.stack : String(error)) + '\n'); } catch {}
}
process.on('uncaughtException', (error) => logError('uncaughtException', error));
process.on('unhandledRejection', (error) => logError('unhandledRejection', error));
