const $ = (id) => document.getElementById(id);
function status(text) { $('status').textContent = text; }
window.waitpet.onImportStatus((s) => status(s.text));
window.waitpet.onConfig((c) => { $('slug').placeholder = '例如 boba，当前：' + (c.petdexSlug || '无'); });
window.waitpet.onPetdexList((s) => {
  const sel = $('select');
  sel.innerHTML = '<option value="">— 已安装 —</option>' + (s.slugs || []).map((x) => `<option value="${x}">${x}</option>`).join('');
  if (s.slugs && s.slugs.length) status('已安装 ' + s.slugs.length + ' 个宠物，可在上方切换或导入新的');
});
$('go').addEventListener('click', () => {
  const slug = $('slug').value.trim();
  if (!slug) { status('请输入 slug'); return; }
  status('正在从 petdex.dev 下载…');
  window.waitpet.send('petdex-install', { slug });
});
$('local').addEventListener('click', () => window.waitpet.send('petdex-choose-local'));
$('select').addEventListener('change', () => {
  const slug = $('select').value;
  if (slug) window.waitpet.send('petdex-select', { slug });
});
$('close').addEventListener('click', () => window.waitpet.send('close-import'));
window.waitpet.send('get-config');
window.waitpet.send('petdex-list');