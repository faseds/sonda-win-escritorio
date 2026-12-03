// Proxy CONNECT de registro para la parte nativa de la app (reqwest respeta HTTPS_PROXY/HTTP_PROXY/ALL_PROXY).
// Solo deja pasar CONNECT a edsitlab.github.io:443 (el sitio de descargas, donde busca el actualizador); todo lo demas
// recibe 403 y se apunta. Cada linea: hora ISO, PERMITIDO|DENEGADO, destino pedido.
// Uso: node proxy.mjs <puerto> <registro>
import net from 'node:net';
import { appendFileSync, writeFileSync } from 'node:fs';
const [p, reg] = process.argv.slice(2);
const PERMITIDO = 'edsitlab.github.io:443';
writeFileSync(reg, `${new Date().toISOString()} INICIO puerto=${p} permitido=${PERMITIDO}\n`);
const apunta = (t) => appendFileSync(reg, `${new Date().toISOString()} ${t}\n`);
net.createServer((c) => {
  let buf = Buffer.alloc(0);
  const alLeer = (d) => {
    buf = Buffer.concat([buf, d]);
    const fin = buf.indexOf('\r\n\r\n');
    if (fin < 0) { if (buf.length > 16384) c.destroy(); return; }
    c.off('data', alLeer);
    const [metodo, destino] = buf.slice(0, fin).toString('latin1').split('\r\n')[0].split(' ');
    const resto = buf.slice(fin + 4);
    if (metodo === 'CONNECT' && String(destino).toLowerCase() === PERMITIDO) {
      apunta(`PERMITIDO CONNECT ${destino}`);
      const s = net.connect(443, 'edsitlab.github.io', () => { c.write('HTTP/1.1 200 Connection Established\r\n\r\n'); if (resto.length) s.write(resto); s.pipe(c); c.pipe(s); });
      s.on('error', (e) => { apunta(`ERROR ${destino} ${e.code}`); c.destroy(); });
      c.on('error', () => s.destroy());
    } else {
      apunta(`DENEGADO ${metodo} ${String(destino).slice(0, 200)}`);
      c.end('HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\nConnection: close\r\n\r\n');
    }
  };
  c.on('data', alLeer);
  c.on('error', () => {});
}).listen(Number(p), '127.0.0.1', () => apunta('ESCUCHANDO'));
