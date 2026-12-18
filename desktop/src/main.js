// WaitPet desktop pet — Electron main process (Windows/Linux/macOS).
// Mirrors the native macOS app in ../Sources/WaitPet.
const { app, BrowserWindow, Tray, Menu, globalShortcut, ipcMain, screen, nativeImage, clipboard } = require('electron');
const path = require('node:path');
const fs = require('node:fs');

const SUPPORT_DIR = app.getPath('userData');
const CONFIG_PATH = path.join(SUPPORT_DIR, 'pet.json');
const WORDBOOK_PATH = path.join(SUPPORT_DIR, 'words.json');

const DEFAULT_CONFIG = {
  name: '小鲸灵', accentColor: '#5279D8', scale: 1.0, opacity: 1.0,
  alwaysOnTop: true, snapToEdges: true, draggable: true, clickShowsCard: true,
  idleTriggerSeconds: 0, hotkeyEnabled: true, hotkey: 'CommandOrControl+Alt+V',
  atlasPath: '', frameWidth: 192, frameHeight: 208, framesIdle: 6,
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
function sendCard() { if (cardWin && !cardWin.isDestroyed()) cardWin.webContents.send('waitpet:card', { entry: currentEntry(), language, mode, index: currentIndex, total: list().length, typing, notice: '' }); }

// ---------- windows ----------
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
  petWin.loadFile(path.join(__dirname, 'pet.html'));
  petWin.once('ready-to-show', () => { petWin.showInactive(); petWin.webContents.send('waitpet:config', config); });
  petWin.on('closed', () => { petWin = null; });
}
function createCardWindow() {
  cardWin = new BrowserWindow({
    width: 300, height: 236, frame: false, transparent: true, resizable: false, show: false,
    alwaysOnTop: true, skipTaskbar: true, hasShadow: false, focusable: true,
    webPreferences: { preload: path.join(__dirname, 'preload.js'), contextIsolation: true, nodeIntegration: false },
  });
  cardWin.loadFile(path.join(__dirname, 'card.html'));
  cardWin.on('close', (e) => { if (!app.isQuitting) { e.preventDefault(); hideCard(); } });
  cardWin.on('blur', () => { typing.revealed = false; sendCard(); });
}
function showCard() {
  if (cardVisible) { refreshCard(); return; }
  const pf = petWin.getBounds();
  const cw = 300, ch = 236;
  let x = Math.round(pf.x + pf.width / 2 - cw / 2);
  let y = Math.round(pf.y - ch + 24);
  const area = screen.getDisplayMatching(pf).workArea;
  x = Math.min(Math.max(x, area.x + 8), area.x + area.width - cw - 8);
  y = Math.min(Math.max(y, area.y + 8), area.y + area.height - ch - 8);
  cardWin.setBounds({ x, y, width: cw, height: ch });
  cardVisible = true;
  refreshCard();
  cardWin.show();
  cardWin.focus();
}
function hideCard() { cardVisible = false; if (cardWin && !cardWin.isDestroyed()) cardWin.hide(); if (petWin && !petWin.isDestroyed()) petWin.showInactive(); }
function toggleCard() { if (cardVisible) hideCard(); else showCard(); }

function applyConfig() {
  if (petWin && !petWin.isDestroyed()) {
    const b = petWin.getBounds(); const size = Math.round(112 * config.scale);
    petWin.setBounds({ x: b.x, y: b.y, width: size, height: size });
    petWin.setOpacity(config.opacity);
    petWin.setAlwaysOnTop(config.alwaysOnTop, 'floating');
    petWin.webContents.send('waitpet:config', config);
  }
  registerHotkey();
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

// ---------- tray & menu ----------
function buildTray() {
  const icon = nativeImage.createFromPath(path.join(__dirname, '..', 'assets', 'trayTemplate.png'));
  tray = new Tray(icon.resize({ width: 18, height: 18 }));
  tray.setToolTip('WaitPet — 点击宠物开始拼写');
  tray.setContextMenu(Menu.buildFromTemplate([
    { label: '显示 / 隐藏单词卡', click: toggleCard },
    { type: 'separator' },
    { label: '单词模式', type: 'radio', checked: mode === 'word', click: () => switchMode('word') },
    { label: '口语模式', type: 'radio', checked: mode === 'phrase', click: () => switchMode('phrase') },
    { type: 'separator' },
    { label: '重新加载词库', click: reloadWordbook },
    { label: '打开配置目录', click: () => require('electron').shell.openPath(SUPPORT_DIR) },
    { label: '退出 WaitPet', click: () => { app.isQuitting = true; app.quit(); } },
  ]));
  tray.on('click', toggleCard);
}
function switchMode(next) { if (next === mode) return; mode = next; refreshCard(); broadcastConfig(); }

// ---------- ipc ----------
function registerIpc() {
  ipcMain.on('waitpet:action', (_event, action) => {
    switch (action && action.type) {
      case 'toggle-card': toggleCard(); break;
      case 'hide-card': hideCard(); break;
      case 'show-card': showCard(); break;
      case 'type': typeChar(action.char); break;
      case 'erase': eraseChar(); break;
      case 'clear': resetTyping(); sendCard(); break;
      case 'peek': togglePeek(); break;
      case 'language': language = language === 'zh' ? 'both' : language === 'both' ? 'en' : 'zh'; sendCard(); break;
      case 'mode': switchMode(action.mode); break;
      case 'refresh': reloadWordbook(); break;
      case 'open-config': require('electron').shell.openPath(SUPPORT_DIR); break;
      case 'activity': lastActivity = Date.now(); idleFired = false; break;
      case 'drag-start': dragging = action.pointer; break;
      case 'drag-move': if (dragging && petWin) { const b = petWin.getBounds(); petWin.setBounds({ x: Math.round(b.x + action.dx), y: Math.round(b.y + action.dy), width: b.width, height: b.height }); dragging = action.pointer; } break;
      case 'drag-end': if (dragging && config.snapToEdges && petWin) { const b = petWin.getBounds(); const area = screen.getDisplayMatching(petWin.getBounds()).workArea; const leftX = area.x + 12, rightX = area.x + area.width - b.width - 12; const x = Math.abs(b.x - leftX) < Math.abs(b.x - rightX) ? leftX : rightX; petWin.setBounds({ x, y: Math.min(Math.max(b.y, area.y + 12), area.y + area.height - b.height - 12), width: b.width, height: b.height }); } dragging = null; break;
      case 'get-config': broadcastConfig(); sendCard(); break;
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
  if (String(ch).toLowerCase() === target[pos].toLowerCase()) {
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
  frameTimer = setInterval(() => { frameIndex = (frameIndex + 1) % Math.max(1, config.framesIdle); if (petWin && !petWin.isDestroyed()) petWin.webContents.send('waitpet:frame', frameIndex); }, 160);
  idleTimer = setInterval(idleTick, 1000);
});

function recalibrate() {
  deck = { order: shuffle([...Array(list().length).keys()]), position: 0 };
  currentIndex = 0;
  resetTyping();
}

app.on('window-all-closed', () => { /* tray app keeps running */ });
app.on('will-quit', () => { globalShortcut.unregisterAll(); clearInterval(frameTimer); clearInterval(idleTimer); });
