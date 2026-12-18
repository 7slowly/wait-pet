// Opt-in "new message" awareness for the Electron build. Metadata only.
// Windows: read visible window TITLES via PowerShell and extract badge-like numbers.
// Never reads message text, chat databases, notifications or network traffic.
// macOS/Linux: no watcher (the native macOS app uses Accessibility instead).
const { execFile } = require('node:child_process');

const PS_COMMAND = "Get-Process | Where-Object { $_.MainWindowTitle -ne '' } | Select-Object -ExpandProperty MainWindowTitle | ConvertTo-Json -Compress";
let timer = null;
let lastTotal = 0;

function badge(title) {
  const patterns = [/\((\d{1,3})\)/, /（(\d{1,3})）/, /\[(\d{1,3})\]/, /未读\s*(\d{1,3})/, /(\d{1,3})\s*条未读/];
  for (const re of patterns) { const m = title.match(re); if (m) return parseInt(m[1], 10) || 0; }
  return 0;
}

function titlesFromWindows(stdout) {
  try {
    const parsed = JSON.parse(stdout.trim() || "null");
    if (Array.isArray(parsed)) return parsed.filter((x) => typeof x === "string");
    return typeof parsed === "string" ? [parsed] : [];
  } catch { return stdout.split(/\r?\n/).filter(Boolean); }
}

function start(config, onChange) {
  stop();
  if (!config.unreadWatcherEnabled || process.platform !== "win32") return false;
  const names = String(config.unreadApps || "").split(",").map((s) => s.trim().toLowerCase()).filter(Boolean);
  if (!names.length) return false;
  const seconds = Math.min(60, Math.max(2, Number(config.unreadPollSeconds) || 3));
  const tick = () => {
    execFile("powershell.exe", ["-NoProfile", "-NonInteractive", "-Command", PS_COMMAND],
      { timeout: 6000, windowsHide: true, maxBuffer: 512 * 1024 }, (err, stdout) => {
        if (err) return;
        let total = 0;
        for (const title of titlesFromWindows(stdout || "")) {
          const low = title.toLowerCase();
          if (names.some((n) => low.includes(n))) total += badge(title);
        }
        const hasNew = total > lastTotal;
        lastTotal = total;
        onChange(total, hasNew);
      });
  };
  timer = setInterval(tick, seconds * 1000);
  tick();
  return true;
}

function stop() { if (timer) clearInterval(timer); timer = null; lastTotal = 0; }

module.exports = { start, stop, badge };
