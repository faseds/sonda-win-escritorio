// Sitio de descargas de PRUEBA para el actualizador del escritorio (KPMG CR-54). Con edsitlab.github.io -> 127.0.0.1 en
// hosts y un certificado de una CA de prueba en LocalMachine\Root, la app y el plugin de Tauri (TLS del sistema, schannel)
// hablan con este servidor como si fuera el sitio real. Sirve <raiz>\<canal>\ con <canal> leido en CADA peticion de
// <raiz>\canal-actual.txt, de modo que la prueba cambia de canal sin reiniciar nada. Solo GET/HEAD bajo
// /ulox-descargas/escritorio/; todo lo demas 404. Cada peticion queda en el registro: hora ISO, canal, metodo, ruta,
// estado, bytes, agente.
// Uso: node servidor.mjs <raiz> <cert.pem> <clave.pem> <registro>
import https from 'node:https';
import fs from 'node:fs';
import path from 'node:path';
const [raiz, cert, clave, reg] = process.argv.slice(2);
const PREFIJO = '/ulox-descargas/escritorio/';
const apunta = (t) => fs.appendFileSync(reg, `${new Date().toISOString()} ${t}\n`);
const tipo = (f) => (f.endsWith('.json') ? 'application/json' : 'application/octet-stream');
function canal() {
  try { const c = fs.readFileSync(path.join(raiz, 'canal-actual.txt'), 'utf8').trim(); return /^[A-Za-z0-9-]+$/.test(c) ? c : ''; } catch { return ''; }
}
function atender(q, r) {
  const c = canal();
  let ruta = '';
  try { ruta = decodeURIComponent(new URL(q.url, 'https://edsitlab.github.io').pathname); } catch {}
  let estado = 404; let bytes = 0;
  const fin = () => apunta(`canal=${c || '-'} ${q.method} ${String(q.url).slice(0, 200)} -> ${estado} ${bytes} B ua=${String(q.headers['user-agent'] || '').slice(0, 80)}`);
  if (c && (q.method === 'GET' || q.method === 'HEAD') && ruta.startsWith(PREFIJO) && !ruta.includes('..')) {
    const base = path.join(raiz, 'canales', c);
    const f = path.join(base, ruta.slice(1).replace(/\//g, path.sep));
    if (f.startsWith(base + path.sep)) {
      try {
        const b = fs.readFileSync(f);
        estado = 200; bytes = b.length;
        r.writeHead(200, { 'Content-Type': tipo(f), 'Content-Length': b.length, 'Cache-Control': 'no-store' });
        r.end(q.method === 'HEAD' ? undefined : b);
        fin(); return;
      } catch {}
    }
  }
  r.writeHead(404, { 'Content-Length': 0 }); r.end(); fin();
}
const opciones = { cert: fs.readFileSync(cert), key: fs.readFileSync(clave) };
for (const h of ['127.0.0.1', '::1']) {
  const s = https.createServer(opciones, atender);
  s.on('tlsClientError', (e) => apunta(`TLS-ERROR ${h} ${e.code || ''} ${String(e.message).slice(0, 160)}`));
  s.on('error', (e) => apunta(`ERROR ${h} ${e.code || ''} ${String(e.message).slice(0, 160)}`));
  s.listen(443, h, () => apunta(`ESCUCHANDO ${h}:443`));
}
