// The perf gate's rules, on made-up runs: what fails it and what doesn't.
//   node --test scripts/perf-gate.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { measures, combine, judge, median, coreLines, splitByCore, report, against, grace, KNOWN_MISSES, REPORT_ONLY } from "./perf-gate.mjs";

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

test("the bursts are judged: a last key over 1.5× a single key fails", () => {
  assert.deepEqual(KNOWN_MISSES, {});
  assert.deepEqual(failed([run({ bursts: { "safari 5 ms": [90] } })], {}), ['Burst "safari", keys 5 ms apart: last key']);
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
  assert.deepEqual(failed([run({ firstLetter: { "safari:first": [56] } })], {}), [own("safari")]);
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

test("a time over its budget by 2 ms or less is a warning and passes; by more, it fails", () => {
  const own = `First letter "s": the launcher's own part (less the core's time)`;
  const of = (total) => judge(combine([measures(run({ firstLetter: { "safari:first": [total] } }))]), {})
    .find((m) => m.name === own);
  // The budget is 33 ms (1.5× the second letter's own 22); the core's 20 ms taken away.
  const within = of(53);
  assert.deepEqual([within.value, within.near, within.missed, within.ok], [33, undefined, false, true]);
  const justUnder = of(54.99);
  assert.deepEqual([justUnder.value, justUnder.near, justUnder.missed, justUnder.ok], [34.99, "budget", false, true]);
  const atTheEdge = of(55);
  assert.deepEqual([atTheEdge.near, atTheEdge.missed, atTheEdge.ok], ["budget", false, true]);
  const justOver = of(55.01);
  assert.deepEqual([justOver.value, justOver.near, justOver.missed, justOver.ok], [35.01, undefined, true, false]);
  // The run of 19 Dec: 35 ms against 33.75.
  assert.equal(against(35, 33.75, "ms"), "near");
  assert.equal(against(35.76, 33.75, "ms"), "over");
  // Shown as a warning with by how much; a miss as before.
  const lines = (m) => report([m], [], 1).split("\n").filter((line) => line.startsWith(`| ${own}`));
  assert.match(lines(justUnder)[0], /⚠️ over budget by 1\.99 ms \(within 2 ms: passes\) \|$/);
  assert.match(lines(justOver)[0], /❌ budget \|$/);
  assert.match(lines(within)[0], /✅ \|$/);
  // A burst's last key, the same rule: 45 is the budget (1.5× 30).
  const burst = (last) => failed([run({ bursts: { "safari 5 ms": [last] } })], {});
  assert.deepEqual(burst(47), []);
  assert.deepEqual(burst(47.01), ['Burst "safari", keys 5 ms apart: last key']);
});

test("what isn't a time has no grace: memory, CPU at rest and wakeups fail by any miss", () => {
  assert.deepEqual([grace("ms"), grace("s"), grace("MB"), grace("%"), grace("/s")], [2, 0.002, 0, 0, 0]);
  assert.deepEqual(failed([run({ restNeverShown: { memoryMB: 40.01 } })], {}), ["Memory at rest, never shown"]);
  assert.deepEqual(failed([run({ restAfterUse: { cpuPercent: 0.11 } })], {}), ["CPU at rest, after use"]);
  assert.deepEqual(failed([run({ restAfterUse: { idleWakeupsPerSecond: 1.01 } })], {}), ["Idle wakeups at rest, after use"]);
});

test("against the baseline a time fails only when more than 10 % and more than 2 ms worse", () => {
  // Seconds of CPU: 2 ms is 0.002 s.
  const cpu = { name: "CPU time", unit: "s" };
  const one = (m, base) => judge([m], { [m.name]: base })[0];
  // More than 10 % worse, by 2 ms or less: a warning.
  const near = one({ ...cpu, value: 0.0115 }, 0.01);
  assert.deepEqual([near.near, near.worse, near.ok], ["baseline", false, true]);
  assert.match(report([near], [], 1), /⚠️ worse than baseline by 1\.5 ms \(within 2 ms: passes\)/);
  // More than 10 % and more than 2 ms worse: fails.
  const over = one({ ...cpu, value: 0.0125 }, 0.01);
  assert.deepEqual([over.near, over.worse, over.ok], [undefined, true, false]);
  // More than 2 ms worse but within 10 %: passes, no warning.
  const within = one({ ...cpu, value: 9.5 }, 9);
  assert.deepEqual([within.near, within.worse, within.ok], [undefined, false, true]);
  // Memory gates at 10 % alone.
  const memory = one({ name: "Memory", unit: "MB", value: 24.5 }, 22);
  assert.deepEqual([memory.near, memory.worse, memory.ok], [undefined, true, false]);
});

test("the 5 ms burst of \"weather tokyo\" is report-only: shown as a warning, never failing", () => {
  const tokyo5 = 'Burst "weather tokyo", keys 5 ms apart: last key';
  assert.deepEqual(REPORT_ONLY, [tokyo5]);
  const row = (judged, name) => report(judged, [], 1).split("\n").find((line) => line.startsWith(`| ${name} |`));
  // Only it over its budget (30 ms, 1.5× the single key's 20): passes, by any miss.
  for (const last of [32.01, 41.3, 500]) {
    const judged = judge(combine([measures(run({ bursts: { "weather tokyo 5 ms": [last] } }))]), {});
    assert.deepEqual(judged.filter((m) => !m.ok), []);
    const m = judged.find((j) => j.name === tokyo5);
    assert.deepEqual([m.value, m.budget, m.reportOnly, m.missed, m.ok], [last, 30, true, false, true]);
  }
  // Still in the table with its value, budget and baseline, marked as a warning.
  const over = judge(combine([measures(run({ bursts: { "weather tokyo 5 ms": [41.3] } }))]), { [tokyo5]: 25 });
  assert.equal(row(over, tokyo5),
    `| ${tokyo5} | 41.3 ms | ≤ 1.5× a single key (20 ms) | 25 ms | ⚠️ report-only: over budget by 11.3 ms (never fails) |`);
  assert.doesNotMatch(row(over, tokyo5), /❌/);
  assert.match(report(over, [], 1), /Report-only measures are shown .* and never fail/);
  // Within its budget, or within the grace, it reads as any other measure.
  const within = judge(combine([measures(run())]), {});
  assert.match(row(within, tokyo5), /✅ \|$/);
  const near = judge(combine([measures(run({ bursts: { "weather tokyo 5 ms": [31.5] } }))]), {});
  assert.match(row(near, tokyo5), /⚠️ over budget by 1\.5 ms \(within 2 ms: passes\) \|$/);
});

test("a report-only miss beside another measure's miss: the gate fails, naming only the other", () => {
  assert.deepEqual(
    failed([run({ bursts: { "weather tokyo 5 ms": [41.3] }, restAfterUse: { idleWakeupsPerSecond: 2 } })], {}),
    ["Idle wakeups at rest, after use"]);
  assert.deepEqual(
    failed([run({ bursts: { "weather tokyo 5 ms": [41.3], "safari 5 ms": [90] } })], {}),
    ['Burst "safari", keys 5 ms apart: last key']);
});

test("only that burst is report-only: the 80 ms \"weather tokyo\" and the 5 ms \"safari\" bursts still fail", () => {
  assert.deepEqual(failed([run({ bursts: { "weather tokyo 80 ms": [41.3] } })], {}),
    ['Burst "weather tokyo", keys 80 ms apart: last key']);
  assert.deepEqual(failed([run({ bursts: { "safari 5 ms": [47.01] } })], {}),
    ['Burst "safari", keys 5 ms apart: last key']);
  assert.deepEqual(failed([run({ bursts: { "safari 80 ms": [90] } })], {}),
    ['Burst "safari", keys 80 ms apart: last key']);
});

test("a report-only measure that wasn't taken still fails: a bench that broke passes nothing", () => {
  const r = run();
  delete r.bursts["weather tokyo 5 ms"];
  assert.deepEqual(failed([r], {}), ['Burst "weather tokyo", keys 5 ms apart: last key']);
});
