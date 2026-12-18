// The perf gate's rules, on made-up runs: what fails it and what doesn't.
//   node --test scripts/perf-gate.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { measures, combine, judge, median, coreLines, splitByCore, KNOWN_MISSES } from "./perf-gate.mjs";

/** One run's results.json, every measure within its budget. */
function run(change = {}) {
  const r = {
    restNeverShown: { memoryMB: 22, cpuPercent: 0.02, idleWakeupsPerSecond: 0.03 },
    afterOneShow: { memoryMB5s: 34, memoryMB60s: 34, cpuPercent: 0.03, idleWakeupsPerSecond: 0.1 },
    firstLetter: {
      "safari:first": [50], "safari:second": [30], "safari:first at once": [40], "safari:third on": [25],
      "zoom:first": [40], "zoom:second": [30], "zoom:first at once": [30], "zoom:third on": [20],
    },
    // The core's own time for each first-letter sample, joined by its id.
    core: { "safari:first": [20], "safari:second": [8], "zoom:first": [12], "zoom:second": [8] },
    bursts: {
      "safari single key": [30], "safari 5 ms": [40], "safari 80 ms": [25],
      "weather tokyo single key": [20], "weather tokyo 5 ms": [25], "weather tokyo 80 ms": [18],
    },
    longQuery: [19],
    typing20: { launcherCpuSeconds: 9, coreCpuSeconds: 1 },
    after50Queries: { memoryMB: 38 },
    restAfterUse: { cpuPercent: 0.03, idleWakeupsPerSecond: 0.1 },
  };
  for (const [key, value] of Object.entries(change)) r[key] = { ...r[key], ...value };
  // Each sample's trace id is its key and place; the core's lines, as
  // core-trace.txt would give them.
  r.firstLetterIds = Object.fromEntries(
    Object.entries(r.firstLetter).map(([key, values]) => [key, values.map((_, i) => `${key}#${i}`)]));
  r.coreTrace = new Map(Object.entries(r.core).flatMap(([key, values]) =>
    values.map((sent, i) => [`${key}#${i}`, { side: "core", id: `${key}#${i}`, ms: { sent } }])));
  delete r.core;
  return r;
}

/** Every measure of `r` as its own baseline. */
const baselineOf = (r) => Object.fromEntries(combine([measures(r)]).map((m) => [m.name, m.value]));
const failed = (runs, baseline) =>
  judge(combine(runs.map(measures)), baseline).filter((m) => !m.ok).map((m) => m.name);

test("a run like its baseline passes", () => {
  assert.deepEqual(failed([run()], baselineOf(run())), []);
});

test("each measure is judged by its median over the runs", () => {
  assert.equal(median([3, 1, 2, 100, 4]), 3);
  const runs = [0.02, 0.5, 0.03, 0.04, 0.02].map((cpu) => run({ restNeverShown: { cpuPercent: cpu } }));
  assert.deepEqual(failed(runs, baselineOf(run())), []);
});

test("a budget missed fails", () => {
  assert.deepEqual(failed([run({ restAfterUse: { idleWakeupsPerSecond: 2 } })], {}), ["Idle wakeups at rest, after use"]);
  assert.deepEqual(failed([run({ afterOneShow: { memoryMB60s: 45 } })], {}).includes("Memory 60 s after one show"), true);
});

test("the bursts at 5 ms are a known miss: shown missed, not failing", () => {
  const judged = judge(combine([measures(run({ bursts: { "safari 5 ms": [90] } }))]), {});
  const burst = judged.find((m) => m.name === 'Burst "safari", keys 5 ms apart: last key');
  assert.equal(burst.missed, true);
  assert.equal(burst.known, KNOWN_MISSES[burst.name]);
  assert.equal(burst.ok, true);
  assert.deepEqual(failed([run({ bursts: { "safari 80 ms": [90] } })], {}), ['Burst "safari", keys 80 ms apart: last key']);
});

test("the first letter is judged by the launcher's own part: the core's time taken away", () => {
  const own = (word) => `First letter "${word[0]}": the launcher's own part (less the core's time)`;
  assert.deepEqual(failed([run()], {}), []);
  // 50 in all is 1.67× the second letter's 30, but its own part (30) is
  // 1.36× the second's (22): the core's 20 ms is not the launcher's.
  const judged = judge(combine([measures(run())]), {});
  const first = judged.find((m) => m.name === own("safari"));
  assert.equal(first.value, 30);
  assert.equal(first.budget, 33);
  assert.equal(judged.find((m) => m.name === `First letter "s": the core's own time`).value, 20);
  assert.equal(judged.find((m) => m.name === `Second letter "sa": the core's own time`).value, 8);
  // The totals are shown with no budget.
  assert.equal(judged.find((m) => m.name.startsWith('First letter "s" from the empty query')).budget, undefined);
  // An own part over 1.5× the second letter's fails, whatever the core took.
  assert.deepEqual(failed([run({ firstLetter: { "safari:first": [54] } })], {}), [own("safari")]);
  assert.deepEqual(failed([run({ firstLetter: { "zoom:first": [40] }, core: { "zoom:first": [3] } })], {}), [own("zoom")]);
  // A slow core alone fails nothing here.
  assert.deepEqual(failed([run({ firstLetter: { "zoom:first": [90] }, core: { "zoom:first": [62] } })], {}), []);
});

