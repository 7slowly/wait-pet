const cfg = { name: 'WaitPet' };
let state = null;
const $ = (id) => document.getElementById(id);
function esc(s) { return String(s).replace(/[&<>]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' }[c])); }
function render() {
  if (!state) return;
  document.querySelector('.card').classList.toggle('phrase', state.mode === 'phrase');
  $('progress').textContent = state.total ? `${state.index + 1} / ${state.total}` : '—';
  $('lang').textContent = state.language === 'zh' ? '中' : state.language === 'both' ? '双语' : 'EN';
  $('word-btn').classList.toggle('active', state.mode === 'word');
  $('phrase-btn').classList.toggle('active', state.mode === 'phrase');
  const entry = state.entry;
  if (!entry) { $('trans').style.display = 'none'; $('word').style.display = 'none'; $('hint').style.display = 'none'; const e = $('empty'); e.style.display = 'block'; e.textContent = '暂无词条：请检查词库文件'; return; }
  $('empty').style.display = 'none'; $('trans').style.display = 'flex'; $('word').style.display = 'flex'; $('hint').style.display = 'block';
  const gloss = state.language === 'zh' ? entry.zh : state.language === 'en' ? (entry.en || entry.zh) : (entry.en ? entry.zh + ' · ' + entry.en : entry.zh);
  $('trans').textContent = gloss;
  const t = state.typing; const chars = [...t.target];
  $('word').innerHTML = chars.map((ch, i) => {
    if (ch === ' ') return '<span class="char space"></span>';
    const visible = t.revealed || i < t.typed;
    const cls = ['char'];
    if (visible && i < t.typed && !t.revealed) cls.push('ok');
    if (visible && t.revealed) cls.push('reveal');
    if (i === t.typed && !t.revealed && !t.completed) cls.push('cursor');
    return `<span class="${cls.join(' ')}">${visible ? esc(ch) : ''}</span>`;
  }).join('');
}
window.waitpet.onCard((s) => { state = s; render(); });
window.waitpet.onConfig((c) => { Object.assign(cfg, c); });
const act = (type, extra) => window.waitpet.send(type, extra);
$('refresh').addEventListener('click', () => act('refresh'));
$('lang').addEventListener('click', () => act('language'));
$('close').addEventListener('click', () => act('hide-card'));
$('word-btn').addEventListener('click', () => act('mode', { mode: 'word' }));
$('phrase-btn').addEventListener('click', () => act('mode', { mode: 'phrase' }));
document.addEventListener('keydown', (e) => {
  if (e.key === 'Escape') { e.preventDefault(); act('hide-card'); return; }
  if (e.key === 'Tab') { e.preventDefault(); act('peek'); return; }
  if (e.key === 'Backspace' || e.key === 'Delete') { e.preventDefault(); act('erase'); return; }
  if (e.key === 'Enter') { e.preventDefault(); act('clear'); return; }
  if (e.key === ' ') { e.preventDefault(); return; }
  if (e.key.length === 1 && /[a-zA-Z'-]/.test(e.key)) { e.preventDefault(); act('type', { char: e.key }); }
});
window.addEventListener('mousemove', () => act('activity'));
window.addEventListener('keydown', () => act('activity'));
window.waitpet.send('get-config');
