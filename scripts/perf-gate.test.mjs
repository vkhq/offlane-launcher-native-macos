// The perf gate's rules, on made-up runs: what fails it and what doesn't.
//   node --test scripts/perf-gate.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { measures, combine, judge, median } from "./perf-gate.mjs";

/** One run's results.json, every measure within its budget. */
function run(change = {}) {
  const r = {
    restNeverShown: { memoryMB: 22, cpuPercent: 0.02, idleWakeupsPerSecond: 0.03 },
    afterOneShow: { memoryMB5s: 34, memoryMB60s: 34, cpuPercent: 0.03, idleWakeupsPerSecond: 0.1 },
    firstLetter: {
      "safari:first": [40], "safari:second": [30], "safari:first at once": [40], "safari:third on": [25],
      "zoom:first": [40], "zoom:second": [30], "zoom:first at once": [30], "zoom:third on": [20],
    },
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

test("a burst's last key over 1.5× a single key fails, 5 ms apart as 80", () => {
  assert.deepEqual(failed([run({ bursts: { "safari 5 ms": [90] } })], {}), ['Burst "safari", keys 5 ms apart: last key']);
  assert.deepEqual(failed([run({ bursts: { "safari 80 ms": [90] } })], {}), ['Burst "safari", keys 80 ms apart: last key']);
});

test("a first letter over 1.5× the second letter, or slower than Classic, fails", () => {
  const name = (word) => `First letter "${word[0]}" from the empty query (Classic ${word === "safari" ? 73 : 46.3} ms)`;
  assert.deepEqual(failed([run()], {}), []);
  assert.deepEqual(failed([run({ firstLetter: { "safari:first": [46] } })], {}), [name("safari")]);
  // 1.5× the second letter would allow 60 ms; Classic's 46.3 is the lower.
  assert.deepEqual(failed([run({ firstLetter: { "zoom:first": [47], "zoom:second": [40] } })], {}), [name("zoom")]);
  assert.deepEqual(failed([run({ firstLetter: { "zoom:first": [46], "zoom:second": [40] } })], {}), []);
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
