import fs from 'node:fs';

const uid = process.getuid?.();

if (uid === undefined || uid === 0) {
  console.error('The server image must run as a non-root user.');
  process.exitCode = 1;
}

if (fs.existsSync('/app/node_modules/vitest')) {
  console.error('The server image must exclude Vitest.');
  process.exitCode = 1;
}
