#!/usr/bin/env node
// Golden proofs from the core's own handshake (reference/offlane-core at
// CORE_PIN, src/transport/handshake.ts), for the launcher's answer to the
// challenge to match: a packaged launcher sends HMAC-SHA256 under its own
// secret of the nonce's bytes then the connection id's UTF-8 bytes.
//   Tests/LauncherKitTests/Fixtures/golden/proof.json
//     - cases: secret, nonce (hex) and connection, with proofFor's answer
//       (hex) and whether proofMatches takes it, and another secret's not.
// Run: npm run gen:wire (after scripts/update-core-reference.sh).
import { mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

import * as esbuild from 'esbuild';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const core = join(root, 'reference/offlane-core');
const outFile = join(root, 'Tests/LauncherKitTests/Fixtures/golden/proof.json');

const work = join(tmpdir(), `offlane-proof-${process.pid}`);
mkdirSync(work, { recursive: true });
const bundle = join(work, 'handshake.mjs');
await esbuild.build({
  entryPoints: [join(core, 'src/transport/handshake.ts')],
  bundle: true,
  platform: 'node',
  format: 'esm',
  outfile: bundle,
  logLevel: 'error',
});
const handshake = await import(pathToFileURL(bundle).href);
rmSync(work, { recursive: true, force: true });

// Bytes that are the same on every run: SHA-256 of a label, so the golden
// doesn't change when regenerated.
const bytes = (label) => createHash('sha256').update(label).digest();

const inputs = [
  { secret: Buffer.alloc(32, 0), nonce: Buffer.alloc(32, 0), connection: 'aKRKg9Mmpn53Or9P' },
  { secret: bytes('secret 1'), nonce: bytes('nonce 1'), connection: 'fbdioM-Y8bdY8MdD' },
  { secret: bytes('secret 2'), nonce: bytes('nonce 2'), connection: 'x_-09AZaz' },
  { secret: Buffer.alloc(32, 0xff), nonce: bytes('nonce 3'), connection: '' },
  { secret: bytes('secret 4'), nonce: bytes('nonce 4'), connection: 'connexión ✓' },
];

const cases = inputs.map(({ secret, nonce, connection }) => {
  const proof = handshake.proofFor(secret, nonce, connection).toString('hex');
  const other = bytes(`other ${connection}`);
  return {
    secret: secret.toString('hex'),
    nonce: nonce.toString('hex'),
    connection,
    proof,
    matches: handshake.proofMatches(secret, nonce, connection, proof),
    matchesUpperCase: handshake.proofMatches(secret, nonce, connection, proof.toUpperCase()),
    otherSecretMatches: handshake.proofMatches(other, nonce, connection, proof),
  };
});

const golden = {
  generatedBy: 'scripts/gen-golden-proof.mjs',
  from: 'reference/offlane-core/src/transport/handshake.ts (proofFor, proofMatches)',
  secretBytes: handshake.SECRET_BYTES,
  devSecretVariable: handshake.DEV_SECRET_ENV,
  cases,
};
mkdirSync(dirname(outFile), { recursive: true });
writeFileSync(outFile, JSON.stringify(golden, null, 2) + '\n');
console.log(`proof goldens: ${cases.length} cases -> ${outFile}`);
