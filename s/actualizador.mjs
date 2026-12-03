// Mide el actualizador automatico de una version instalada, como lo viviria el usuario: arranca la app (que busca
// actualizaciones sola al arrancar, actualizador::al_arrancar), y luego pide por el puente lo mismo que la app:
// actualizacion_estado y actualizacion_buscar. La parte nativa sale por proxy.mjs (solo edsitlab.github.io:443);
// WebView2 con el DNS cortado (no llega a produccion). Cierre con WM_CLOSE salvo que la app se cierre sola (instalando).
// Uso: node actualizador.mjs <exe> <salida.json> <puerto-cdp> <puerto-proxy>
import { spawn, execFileSync } from 'node:child_process';
import { writeFileSync } from 'node:fs';
const [exe, salida, pc, pp, regSinRastro] = process.argv.slice(2);
const PUERTO = Number(pc || 9334);
const PROXY = `http://127.0.0.1:${Number(pp || 8899)}`;
const env = {
  ...process.env,
  HTTPS_PROXY: PROXY, HTTP_PROXY: PROXY, ALL_PROXY: PROXY, https_proxy: PROXY, http_proxy: PROXY, all_proxy: PROXY, NO_PROXY: '', no_proxy: '',
  ...(regSinRastro ? { ULOX_SIN_RASTRO_REGISTRO: regSinRastro } : {}),
  WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS:
    `--remote-debugging-port=${PUERTO} --remote-allow-origins=* --host-resolver-rules="MAP * ~NOTFOUND , EXCLUDE localhost , EXCLUDE tauri.localhost , EXCLUDE ipc.localhost , EXCLUDE 127.0.0.1"`,
};
const r = { exe, inicio: new Date().toISOString(), peticiones_webview: [] };
const app = spawn(exe, [], { env, stdio: 'ignore' });
r.pid = app.pid;
let salio = null; app.on('exit', (c) => { salio = c; r.salio_en = new Date().toISOString(); });
const dormir = (ms) => new Promise((res) => setTimeout(res, ms));
let paginas = [];
for (let i = 0; i < 45 && salio === null; i++) {
  await dormir(1000);
  try { paginas = (await (await fetch(`http://127.0.0.1:${PUERTO}/json/list`)).json()).filter((x) => x.type === 'page'); if (paginas.length) break; } catch {}
}
if (!paginas.length) { r.error = `sin pagina CDP (app salio=${salio})`; writeFileSync(salida, JSON.stringify(r, null, 2)); try { execFileSync('taskkill', ['/F', '/IM', 'ulox-desktop.exe'], { stdio: 'ignore' }); } catch {} process.exit(3); }
const ws = new WebSocket(paginas[0].webSocketDebuggerUrl);
await new Promise((res) => (ws.onopen = res));
let n = 0; const pend = new Map();
ws.onmessage = (m) => { const d = JSON.parse(m.data);
  if (d.id && pend.has(d.id)) { pend.get(d.id)(d); pend.delete(d.id); }
  if (d.method === 'Network.requestWillBeSent') r.peticiones_webview.push(d.params.request.url.slice(0, 200)); };
ws.onclose = () => { for (const f of pend.values()) f({}); pend.clear(); };
const cdp = (method, params = {}) => new Promise((res) => { if (ws.readyState !== 1) return res({}); const id = ++n; pend.set(id, res); ws.send(JSON.stringify({ id, method, params })); });
const ev = async (e) => (await cdp('Runtime.evaluate', { expression: e, returnByValue: true, awaitPromise: true })).result?.result?.value;
const orden = (o) => ev(`(async()=>{try{return JSON.stringify(await Promise.race([window.__TAURI_INTERNALS__.invoke(${JSON.stringify(o)}),new Promise((_,j)=>setTimeout(()=>j("tiempo agotado 180 s"),180000))]))}catch(e){return "error: "+String(e).slice(0,200)}})()`);
await cdp('Network.enable');
await dormir(15000); // la busqueda de arranque corre sola en segundo plano
r.version = await ev('(async()=>{try{return await window.__TAURI_INTERNALS__.invoke("plugin:app|version")}catch(e){return "error: "+String(e).slice(0,120)}})()');
r.estado_tras_arranque = await orden('actualizacion_estado');
r.buscar = await orden('actualizacion_buscar');
r.estado_tras_buscar = await orden('actualizacion_estado');
r.titulo = await ev('document.title');
// Si el actualizador instalara, la app se cierra sola para lanzar el instalador: se espera hasta 90 s.
for (let i = 0; i < 90 && salio === null; i++) await dormir(1000);
if (salio !== null) { r.cierre = 'la app se cerro sola'; }
else {
  try { ws.close(); } catch {}
  r.cierre = 'WM_CLOSE';
  try { execFileSync('taskkill', ['/IM', 'ulox-desktop.exe'], { stdio: 'ignore' }); } catch {}
  for (let i = 0; i < 20 && salio === null; i++) await dormir(1000);
  if (salio === null) { r.cierre = 'forzado tras 20 s'; try { execFileSync('taskkill', ['/F', '/IM', 'ulox-desktop.exe'], { stdio: 'ignore' }); } catch {} await dormir(3000); }
}
r.rc_app = salio;
r.fin = new Date().toISOString();
writeFileSync(salida, JSON.stringify(r, null, 2));
console.log(JSON.stringify({ version: r.version, estado_tras_arranque: r.estado_tras_arranque, buscar: r.buscar, cierre: r.cierre }));
