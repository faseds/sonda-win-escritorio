// Arranca la app instalada con la red de salida CORTADA y lee la pantalla de entrada por CDP. No toca produccion.
//  - WebView2: --host-resolver-rules MAP * ~NOTFOUND (solo quedan localhost, tauri.localhost, ipc.localhost, 127.0.0.1)
//  - lado Rust (reqwest/updater) y uloxsc: HTTP(S)_PROXY/ALL_PROXY a 127.0.0.1:9 (nada escucha: toda salida falla)
//  - cierre con WM_CLOSE (taskkill sin /F) y espera a que salga; /F solo si no sale en 20 s (se apunta)
// Uso: node pantalla.mjs <exe> <salida.json> [puerto]
import { spawn, execFileSync } from 'node:child_process';
import { writeFileSync } from 'node:fs';
const [exe, salida, p] = process.argv.slice(2);
const PUERTO = Number(p || 9333);
const MUERTO = 'http://127.0.0.1:9';
const env = {
  ...process.env,
  HTTPS_PROXY: MUERTO, HTTP_PROXY: MUERTO, ALL_PROXY: MUERTO, https_proxy: MUERTO, http_proxy: MUERTO, all_proxy: MUERTO, NO_PROXY: '', no_proxy: '',
  WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS:
    `--remote-debugging-port=${PUERTO} --remote-allow-origins=* --host-resolver-rules="MAP * ~NOTFOUND , EXCLUDE localhost , EXCLUDE tauri.localhost , EXCLUDE ipc.localhost , EXCLUDE 127.0.0.1"`,
};
const r = { exe, inicio: new Date().toISOString(), peticiones: [] };
const app = spawn(exe, [], { env, stdio: 'ignore' });
r.pid = app.pid;
let salio = null; app.on('exit', (c) => { salio = c; });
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
  if (d.method === 'Network.requestWillBeSent') r.peticiones.push(d.params.request.url.slice(0, 200)); };
const cdp = (method, params = {}) => new Promise((res) => { const id = ++n; pend.set(id, res); ws.send(JSON.stringify({ id, method, params })); });
const ev = async (e) => (await cdp('Runtime.evaluate', { expression: e, returnByValue: true, awaitPromise: true })).result?.result?.value;
await cdp('Network.enable');
await dormir(8000);
r.href = await ev('location.href');
r.titulo = await ev('document.title');
r.campos = await ev('Array.from(document.querySelectorAll("input")).map(i=>i.type+":"+(i.name||i.autocomplete||i.placeholder))');
r.botones = await ev('Array.from(document.querySelectorAll("button,a,[role=button]")).map(b=>b.innerText.trim()).filter(Boolean).slice(0,30)');
r.texto = String(await ev('document.body.innerText')).replace(/\s+/g, ' ').slice(0, 1500);
r.tauri = await ev('typeof window.__TAURI_INTERNALS__');
r.version = await ev('(async()=>{try{return await window.__TAURI_INTERNALS__.invoke("plugin:app|version")}catch(e){return "error: "+String(e).slice(0,120)}})()');
r.ordenes_almacen = await ev('(async()=>{try{return JSON.stringify(await window.__TAURI_INTERNALS__.invoke("almacen_info"))}catch(e){return "error: "+String(e).slice(0,160)}})()');
ws.close();
r.cierre = 'WM_CLOSE';
try { execFileSync('taskkill', ['/IM', 'ulox-desktop.exe'], { stdio: 'ignore' }); } catch {}
for (let i = 0; i < 20 && salio === null; i++) await dormir(1000);
if (salio === null) { r.cierre = 'forzado tras 20 s'; try { execFileSync('taskkill', ['/F', '/IM', 'ulox-desktop.exe'], { stdio: 'ignore' }); } catch {} await dormir(3000); }
r.rc_app = salio;
r.fin = new Date().toISOString();
writeFileSync(salida, JSON.stringify(r, null, 2));
console.log(JSON.stringify({ href: r.href, titulo: r.titulo, botones: r.botones, version: r.version, cierre: r.cierre }));
