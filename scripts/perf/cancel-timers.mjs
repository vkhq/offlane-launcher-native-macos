#!/usr/bin/env node
// Skips the first-run walkthrough and cancels the timers the core's test world starts (its 12-hour one counts
// down beside the menu bar icon every second), so the bench measures the
// launcher at rest. Speaks the core's wire (frames: a 4-byte big-endian
// length, a kind byte, then JSON-RPC) as a development client, before the
// launcher connects.
//   node scripts/perf/cancel-timers.mjs <socket> <dev secret>
import net from "node:net";

const [socketPath, secret] = process.argv.slice(2);
const socket = net.createConnection(socketPath);
let buffer = Buffer.alloc(0);
let nextId = 1;
const waiting = new Map();

const send = (method, params) =>
  new Promise((resolve, reject) => {
    const id = nextId++;
    waiting.set(id, { resolve, reject });
    const body = Buffer.from(JSON.stringify({ jsonrpc: "2.0", id, method, params }));
    const header = Buffer.alloc(5);
    header.writeUInt32BE(body.length, 0);
    header.writeUInt8(0, 4);
    socket.write(Buffer.concat([header, body]));
  });

socket.on("data", (chunk) => {
  buffer = Buffer.concat([buffer, chunk]);
  while (buffer.length >= 5) {
    const length = buffer.readUInt32BE(0);
    if (buffer.length < 5 + length) break;
    const kind = buffer.readUInt8(4);
    const body = buffer.subarray(5, 5 + length);
    buffer = buffer.subarray(5 + length);
    if (kind !== 0) continue;
    const message = JSON.parse(body.toString("utf8"));
    const pending = waiting.get(message.id);
    if (!pending) continue;
    waiting.delete(message.id);
    if (message.error) pending.reject(new Error(JSON.stringify(message.error)));
    else pending.resolve(message.result);
  }
});
socket.on("error", (error) => {
  console.error(`cancel-timers: ${error.message}`);
  process.exit(1);
});

const timeout = setTimeout(() => {
  console.error("cancel-timers: no answer");
  process.exit(1);
}, 15000);

socket.on("connect", async () => {
  try {
    await send("hello", { protocol: [1, 1], client: "launcher", version: "0.0.0", build: "development", dev: secret });
    const menu = await send("launcher.menu", { hotkey: "Alt+Space" });
    const timers = menu?.timers ?? [];
    for (const timer of timers) await send("launcher.cancelTimer", { id: timer.id });
    console.log(`cancel-timers: ${timers.length} cancelled`);
    // The first-run walkthrough would take the panel over after the first
    // show, and the bench's keys would go to its page.
    await send("launcher.walkthrough.skip", {});
    console.log("cancel-timers: walkthrough skipped");
  } catch (error) {
    console.error(`cancel-timers: ${error.message}`);
  }
  clearTimeout(timeout);
  socket.end();
  process.exit(0);
});
