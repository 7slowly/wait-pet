const cfg = { accentColor: '#5279D8', scale: 1, atlasPath: '', frameWidth: 192, frameHeight: 208, framesIdle: 6 };
let pointer = null;
function render() {
  const svg = document.getElementById('wsvg');
  const frame = document.getElementById('frame');
  if (cfg.atlasPath) { svg.style.display = 'none'; frame.style.display = 'block'; frame.style.objectFit = 'none'; frame.style.width = (cfg.frameWidth * cfg.framesIdle) + 'px'; frame.style.height = cfg.frameHeight + 'px'; frame.style.transformOrigin = '0 0'; frame.style.transform = `scale(${100 / cfg.frameWidth}, ${100 / cfg.frameHeight})`; frame.src = 'file://' + cfg.atlasPath.replace(/\\/g, '/'); }
  else { svg.style.display = 'block'; frame.style.display = 'none'; document.getElementById('body').setAttribute('fill', cfg.accentColor); }
}
window.waitpet.onConfig((c) => { Object.assign(cfg, c); render(); });
window.waitpet.onFrame((i) => { if (cfg.atlasPath) { const frame = document.getElementById('frame'); frame.style.marginLeft = (-i * cfg.frameWidth) + 'px'; } });
const pet = document.getElementById('pet');
pet.addEventListener('mousedown', (e) => { if (e.button !== 0) return; pointer = { x: e.screenX, y: e.screenY }; window.waitpet.send('drag-start', { pointer }); });
window.addEventListener('mousemove', (e) => { if (!pointer) return; const dx = e.screenX - pointer.x, dy = e.screenY - pointer.y; if (dx || dy) { window.waitpet.send('drag-move', { dx, dy, pointer }); pointer = { x: e.screenX, y: e.screenY }; } });
window.addEventListener('mouseup', () => { if (pointer) { pointer = null; window.waitpet.send('drag-end'); } });
pet.addEventListener('dblclick', () => window.waitpet.send('open-config'));
pet.addEventListener('click', () => { if (!document.body.dataset.dragged) window.waitpet.send('toggle-card'); });
document.body.addEventListener('mousedown', () => { document.body.dataset.dragged = ''; }, true);
window.addEventListener('mousemove', (e) => { if (pointer) document.body.dataset.dragged = '1'; });
window.waitpet.send('get-config');
render();
