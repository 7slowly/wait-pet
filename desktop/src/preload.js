const { contextBridge, ipcRenderer } = require('electron');
const send = (type, extra = {}) => ipcRenderer.send('waitpet:action', { type, ...extra });
contextBridge.exposeInMainWorld('waitpet', {
  send,
  onConfig: (cb) => ipcRenderer.on('waitpet:config', (_e, c) => cb(c)),
  onCard: (cb) => ipcRenderer.on('waitpet:card', (_e, c) => cb(c)),
  onFrame: (cb) => ipcRenderer.on('waitpet:frame', (_e, n) => cb(n)),
});