test("a first letter with no core line to join can't be judged, and fails", () => {
  const r = run();
  r.coreTrace = new Map();
  assert.deepEqual(failed([r], {}), [
    `First letter "s": the launcher's own part (less the core's time)`,
    `First letter "z": the launcher's own part (less the core's time)`,
  ]);
});

test("the core's lines are read from its log by id, and joined sample by sample", () => {
  const text = [
    "something else",
    'launcher-trace {"side":"core","id":"1a2b3c4d","q":"s","at":1,"ms":{"search":15.2,"sent":19.8}}',
    'launcher-trace {"side":"native","id":"1a2b3c4d","q":"s","at":1,"ms":{"laidOut":50}}',
    'launcher-trace {"side":"core","id":"5e6f7a8b","q":"s","at":2,"ms":{"sent":10}}',
    'launcher-trace {"side":"core","id":"broken',
  ].join("\n");
  const lines = coreLines(text);
  assert.deepEqual([...lines.keys()], ["1a2b3c4d", "5e6f7a8b"]);
  const split = splitByCore({
    firstLetter: { "safari:first": [50, 40, 30] },
    firstLetterIds: { "safari:first": ["1a2b3c4d", "00000000", "5e6f7a8b"] },
    coreTrace: lines,
  }, "safari:first");
  assert.deepEqual(split.core, [19.8, 10]);
  assert.deepEqual(split.own.map((v) => Math.round(v * 10) / 10), [30.2, 20]);
});

test("memory after 50 queries may grow at most 5 MB over the show", () => {
  assert.deepEqual(failed([run({ after50Queries: { memoryMB: 39 } })], {}), []);
  assert.deepEqual(failed([run({ after50Queries: { memoryMB: 39.5 } })], {}), [
    "Memory after 50 queries, over 60 s after one show",
  ]);
});

test("only memory and the 20 queries' CPU time gate on the baseline, at 10 %", () => {
  const base = baselineOf(run());
  // Times, CPU at rest and wakeups: far worse than the baseline, within budget.
  const moved = run({
    restNeverShown: { cpuPercent: 0.09, idleWakeupsPerSecond: 0.9 },
    firstLetter: { "zoom:third on": [400] },
    bursts: { "weather tokyo 80 ms": [29] },
  });
  assert.deepEqual(failed([moved], base), []);
  assert.deepEqual(failed([run({ restNeverShown: { memoryMB: 24 } })], base), []);
  assert.deepEqual(failed([run({ restNeverShown: { memoryMB: 24.5 } })], base), ["Memory at rest, never shown"]);
  assert.deepEqual(failed([run({ typing20: { launcherCpuSeconds: 9.5 } })], base), []);
  assert.deepEqual(failed([run({ typing20: { launcherCpuSeconds: 9.95 } })], base), [
    "CPU time typing 20 queries: launcher",
  ]);
});

test("a measure with a budget or a baseline that wasn't taken fails", () => {
  const r = run();
  delete r.longQuery;
  assert.deepEqual(failed([r], baselineOf(run())), ['"convert video to gif" 80 ms a key: median key']);
  // A bench that stopped early: what the baseline has and no run took fails.
  const s = run();
  delete s.restAfterUse;
  assert.deepEqual(failed([s], baselineOf(run())), ["CPU at rest, after use", "Idle wakeups at rest, after use"]);
});

test("a measure taken in fewer runs than asked fails", () => {
  const partial = run();
  delete partial.typing20;
  const runs = [run(), run(), partial, run(), run()];
  const judged = judge(combine(runs.map(measures)), baselineOf(run()), 5);
  assert.deepEqual(judged.filter((m) => !m.ok).map((m) => m.name), [
    "CPU time typing 20 queries: launcher",
    "CPU time typing 20 queries: launcher and core",
  ]);
  assert.deepEqual(judge(combine(runs.map(measures)), baselineOf(run())).filter((m) => !m.ok), []);
});
