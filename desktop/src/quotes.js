// Opt-in "watch the market" adapter over the westock CLI (腾讯自选股数据接口).
// Polls structured quotes and maps them to Petdex animation states. No trading,
// no credentials, no upload; outside A-share trading hours it stays silent.
const { execFile } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');

let timer = null;
let cliPath = null;
let lastAlertKey = '';
let current = null;

function resolveCLI(configured) {
  const home = os.homedir();
  const candidates = [configured, path.join(home, ".local", "bin", "westock"),
    "/opt/homebrew/bin/westock", "/usr/local/bin/westock", "/usr/bin/westock"];
  const envPath = process.env.PATH || '';
  for (const dir of envPath.split(path.delimiter)) candidates.push(path.join(dir, "westock"));
  for (const p of candidates) {
    try { if (p && fs.accessSync(p, fs.constants.X_OK) === undefined) return p; } catch {}
  }
  return null;
}

function isTradingHours() {
  const parts = new Intl.DateTimeFormat('en-US', { timeZone: 'Asia/Shanghai', weekday: 'short', hour: '2-digit', minute: '2-digit', hour12: false }).formatToParts(new Date());
  const get = (t) => parts.find((p) => p.type === t)?.value;
  const weekday = get("weekday");
  if (["Sat", "Sun"].includes(weekday)) return false;
  const minutes = (parseInt(get("hour"), 10) % 24) * 60 + parseInt(get("minute"), 10);
  return (minutes >= 555 && minutes <= 695) || (minutes >= 775 && minutes <= 910);
}

function parse(output) {
  const lines = String(output || "").split(/\r?\n/);
  if (lines.length < 3) return [];
  const cells = (line) => line.split("|").map((s) => s.trim());
  const headers = cells(lines[0]);
  const col = (name) => headers.indexOf(name);
  const ci = col("code"), ni = col("name"), pi = col("price"), cpi = col("change_percent");
  if ([ci, ni, pi, cpi].some((i) => i < 0)) return [];
  const vri = col("volume_ratio"), ti = col("time");
  const result = [];
  for (const line of lines.slice(2)) {
    const row = cells(line);
    if (row.length <= Math.max(ci, ni, pi, cpi)) continue;
    const code = row[ci];
    if (!["sh", "sz", "bj", "hk", "us"].some((p) => code.startsWith(p))) continue;
    result.push({
      code, name: row[ni], price: Number(row[pi]) || 0,
      changePercent: Number(row[cpi]) || 0,
      volumeRatio: vri >= 0 ? Number(row[vri]) || 0 : 0,
      time: ti >= 0 ? row[ti] || "" : "",
    });
  }
  return result;
}

function tick(force) {
  if (!current || !cliPath) return;
  const { config, onChange, threshold, codes } = current;
  if (!force && config.quoteTradingHoursOnly && !isTradingHours()) return;
  execFile(cliPath, ["quote", codes.join(",")], { timeout: 20000, maxBuffer: 2 * 1024 * 1024 }, (err, stdout) => {
    const quotes = err ? [] : parse(stdout);
    const strongest = quotes.reduce((a, b) => Math.abs(b.changePercent) > Math.abs(a?.changePercent || 0) ? b : a, null);
    let state = null;
    if (strongest) {
      if (strongest.changePercent >= threshold) state = "jumping";
      else if (strongest.changePercent <= -threshold) state = "failed";
      else if (Math.abs(strongest.changePercent) >= threshold / 2 || quotes.some((q) => q.volumeRatio >= 2.5)) state = "waving";
    }
    const key = quotes.map((q) => q.code + ":" + Math.round(q.changePercent * 100)).join("|");
    const alertKey = state ? key + "|" + state : "";
    const fired = !!state && alertKey !== lastAlertKey;
    lastAlertKey = alertKey;
    onChange(quotes, fired ? state : null);
  });
}

function start(config, onChange) {
  stop();
  if (!config.quoteWatcherEnabled) return false;
  const codes = String(config.watchlist || "").split(",").map((s) => s.trim()).filter(Boolean);
  cliPath = resolveCLI(config.westockPath || "");
  if (!codes.length || !cliPath) return false;
  current = { config, onChange, codes, threshold: Math.min(20, Math.max(0.1, Number(config.alertPercent) || 2)) };
  const seconds = Math.min(600, Math.max(30, Number(config.quotePollSeconds) || 60));
  timer = setInterval(() => tick(false), seconds * 1000);
  tick(false);
  return true;
}

function stop() { if (timer) clearInterval(timer); timer = null; lastAlertKey = ""; cliPath = null; current = null; }
function refresh() { tick(true); }

module.exports = { resolveCLI, isTradingHours, parse, start, stop, refresh };
