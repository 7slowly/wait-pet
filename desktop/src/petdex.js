// Petdex (petdex.dev) pet package support for the Electron build.
// Package = pet.json + spritesheet.{webp,png}, 8x9 or v2 8x11 grid of 192x208 frames.
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const MANIFEST_URL = 'https://petdex.dev/api/manifest';
const REFERER = 'https://petdex.dev/';
const STATES = ['idle', 'running-right', 'running-left', 'waving', 'jumping', 'failed', 'waiting', 'running', 'review'];
const DEFAULT_FRAMES = [6, 8, 8, 4, 5, 8, 6, 6, 6];
const CELL_W = 192, CELL_H = 208;

function imageSize(buffer) {
  // PNG IHDR
  if (buffer.length >= 24 && buffer.subarray(1, 4).toString() === 'PNG') {
    return { width: buffer.readUInt32BE(16), height: buffer.readUInt32BE(20) };
  }
  // WebP RIFF: VP8 (lossy), VP8L (lossless), VP8X (extended)
  if (buffer.length >= 30 && buffer.subarray(0, 4).toString() === 'RIFF' && buffer.subarray(8, 12).toString() === 'WEBP') {
    const chunk = buffer.subarray(12, 16).toString();
    if (chunk === 'VP8 ') return { width: buffer.readUInt16LE(26) & 0x3fff, height: buffer.readUInt16LE(28) & 0x3fff };
    if (chunk === 'VP8L') {
      const bits = buffer.readUInt32LE(21);
      return { width: (bits & 0x3fff) + 1, height: ((bits >> 14) & 0x3fff) + 1 };
    }
    if (chunk === 'VP8X') {
      return { width: buffer.readUIntLE(24, 3) + 1, height: buffer.readUIntLE(27, 3) + 1 };
    }
  }
  return null;
}

function roots(supportDir, extra) {
  const home = os.homedir();
  const list = [path.join(home, '.codex', 'pets'), path.join(home, '.petdex', 'pets'), path.join(supportDir, 'pets')];
  if (extra) list.push(extra);
  return list;
}

function petInfo(dir) {
  try {
    const meta = JSON.parse(fs.readFileSync(path.join(dir, 'pet.json'), 'utf8'));
    let sheet = path.join(dir, meta.spritesheetPath || 'spritesheet.webp');
    if (!fs.existsSync(sheet)) {
      for (const name of ['spritesheet.webp', 'spritesheet.png']) {
        const candidate = path.join(dir, name);
        if (fs.existsSync(candidate)) { sheet = candidate; break; }
      }
    }
    if (!fs.existsSync(sheet)) return null;
    const size = imageSize(fs.readFileSync(sheet));
    if (!size || size.width < CELL_W || size.height < CELL_H) return null;
    const columns = Math.max(1, Math.floor(size.width / CELL_W));
    const rows = Math.max(1, Math.floor(size.height / CELL_H));
    const frames = [];
    for (let i = 0; i < rows; i += 1) frames.push(Math.min(columns, DEFAULT_FRAMES[i] || columns));
    return {
      slug: meta.id || path.basename(dir), name: meta.displayName || path.basename(dir),
      sheetPath: sheet, columns, rows, frameWidth: CELL_W, frameHeight: CELL_H, frames,
    };
  } catch { return null; }
}

function installedSlugs(supportDir, extra) {
  const found = new Set();
  for (const root of roots(supportDir, extra)) {
    try {
      for (const entry of fs.readdirSync(root, { withFileTypes: true })) {
        if (entry.isDirectory() && petInfo(path.join(root, entry.name))) found.add(entry.name);
      }
    } catch { /* missing root */ }
  }
  return [...found].sort();
}

function loadPet(slug, supportDir, extra) {
  for (const root of roots(supportDir, extra)) {
    const pet = petInfo(path.join(root, slug));
    if (pet) return pet;
  }
  return null;
}

function stateRow(state, pet) {
  const i = STATES.indexOf(state);
  return Math.min(i < 0 ? 0 : i, pet.rows - 1);
}
function frameCount(state, pet) {
  const row = stateRow(state, pet);
  return pet.frames[row] || pet.columns;
}

async function fetchBuffer(url, timeoutMs = 20000) {
  const res = await fetch(url, { headers: { Referer: REFERER }, signal: AbortSignal.timeout(timeoutMs) });
  if (!res.ok) throw new Error(`HTTP ${res.status}: ${url}`);
  return Buffer.from(await res.arrayBuffer());
}

async function manifest(supportDir, force = false) {
  const cache = path.join(supportDir, 'petdex-manifest.json');
  if (!force) {
    try { return JSON.parse(fs.readFileSync(cache, 'utf8')); } catch { /* fetch */ }
  }
  const data = await fetchBuffer(MANIFEST_URL, 15000);
  const value = JSON.parse(data.toString('utf8'));
  fs.mkdirSync(supportDir, { recursive: true });
  fs.writeFileSync(cache, data);
  return value;
}

async function installSlug(slug, supportDir) {
  const clean = String(slug || '').trim();
  if (!clean) throw new Error('slug 不能为空');
  const list = (await manifest(supportDir)).pets || [];
  const entry = list.find((p) => p.slug === clean);
  if (!entry || !entry.spritesheetUrl) throw new Error(`manifest 里找不到 slug: ${clean}`);
  const dir = path.join(supportDir, 'pets', clean);
  fs.mkdirSync(dir, { recursive: true });
  const ext = entry.spritesheetUrl.endsWith('.png') ? 'png' : 'webp';
  fs.writeFileSync(path.join(dir, `spritesheet.${ext}`), await fetchBuffer(entry.spritesheetUrl, 30000));
  let meta = { id: clean, displayName: entry.displayName, spriteVersionNumber: entry.spriteVersionNumber, spritesheetPath: `spritesheet.${ext}` };
  if (entry.petJsonUrl) {
    try { meta = { ...meta, ...JSON.parse((await fetchBuffer(entry.petJsonUrl)).toString('utf8')) }; } catch { /* keep minimal */ }
  }
  fs.writeFileSync(path.join(dir, 'pet.json'), JSON.stringify(meta, null, 2));
  const pet = petInfo(dir);
  if (!pet) throw new Error(`图集解析失败: ${dir}`);
  return pet;
}

function parseSlug(input) {
  const text = String(input || '').trim();
  if (!text) return null;
  const cmd = text.match(/install\s+([a-z0-9][a-z0-9_-]*)/);
  if (cmd) return cmd[1];
  const url = text.match(/petdex\.dev\/(?:pets|install)\/([a-z0-9][a-z0-9_-]*)/);
  if (url) return url[1];
  return /^[a-z0-9][a-z0-9_-]*$/.test(text) ? text : null;
}

function installLocal(dir, supportDir) {
  const pet = petInfo(dir);
  if (!pet) throw new Error('目录里找不到 pet.json 或可解码的 spritesheet');
  return { pet, dir: path.dirname(dir), slug: path.basename(dir) };
}

module.exports = { STATES, DEFAULT_FRAMES, CELL_W, CELL_H, imageSize, roots, petInfo,
  installedSlugs, loadPet, stateRow, frameCount, manifest, installSlug, installLocal, parseSlug };
