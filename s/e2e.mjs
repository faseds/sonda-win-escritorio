// Una sesion de la app instalada frente al canal de PRUEBA (KPMG CR-54). Arranca la app como el usuario (la busqueda de
// arranque, actualizador::al_arrancar, corre sola y abre el dialogo si hay version; los dialogos los atiende
// dialogos.ps1), y por CDP lee lo que la app dice de si misma: plugin:app|version y actualizacion_estado hasta que la
// busqueda de arranque termina (fase distinta de sin_buscar). Si la app sigue viva, pide ademas actualizacion_buscar
// (salvo --sin-buscar) y vuelve a leer el estado. Si la app se cierra sola (instalando) lo apunta y sale.
// Uso: node e2e.mjs <exe> <salida.json> <puerto-cdp> <puerto-proxy> <registro-sin-rastro> [--sin-buscar]
import { spawn, execFileSync } from 'node:child_process';
import { writeFileSync } from 'node:fs';
const [exe, salida, pc, pp, regSinRastro, opcion] = process.argv.slice(2);
const PUERTO = Number(pc || 9334);
const PROXY = `http://127.0.0.1:${Number(pp || 8899)}`;
const env = {
  ...process.env,
  HTTPS_PROXY: PROXY, HTTP_PROXY: PROXY, ALL_PROXY: PROXY, https_proxy: PROXY, http_proxy: PROXY, all_proxy: PROXY, NO_PROXY: '', no_proxy: '',
  ULOX_SIN_RASTRO_REGISTRO: regSinRastro,
  WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS:
    `--remote-debugging-port=${PUERTO} --remote-allow-origins=* --host-resolver-rules="MAP * ~NOTFOUND , EXCLUDE localhost , EXCLUDE tauri.localhost , EXCLUDE ipc.localhost , EXCLUDE 127.0.0.1"`,
};
const ahora = () => new Date().toISOString();
const r = { exe, inicio: ahora(), estados: [] };
const guardar = () => writeFileSync(salida, JSON.stringify(r, null, 2));
const app = spawn(exe, [], { env, stdio: 'ignore' });
r.pid = app.pid;
let salio = null; app.on('exit', (c) => { salio = c; r.salio_en = ahora(); });
const dormir = (ms) => new Promise((res) => setTimeout(res, ms));
let paginas = [];
for (let i = 0; i < 60 && salio === null; i++) {
  await dormir(1000);
  try { paginas = (await (await fetch(`http://127.0.0.1:${PUERTO}/json/list`)).json()).filter((x) => x.type === 'page'); if (paginas.length) break; } catch {}
}
if (!paginas.length) {
  r.error = `sin pagina CDP (app salio=${salio})`;
  for (let i = 0; i < 240 && salio === null; i++) await dormir(1000); // sin CDP: se deja correr la busqueda de arranque
  r.cierre = salio !== null ? 'la app se cerro sola' : 'sin CDP; forzado';
  if (salio === null) { try { execFileSync('taskkill', ['/F', '/PID', String(app.pid)], { stdio: 'ignore' }); } catch {} }
  r.fin = ahora(); guardar(); console.log(JSON.stringify({ error: r.error, cierre: r.cierre })); process.exit(3);
}
const ws = new WebSocket(paginas[0].webSocketDebuggerUrl);
await new Promise((res) => (ws.onopen = res));
let n = 0; const pend = new Map();
ws.onmessage = (m) => { const d = JSON.parse(m.data); if (d.id && pend.has(d.id)) { pend.get(d.id)(d); pend.delete(d.id); } };
ws.onclose = () => { for (const f of pend.values()) f({}); pend.clear(); };
const cdp = (method, params = {}) => new Promise((res) => { if (ws.readyState !== 1) return res({}); const id = ++n; pend.set(id, res); ws.send(JSON.stringify({ id, method, params })); });
const ev = async (e) => (await cdp('Runtime.evaluate', { expression: e, returnByValue: true, awaitPromise: true })).result?.result?.value;
const orden = (o) => ev(`(async()=>{try{return JSON.stringify(await Promise.race([window.__TAURI_INTERNALS__.invoke(${JSON.stringify(o)}),new Promise((_,j)=>setTimeout(()=>j("tiempo agotado 300 s"),300000))]))}catch(e){return "error: "+String(e).slice(0,200)}})()`);
// En la primera sesion tras instalar, la pagina CDP aparece antes de que Tauri inyecte __TAURI_INTERNALS__ (medido en
// run 47117693018: «Cannot read properties of undefined (reading 'invoke')»). Se espera a que exista (hasta 90 s).
for (let i = 0; i < 90 && salio === null; i++) {
  if ((await ev('typeof window.__TAURI_INTERNALS__?.invoke')) === 'function') { r.espera_tauri_s = i; break; }
  await dormir(1000);
}
r.version = await ev('(async()=>{try{return await window.__TAURI_INTERNALS__.invoke("plugin:app|version")}catch(e){return "error: "+String(e).slice(0,120)}})()');
// Estado hasta que acaba la busqueda de arranque (el dialogo «ULOX: actualización» la deja esperando al usuario).
let fase = null;
for (let i = 0; i < 150 && salio === null; i++) {
  const e = await orden('actualizacion_estado');
  if (e === undefined) break; // CDP cerrado: la app se esta cerrando
  if (!r.estados.length || r.estados[r.estados.length - 1].v !== e) r.estados.push({ t: ahora(), v: e });
  if (String(e).startsWith('error')) { fase = 'error'; break; }
  try { fase = JSON.parse(e).fase; } catch { fase = '?'; }
  if (fase !== 'sin_buscar') break;
  await dormir(2000);
}
r.fase_arranque = fase;
if (salio === null && opcion !== '--sin-buscar' && fase !== null) {
  r.buscar = await orden('actualizacion_buscar');
  r.estado_tras_buscar = await orden('actualizacion_estado');
}
// Si instala, la app se cierra sola para lanzar el instalador.
for (let i = 0; i < 60 && salio === null; i++) await dormir(1000);
if (salio !== null) r.cierre = 'la app se cerro sola';
else {
  try { ws.close(); } catch {}
  r.cierre = 'WM_CLOSE';
  try { execFileSync('taskkill', ['/PID', String(app.pid)], { stdio: 'ignore' }); } catch {}
  for (let i = 0; i < 20 && salio === null; i++) await dormir(1000);
  if (salio === null) { r.cierre = 'forzado tras 20 s'; try { execFileSync('taskkill', ['/F', '/PID', String(app.pid)], { stdio: 'ignore' }); } catch {} await dormir(3000); }
}
r.rc_app = salio;
r.fin = ahora();
guardar();
console.log(JSON.stringify({ version: r.version, fase_arranque: r.fase_arranque, ultimo_estado: r.estados.at(-1)?.v, buscar: r.buscar, cierre: r.cierre }));
