const net = require('net');

const socket = net.connect(80, 'frontend');
let buffer = Buffer.alloc(0);
let upgraded = false;
socket.setTimeout(5000, () => { console.error('WebSocket timed out'); process.exit(1); });
socket.on('error', (error) => { console.error(error); process.exit(1); });
socket.on('connect', () => socket.write(
  'GET / HTTP/1.1\r\nHost: localhost\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n' +
  'Sec-WebSocket-Version: 13\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n\r\n'
));
socket.on('data', (data) => {
  buffer = Buffer.concat([buffer, data]);
  if (!upgraded) {
    const end = buffer.indexOf('\r\n\r\n');
    if (end < 0) return;
    const headers = buffer.subarray(0, end).toString();
    if (!headers.startsWith('HTTP/1.1 101 ') ||
        !headers.toLowerCase().includes('sec-websocket-accept: s3pplmbitxaq9kygzzhzrbk+xoo=')) {
      console.error(headers); process.exit(1);
    }
    buffer = buffer.subarray(end + 4);
    upgraded = true;
    socket.write(Buffer.from([0x81, 0x82, 1, 2, 3, 4, 0x49, 0x6b]));
  }
  if (buffer.length >= 4) {
    if (!buffer.subarray(0, 4).equals(Buffer.from([0x81, 2, 0x4f, 0x4b]))) process.exit(1);
    socket.destroy();
  }
});
socket.on('close', () => { if (!upgraded || buffer.length < 4) process.exitCode = 1; });
