const cfg = { accentColor: '#5279D8', scale: 1 };
let pointer = null;
let pet = null;
let currentFrame = 0;
const $ = (id) => document.getElementById(id);

function petScale() {
  if (!pet) return 1;
  return Math.min(window.innerWidth / pet.frameWidth, window.innerHeight / pet.frameHeight);
}
function position() {
  if (!pet) return;
  const s = petScale();
  $('frame').style.backgroundPosition = `-${currentFrame * pet.frameWidth * s}px -${pet.row * pet.frameHeight * s}px`;
}
function render() {
  const svg = $('wsvg'), frame = $('frame');
  if (pet) {
    svg.style.display = 'none';
    frame.style.display = 'block';
    const s = petScale();
    frame.style.width = (pet.frameWidth * s) + 'px';
    frame.style.height = (pet.frameHeight * s) + 'px';
    frame.style.backgroundSize = `${pet.columns * pet.frameWidth * s}px ${pet.rows * pet.frameHeight * s}px`;
    frame.style.backgroundImage = 'url("file://' + pet.sheetPath.replace(/\\/g, '/') + '")';
    position();
  } else {
    svg.style.display = 'block';
    frame.style.display = 'none';
    $('body').setAttribute('fill', cfg.accentColor);
  }
}
window.waitpet.onConfig((c) => { Object.assign(cfg, c); });
window.waitpet.onPet((p) => {
  if (p && p.legacyStrip) {
    pet = p.atlasPath ? { sheetPath: p.atlasPath, columns: p.frames, rows: 1,
      frameWidth: p.frameWidth, frameHeight: p.frameHeight, row: 0, frameCount: p.frames } : null;
  } else { pet = p; }
  currentFrame = 0;
  render();
});
window.waitpet.onFrame((i) => { currentFrame = i; position(); });
window.addEventListener('resize', render);

const petEl = $('pet');
petEl.addEventListener('mousedown', (e) => { if (e.button !== 0) return; pointer = { x: e.screenX, y: e.screenY }; window.waitpet.send('drag-start', { pointer }); });
window.addEventListener('mousemove', (e) => { if (!pointer) return; const dx = e.screenX - pointer.x, dy = e.screenY - pointer.y; if (dx || dy) { window.waitpet.send('drag-move', { dx, dy, pointer }); pointer = { x: e.screenX, y: e.screenY }; } });
window.addEventListener('mouseup', () => { if (pointer) { pointer = null; window.waitpet.send('drag-end'); } });
petEl.addEventListener('dblclick', () => window.waitpet.send('open-config'));
petEl.addEventListener('click', () => { if (!document.body.dataset.dragged) window.waitpet.send('toggle-card'); });
document.body.addEventListener('mousedown', () => { document.body.dataset.dragged = ''; }, true);
window.addEventListener('mousemove', () => { if (pointer) document.body.dataset.dragged = '1'; });
window.waitpet.send('get-config');
render();
