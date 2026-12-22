#!/usr/bin/env node
// Golden frames from the core's own wire code (reference/offlane-core at
// CORE_PIN), for the Swift codec to match byte for byte and fault for fault:
//   Tests/LauncherKitTests/Fixtures/golden/wire.json
//     - limits: the wire's constants;
//     - encoded: messages as the core's encodeMessage writes them (hex);
//     - binary: binary frames as encodeBinary writes them;
//     - refusedToSend: messages encodeMessage refuses, with the fault;
//     - bodies: one JSON frame's body (hex), read as the core reads it (UTF-8,
//       nesting, JSON, the message's shape), with what it turned out to be;
//     - streams: bytes for one side's reader, with what it hands on when fed
//       whole and when fed a byte at a time, and the fault it stops at;
//     - depth: jsonDepthWithin over texts; methodNames: isMethodName.
// Run: npm run gen:wire (after scripts/update-core-reference.sh).
import { mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

import * as esbuild from 'esbuild';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const core = join(root, 'reference/offlane-core');
const outFile = join(root, 'Tests/LauncherKitTests/Fixtures/golden/wire.json');

// The core's files are TypeScript importing without extensions: bundle them
// into one module first.
const work = join(tmpdir(), `offlane-wire-${process.pid}`);
mkdirSync(work, { recursive: true });
const entry = join(work, 'entry.ts');
writeFileSync(
  entry,
  `export * from ${JSON.stringify(join(core, 'src/transport/frames.ts'))};\n` +
    `export * from ${JSON.stringify(join(core, 'shared/core/wire.ts'))};\n`,
);
const bundle = join(work, 'wire.mjs');
await esbuild.build({ entryPoints: [entry], bundle: true, platform: 'node', format: 'esm', outfile: bundle, logLevel: 'error' });
const wire = await import(pathToFileURL(bundle).href);
rmSync(work, { recursive: true, force: true });

const {
  encodeMessage, encodeBinary, encodeFrame, MessageReader, parseJsonBody, parseMessage,
  jsonDepthWithin, isMethodName, FRAME_LIMITS, FRAME_HEADER_BYTES, MAX_JSON_DEPTH,
  MAX_METHOD_LENGTH, ErrorCode, JSONRPC, FrameKind, WireError,
} = wire;

const hex = (bytes) => Buffer.from(bytes).toString('hex');
const fault = (fn) => {
  try {
    fn();
    return null;
  } catch (error) {
    if (error instanceof WireError) return error.fault;
    throw error;
  }
};

/** What a reader hands on, as plain JSON: a message's text as the core
 *  would write it, or a binary frame's id and bytes. */
const shown = (incoming) =>
  incoming.type === 'binary'
    ? { type: 'binary', id: incoming.id, hex: hex(incoming.bytes) }
    : { type: incoming.type, message: incoming.message };

/** Feeds a reader the stream in the given pieces until it refuses one. */
function read(side, stream, pieces) {
  const reader = new MessageReader(side);
  const got = [];
  let at = 0;
  for (const size of pieces) {
    try {
      got.push(...reader.push(stream.subarray(at, at + size)).map(shown));
    } catch (error) {
      if (!(error instanceof WireError)) throw error;
      return { incoming: got, fault: error.fault };
    }
    at += size;
  }
  return { incoming: got, fault: null };
}

// --- Messages, as the core writes them.
const messages = {
  'hello request': { jsonrpc: '2.0', id: 1, method: 'hello', params: { client: 'launcher', version: '0.10.10' } },
  'request without params': { jsonrpc: '2.0', id: 2, method: 'launcher.state' },
  'request with list params': { jsonrpc: '2.0', id: 3, method: 'launcher.viewSearch', params: ['v1', 'sig', null] },
  'id zero': { jsonrpc: '2.0', id: 0, method: 'hello' },
  'largest id': { jsonrpc: '2.0', id: Number.MAX_SAFE_INTEGER, method: 'hello' },
  'negative id': { jsonrpc: '2.0', id: -7, result: null },
  'cancel notification': { jsonrpc: '2.0', method: 'cancel', params: { id: 3 } },
  'event notification': {
    jsonrpc: '2.0',
    method: 'event',
    params: { topic: 'launcher.results', seq: 12, items: [{ id: 'app:/Applications/Safari.app', score: 0.9 }], done: false },
  },
  'notification without params': { jsonrpc: '2.0', method: 'launcher.hidden' },
  'null result': { jsonrpc: '2.0', id: 4, result: null },
  'undefined result is sent as null': { jsonrpc: '2.0', id: 5, result: undefined },
  'undefined params are left out': { jsonrpc: '2.0', id: 6, method: 'launcher.state', params: undefined },
  'text result': { jsonrpc: '2.0', id: 7, result: 'ünïcödé ✓ 🚀 中文' },
  'number results': { jsonrpc: '2.0', id: 8, result: [0, -0, 1, -1, 1.5, 0.1, 1e21, 1e-7, 123456789.125, 2 ** 53, -3.25e-12, 5e300] },
  'escapes in text': { jsonrpc: '2.0', id: 9, result: 'quote " backslash \\ slash / tab \t newline \n cr \r bell \u0007 nul \u0000 del \u007f ls   ps   bs \b ff \f' },
  'nested result': { jsonrpc: '2.0', id: 10, result: { kind: 'done', hide: true, toast: 'Copied', nested: { a: [true, false, null, {}], b: [] } } },
  'binary result': { jsonrpc: '2.0', id: 11, result: { binary: true, mime: 'image/png', width: 2 } },
  'error answer': { jsonrpc: '2.0', id: 12, error: { code: ErrorCode.noMethod, message: 'No such method.' } },
  'error answer with data': {
    jsonrpc: '2.0',
    id: 13,
    error: { code: ErrorCode.failed, message: 'Not done.', data: { category: 'toolkit', action: 'install', toolkit: 'media', extra: 1 } },
  },
  'keys in the order given': { jsonrpc: '2.0', id: 14, result: { z: 1, a: 2, m: { y: 1, b: 2 } } },
};
const encoded = Object.entries(messages).map(([name, message]) => {
  const frame = encodeMessage(message);
  return { name, message: JSON.parse(frame.subarray(FRAME_HEADER_BYTES).toString('utf8')), hex: hex(frame) };
});

const binary = [
  { name: 'empty', bytes: [] },
  { name: 'four bytes', bytes: [0, 1, 2, 255] },
  { name: 'a run of bytes', bytes: Array.from({ length: 300 }, (_, i) => i % 256) },
].map(({ name, bytes }) => ({ name, hex: hex(encodeBinary(Buffer.from(bytes))) }));

const refusedToSend = [
  ['bad method name', { jsonrpc: '2.0', id: 1, method: 'Tools.run' }],
  ['fractional id', { jsonrpc: '2.0', id: 1.5, method: 'hello' }],
  ['unsafe id', { jsonrpc: '2.0', id: 2 ** 53, result: 1 }],
  ['params that are text', { jsonrpc: '2.0', id: 1, method: 'hello', params: 'x' }],
  ['null params', { jsonrpc: '2.0', method: 'hello', params: null }],
  ['both result and error', { jsonrpc: '2.0', id: 1, result: 1, error: { code: 1, message: 'x' } }],
  ['an error with a fractional code', { jsonrpc: '2.0', id: 1, error: { code: 1.5, message: 'x' } }],
  ['an error without words', { jsonrpc: '2.0', id: 1, error: { code: 1 } }],
  ['an error with an unknown field', { jsonrpc: '2.0', id: 1, error: { code: 1, message: 'x', stack: 'y' } }],
  ['error data that is not text', { jsonrpc: '2.0', id: 1, error: { code: 1, message: 'x', data: { category: 3 } } }],
].map(([name, message]) => ({ name, message, fault: fault(() => encodeMessage(message)) }));
for (const r of refusedToSend) if (r.fault === null) throw new Error(`the core sent ${r.name}`);

// --- Bodies: one JSON frame's body, read by each side's rules.
const text = (s) => Buffer.from(s, 'utf8');
const bodyCases = [
  ['request', text('{"jsonrpc":"2.0","id":1,"method":"tools.run","params":{}}')],
  ['request with spaces', text(' \t\n\r{ "jsonrpc" : "2.0" , "id" : 1 , "method" : "hello" }\n')],
  ['request with an id written 1.0', text('{"jsonrpc":"2.0","id":1.0,"method":"hello"}')],
  ['request with an id written 1e2', text('{"jsonrpc":"2.0","id":1e2,"method":"hello"}')],
  ['request with a fractional id', text('{"jsonrpc":"2.0","id":1.5,"method":"hello"}')],
  ['request with an id past 2^53', text('{"jsonrpc":"2.0","id":9007199254740992,"method":"hello"}')],
  ['request with an id at -(2^53 - 1)', text('{"jsonrpc":"2.0","id":-9007199254740991,"method":"hello"}')],
  ['request with an id too large for a double', text('{"jsonrpc":"2.0","id":1e400,"method":"hello"}')],
  ['request with a text id', text('{"jsonrpc":"2.0","id":"1","method":"hello"}')],
  ['request with a null id', text('{"jsonrpc":"2.0","id":null,"method":"hello"}')],
  ['notification', text('{"jsonrpc":"2.0","method":"cancel","params":{"id":3}}')],
  ['notification with list params', text('{"jsonrpc":"2.0","method":"event","params":[]}')],
  ['notification with null params', text('{"jsonrpc":"2.0","method":"event","params":null}')],
  ['notification with number params', text('{"jsonrpc":"2.0","method":"event","params":1}')],
  ['result', text('{"jsonrpc":"2.0","id":4,"result":null}')],
  ['error', text('{"jsonrpc":"2.0","id":4,"error":{"code":-32000,"message":"Not done.","data":{"category":"toolkit","x":[1]}}}')],
  ['error with text data fields that are not text', text('{"jsonrpc":"2.0","id":4,"error":{"code":-32000,"message":"x","data":{"toolkit":false}}}')],
  ['error with list data', text('{"jsonrpc":"2.0","id":4,"error":{"code":-32000,"message":"x","data":[]}}')],
  ['error with a code written -32000.0', text('{"jsonrpc":"2.0","id":4,"error":{"code":-32000.0,"message":"x"}}')],
  ['both result and error', text('{"jsonrpc":"2.0","id":4,"result":1,"error":{"code":1,"message":"x"}}')],
  ['neither result nor error', text('{"jsonrpc":"2.0","id":4}')],
  ['an answer with a method too', text('{"jsonrpc":"2.0","id":4,"result":1,"x":2}')],
  ['unknown field in a request', text('{"jsonrpc":"2.0","id":1,"method":"hello","extra":1}')],
  ['unknown field in a notification', text('{"jsonrpc":"2.0","method":"hello","id2":1}')],
  ['a repeated key keeps the last', text('{"jsonrpc":"2.0","id":1,"method":"hello","id":2}')],
  ['a "__proto__" key in params', text('{"jsonrpc":"2.0","id":1,"method":"hello","params":{"__proto__":{"x":1}}}')],
  ['version 1.0', text('{"jsonrpc":"1.0","id":1,"method":"hello"}')],
  ['version as a number', text('{"jsonrpc":2,"id":1,"method":"hello"}')],
  ['no version', text('{"id":1,"method":"hello"}')],
  ['a batch', text('[{"jsonrpc":"2.0","id":1,"method":"hello"}]')],
  ['null', text('null')],
  ['a number', text('1')],
  ['an empty object', text('{}')],
  ['bad method name', text('{"jsonrpc":"2.0","id":1,"method":"tools.run2"}')],
  ['method name 64 long', text(`{"jsonrpc":"2.0","id":1,"method":"${'a'.repeat(MAX_METHOD_LENGTH)}"}`)],
  ['method name 65 long', text(`{"jsonrpc":"2.0","id":1,"method":"${'a'.repeat(MAX_METHOD_LENGTH + 1)}"}`)],
  ['escapes and unicode', text('{"jsonrpc":"2.0","id":1,"result":"a\\"b\\\\c\\/d\\b\\f\\n\\r\\t\\u0041\\u00e9\\ud83d\\ude80 ✓"}')],
  ['numbers', text('{"jsonrpc":"2.0","id":1,"result":[0,-0,1E3,1e+3,2.5e-3,-12.75,123456789012345678901234567890]}')],
  ['a leading byte order mark', Buffer.concat([Buffer.from([0xef, 0xbb, 0xbf]), text('{"jsonrpc":"2.0","id":1,"result":1}')])],
  ['empty', Buffer.alloc(0)],
  ['only spaces', text('   ')],
  ['trailing comma', text('{"jsonrpc":"2.0","id":1,"result":[1,]}')],
  ['single quotes', text("{'jsonrpc':'2.0'}")],
  ['trailing text', text('{"jsonrpc":"2.0","id":1,"result":1} x')],
  ['two values', text('{"jsonrpc":"2.0","id":1,"result":1}{}')],
  ['a leading zero', text('{"jsonrpc":"2.0","id":01,"result":1}')],
  ['a bare dot', text('{"jsonrpc":"2.0","id":1,"result":.5}')],
  ['a plus sign', text('{"jsonrpc":"2.0","id":1,"result":+1}')],
  ['NaN', text('{"jsonrpc":"2.0","id":1,"result":NaN}')],
  ['a raw newline in text', text('{"jsonrpc":"2.0","id":1,"result":"a\nb"}')],
  ['a bad escape', text('{"jsonrpc":"2.0","id":1,"result":"\\x"}')],
  ['a short unicode escape', text('{"jsonrpc":"2.0","id":1,"result":"\\u12"}')],
  ['an unterminated text', text('{"jsonrpc":"2.0","id":1,"result":"abc}')],
  ['true written True', text('{"jsonrpc":"2.0","id":1,"result":True}')],
  ['not UTF-8', Buffer.from([0x7b, 0x22, 0xff, 0x22, 0x7d])],
  ['an overlong encoding', Buffer.from([0x22, 0xc0, 0xaf, 0x22])],
  ['an encoded surrogate', Buffer.from([0x22, 0xed, 0xa0, 0x80, 0x22])],
  ['a cut-off character', Buffer.from([0x22, 0xe2, 0x9c, 0x22])],
  ['64 deep', text('{"jsonrpc":"2.0","id":1,"result":' + '['.repeat(63) + ']'.repeat(63) + '}')],
  ['65 deep', text('{"jsonrpc":"2.0","id":1,"result":' + '['.repeat(64) + ']'.repeat(64) + '}')],
  ['brackets in text do not count', text('{"jsonrpc":"2.0","id":1,"result":"' + '['.repeat(200) + '"}')],
  ['10 000 open brackets', text('['.repeat(10_000))],
];
const bodies = bodyCases.map(([name, body]) => {
  const out = { name, hex: hex(body) };
  for (const side of ['core', 'client']) {
    const r = read(side, encodeFrame(FrameKind.json, body), [FRAME_HEADER_BYTES + body.length]);
    out[side] = r.fault ? { fault: r.fault } : { type: r.incoming[0].type, message: r.incoming[0].message };
  }
  return out;
});

// --- Streams.
const frame = (kind, bytes) => {
  const header = Buffer.alloc(FRAME_HEADER_BYTES);
  header.writeUInt32BE(bytes.length, 0);
  header[4] = kind;
  return Buffer.concat([header, Buffer.from(bytes)]);
};
const header = (length, kind) => {
  const h = Buffer.alloc(FRAME_HEADER_BYTES);
  h.writeUInt32BE(length, 0);
  h[4] = kind;
  return h;
};
const fromCore = Buffer.concat([
  encodeMessage({ jsonrpc: '2.0', method: 'event', params: { topic: 'launcher.results', seq: 1 } }),
  encodeMessage({ jsonrpc: '2.0', id: 1, result: { items: [] } }),
  encodeMessage({ jsonrpc: '2.0', id: 2, result: { binary: true, mime: 'image/png' } }),
  encodeBinary(Buffer.from([0, 1, 2, 255])),
  encodeMessage({ jsonrpc: '2.0', id: 3, error: { code: -32601, message: 'No such method.' } }),
  encodeMessage({ jsonrpc: '2.0', id: 4, result: { binary: true } }),
  encodeBinary(Buffer.alloc(0)),
  encodeMessage({ jsonrpc: '2.0', id: 5, result: 'ünïcödé ✓' }),
]);
const fromClient = Buffer.concat([
  encodeMessage({ jsonrpc: '2.0', id: 1, method: 'hello', params: { client: 'launcher' } }),
  encodeMessage({ jsonrpc: '2.0', method: 'cancel', params: { id: 1 } }),
  encodeMessage({ jsonrpc: '2.0', id: 2, method: 'launcher.search', params: { text: 'saf', seq: 1 } }),
]);
const ok = encodeMessage({ jsonrpc: '2.0', id: 1, result: 1 });
const streamCases = [
  ['client: answers, events and binary frames', 'client', fromCore],
  ['core: requests and notifications', 'core', fromClient],
  ['client: no frames at all', 'client', Buffer.alloc(0)],
  ['client: a header and nothing more', 'client', header(10, 0)],
  ['client: an empty JSON body', 'client', Buffer.concat([ok, frame(0, [])])],
  ['client: a JSON body of exactly the limit is not cut short', 'client', Buffer.concat([ok, header(FRAME_LIMITS[0], 0)])],
  ['client: a JSON body one over the limit', 'client', Buffer.concat([ok, header(FRAME_LIMITS[0] + 1, 0), Buffer.from('{}')])],
  ['client: a binary body one over the limit', 'client', Buffer.concat([encodeMessage({ jsonrpc: '2.0', id: 1, result: { binary: true } }), header(FRAME_LIMITS[1] + 1, 1)])],
  ['client: the largest length a header can say', 'client', Buffer.concat([ok, Buffer.from([0xff, 0xff, 0xff, 0xff, 0])])],
  ['core: a binary frame', 'core', Buffer.concat([fromClient, frame(1, [1, 2])])],
  ['client: an unknown frame kind', 'client', Buffer.concat([ok, frame(2, [1])])],
  ['client: kind 255', 'client', Buffer.concat([ok, header(0, 255)])],
  ['core: an answer', 'core', Buffer.concat([fromClient, ok])],
  ['client: a request', 'client', Buffer.concat([ok, encodeMessage({ jsonrpc: '2.0', id: 9, method: 'hello' })])],
  ['client: a binary frame nobody waits for', 'client', Buffer.concat([ok, encodeBinary(Buffer.from([1]))])],
  ['client: an answer where promised bytes should be', 'client', Buffer.concat([encodeMessage({ jsonrpc: '2.0', id: 1, result: { binary: true } }), ok])],
  ['client: an error answer with binary data announces nothing', 'client', Buffer.concat([encodeMessage({ jsonrpc: '2.0', id: 1, error: { code: 1, message: 'x', data: { binary: true } } }), encodeBinary(Buffer.from([1]))])],
  ['client: binary written as text announces nothing', 'client', Buffer.concat([encodeMessage({ jsonrpc: '2.0', id: 1, result: { binary: 'true' } }), encodeBinary(Buffer.from([1]))])],
  ['client: binary in a list announces nothing', 'client', Buffer.concat([encodeMessage({ jsonrpc: '2.0', id: 1, result: [{ binary: true }] }), encodeBinary(Buffer.from([1]))])],
  ['client: bad JSON after good frames', 'client', Buffer.concat([ok, ok, frame(0, [...text('{nope')]), ok])],
  ['client: a frame after a bad one is not read', 'client', Buffer.concat([frame(0, [...text('[]')]), ok])],
];
const streams = streamCases.map(([name, side, stream]) => {
  const whole = read(side, stream, [stream.length]);
  const byByte = read(side, stream, Array.from({ length: stream.length }, () => 1));
  return { name, side, hex: hex(stream), whole, byByte };
});

const depthTexts = [
  ['[[[]]]', 3], ['[[[[]]]]', 3], ['{"a":{"b":{"c":{}}}}', 3], ['["[[[[[[[["]', 1],
  ['["\\"[[[[", "\\\\", "{{{{"]', 1], ['["\\\\"', 0], ['[' + '"\\\\",'.repeat(3) + '[[]]]', 2],
  [']]]][[[', 0], [']]]][[[', 1], ['', 0], ['"', 0], ['[', 0], ['{"a":"\\u005b"}', 1],
];
const depth = depthTexts.map(([text, max]) => ({ text, max, within: jsonDepthWithin(text, max) }));

const names = ['hello', 'tools.run', 'dl.pause', 'sessions.addFile', 'launcher.search', 'launcher.settings.get',
  '', '.', 'tools.', '.tools', 'tools..run', 'Tools.run', 'tools.Run', 'tools.run2', 'tools_run', 'tools-run',
  'tools:run', 'tools run', 'tools.run\n', '__proto__', 'tôols.run', 'a'.repeat(MAX_METHOD_LENGTH), 'a'.repeat(MAX_METHOD_LENGTH + 1)];
const methodNames = names.map((name) => ({ name, ok: isMethodName(name) }));

const golden = {
  note: 'Generated by scripts/gen-golden-wire.mjs from reference/offlane-core. Do not edit.',
  limits: {
    jsonrpc: JSONRPC,
    headerBytes: FRAME_HEADER_BYTES,
    json: FRAME_LIMITS[FrameKind.json],
    binary: FRAME_LIMITS[FrameKind.binary],
    maxJSONDepth: MAX_JSON_DEPTH,
    maxMethodLength: MAX_METHOD_LENGTH,
    errorCodes: ErrorCode,
  },
  encoded,
  binary,
  refusedToSend,
  bodies,
  streams,
  depth,
  methodNames,
};
mkdirSync(dirname(outFile), { recursive: true });
writeFileSync(outFile, JSON.stringify(golden, null, 1) + '\n');
console.log(`wire goldens: ${encoded.length} encoded, ${bodies.length} bodies, ${streams.length} streams -> ${outFile}`);
