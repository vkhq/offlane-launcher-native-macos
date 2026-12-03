#!/usr/bin/env node
// Where the core's socket is, from the core's own rule (reference/offlane-core
// at CORE_PIN, src/transport/folder.ts), for the launcher to look in the same
// place: Tests/LauncherKitTests/Fixtures/golden/socket.json
//   - limit, socketName: the rule's constants;
//   - paths: socketPath(userData, tmpdir, uid) over long and short names,
//     bytes against characters, odd separators, and what it refuses;
//   - tmpdirs: Node's os.tmpdir() for each environment, as a core started
//     with that environment finds its temporary folder.
// Run: npm run gen:wire (after scripts/update-core-reference.sh).
import { mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

import * as esbuild from 'esbuild';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const core = join(root, 'reference/offlane-core');
const outFile = join(root, 'Tests/LauncherKitTests/Fixtures/golden/socket.json');

const work = join(tmpdir(), `offlane-socket-${process.pid}`);
mkdirSync(work, { recursive: true });
const bundle = join(work, 'folder.mjs');
await esbuild.build({
  entryPoints: [join(core, 'src/transport/folder.ts')],
  bundle: true,
  platform: 'node',
  format: 'esm',
  outfile: bundle,
  logLevel: 'error',
});
const folder = await import(pathToFileURL(bundle).href);
rmSync(work, { recursive: true, force: true });

const { socketPath, MAX_SOCKET_PATH_BYTES, SOCKET_NAME, RunFolderError } = folder;

const home = (name) => `/Users/${name}/Library/Application Support/Offlane`;
const darwinTmp = '/var/folders/zz/zyxvpxvq6csfxvn_n0000000000000/T';

const cases = [];
const add = (userData, tmp, uid) => {
  let answer;
  try {
    answer = { path: socketPath(userData, tmp, uid) };
  } catch (error) {
    if (error instanceof RunFolderError) answer = { refused: error.fault };
    else if (error instanceof RangeError) answer = { refused: 'uid' };
    else throw error;
  }
  cases.push({ userData, tmpdir: tmp, uid, ...answer });
};

// User names from short to past the 46 bytes the usual place has room for.
for (const length of [1, 8, 30, 45, 46, 47, 48, 60, 80]) {
  add(home('u'.repeat(length)), darwinTmp, 501);
  add(home('u'.repeat(length)), darwinTmp + '/', 502);
}
// Bytes, not characters: é is two bytes, 😀 four.
for (const name of ['é'.repeat(23), 'é'.repeat(24), '😀'.repeat(11), '😀'.repeat(12), 'Zoë Ångström']) {
  add(home(name), darwinTmp, 501);
}
// The temporary folder too long as well: refused.
add(home('u'.repeat(60)), '/' + 'x'.repeat(100), 501);
add('/' + 'x'.repeat(200), '/' + 'x'.repeat(200), 501);
// Separators and dots, as path.join tidies them.
for (const [userData, tmp] of [
  ['/Users/a/Library/Application Support/Offlane/', '/tmp'],
  ['/Users/a//Library/./Application Support/Offlane', '/tmp'],
  ['/Users/a/x/../Library/Application Support/Offlane', '/tmp'],
  [home('u'.repeat(60)), '/tmp/'],
  [home('u'.repeat(60)), '/tmp//a/../b/.'],
  [home('u'.repeat(60)), '/private/tmp'],
]) {
  add(userData, tmp, 501);
}
// The edge: 103 bytes fits, 104 falls back.
const tail = '/run/core.sock';
const fits = '/' + 'a'.repeat(MAX_SOCKET_PATH_BYTES - tail.length - 1);
add(fits, '/t', 7);
add(fits + 'a', '/t', 7);
// User ids: whole and at least 0.
for (const uid of [0, 501, 4294967294, -1]) add(home('u'.repeat(60)), '/tmp', uid);

// os.tmpdir() reads TMPDIR, then TMP, then TEMP, then /tmp, and drops one
// trailing slash.
const tmpdirs = [];
const saved = { TMPDIR: process.env.TMPDIR, TMP: process.env.TMP, TEMP: process.env.TEMP };
for (const env of [
  {},
  { TMPDIR: darwinTmp + '/' },
  { TMPDIR: darwinTmp },
  { TMPDIR: '/' },
  { TMPDIR: '/a//' },
  { TMPDIR: '', TMP: '/b/' },
  { TMP: '/b', TEMP: '/c' },
  { TEMP: '/c/' },
]) {
  for (const key of Object.keys(saved)) delete process.env[key];
  Object.assign(process.env, env);
  tmpdirs.push({ env, tmpdir: tmpdir() });
}
for (const [key, value] of Object.entries(saved)) {
  if (value === undefined) delete process.env[key];
  else process.env[key] = value;
}

const out = { limit: MAX_SOCKET_PATH_BYTES, socketName: SOCKET_NAME, paths: cases, tmpdirs };
writeFileSync(outFile, JSON.stringify(out, null, 1) + '\n');
console.log(`golden/socket.json: ${cases.length} paths, ${tmpdirs.length} temporary folders`);
