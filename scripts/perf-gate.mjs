#!/usr/bin/env node
// The performance gate: judges what scripts/perf/bench.swift measured
// against the launcher's budgets, and against perf/baseline.json (an
// accepted run's numbers). Given build/perf, it reads every run-N/results.json
// there and judges each measure's median over the runs (the perf job makes
// five); given one results.json, that run alone.
//
// It fails when a budget is missed (unless the miss is a known one for this
// version: still shown ❌, but not failing), when a measure with a budget
// wasn't taken, or when a measure that gates on the baseline is more than
// 10 % worse than it. Only memory and the CPU time of typing 20 queries gate
// on the baseline: they move little between GitHub's Macs. Times, CPU at
// rest and wakeups move more than that from one Mac to the next, so they
// are held to their budgets alone; the report still shows their baseline.
// With --runs n (the perf job: 5) it also fails when fewer than n runs
// finished, so a median is never taken over fewer runs than asked.
//   node scripts/perf-gate.mjs [build/perf | results.json] [--baseline perf/baseline.json]
//        [--write-baseline] [--report build/perf/report.md] [--runs n]
import fs from "node:fs";
import path from "node:path";

const args = process.argv.slice(2);
const option = (name, fallback) => {
  const at = args.indexOf(name);
  return at >= 0 && args[at + 1] ? args[at + 1] : fallback;
};
const valued = new Set(["--baseline", "--report", "--runs"]);
const inputPath =
  args.find((a, i) => !a.startsWith("--") && !(i > 0 && valued.has(args[i - 1]))) ?? "build/perf";
const baselinePath = option("--baseline", "perf/baseline.json");
const writeBaseline = args.includes("--write-baseline");
const runsAsked = Number(option("--runs", "0"));

/** How much worse than its baseline a measure that gates on it may be: 10 %. */
export const WORSE = 0.1;

/** Whether a measure is judged against the baseline: memory, and CPU seconds of typing. */
export const gatesOnBaseline = (m) => m.unit === "MB" || m.unit === "s";

/** The Electron launcher's numbers on the owner's bench (app 1.12.0). */
export const CLASSIC = { firstLetter: { safari: 73.0, zoom: 46.3 } };

/**
 * Budgets missed by a version and accepted by the owner: shown ❌, not
 * failing. None now: 0.10.1's (the bursts at 5 ms) are met since 0.10.2.
 */
export const KNOWN_MISSES = {};

/** How much slower than a later key (the second letter) a first letter may be. */
export const FIRST_LETTER = 1.5;

/** How much more memory 50 queries may leave than one show, in the same run. */
export const GROWTH_MB = 5;

export function median(values) {
  const sorted = (values ?? []).filter((v) => typeof v === "number" && Number.isFinite(v)).sort((a, b) => a - b);
  if (!sorted.length) return undefined;
  const middle = Math.floor(sorted.length / 2);
  return sorted.length % 2 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2;
}

const round = (v) => (typeof v === "number" ? Math.round(v * 100) / 100 : undefined);
const fmt = (v, unit) => (typeof v === "number" ? `${round(v)} ${unit}` : "not taken");

/**
 * One run's measures, each { name, value, unit, budget?, describe? }: budget
 * is the most the value may be, describe(budget) says it; a measure without
 * one is held to its baseline only.
 */
export function measures(results) {
  const list = [];
  const add = (name, value, unit, budget, describe) => list.push({ name, value, unit, budget, describe });
  const fixed = (text) => () => text;
  const rest = (key, label) => {
    const r = results[key];
    if (!r) return;
    add(`CPU at rest, ${label}`, r.cpuPercent, "%", 0.1, fixed("< 0.1 %"));
    add(`Idle wakeups at rest, ${label}`, r.idleWakeupsPerSecond, "/s", 1, fixed("< 1 /s"));
  };
  if (results.restNeverShown) add("Memory at rest, never shown", results.restNeverShown.memoryMB, "MB", 40, fixed("< 40 MB"));
  rest("restNeverShown", "never shown");
  const after = results.afterOneShow;
  if (after) {
    add("Memory 5 s after one show", after.memoryMB5s, "MB", 40, fixed("< 40 MB"));
    add("Memory 60 s after one show", after.memoryMB60s, "MB", 40, fixed("< 40 MB"));
    add("CPU at rest after one show", after.cpuPercent, "%", 0.1, fixed("< 0.1 %"));
    add("Idle wakeups at rest after one show", after.idleWakeupsPerSecond, "/s", 1, fixed("< 1 /s"));
  }
  const first = results.firstLetter ?? {};
  for (const word of ["safari", "zoom"]) {
    // At most 1.5× a later key (the second letter, as the owner's bench
    // set them side by side), and no slower than Classic.
    const second = median(first[`${word}:second`]);
    const classic = CLASSIC.firstLetter[word];
    add(`First letter "${word[0]}" from the empty query (Classic ${classic} ms)`, median(first[`${word}:first`]), "ms",
      second === undefined ? undefined : Math.min(FIRST_LETTER * second, classic),
      (b) => `≤ ${fmt(b, "ms")}: ${FIRST_LETTER}× the second letter, at most Classic (${classic} ms)`);
    add(`Second letter "${word.slice(0, 2)}"`, second, "ms");
    add(`First letter "${word[0]}" typed at once after the hotkey`, median(first[`${word}:first at once`]), "ms");
    add(`Later keys of "${word}" (third on)`, median(first[`${word}:third on`]), "ms");
  }
  const bursts = results.bursts ?? {};
  for (const word of ["safari", "weather tokyo"]) {
    const single = median(bursts[`${word} single key`]);
    add(`"${word}": a single key after a pause`, single, "ms");
    for (const apart of [5, 80]) {
      add(`Burst "${word}", keys ${apart} ms apart: last key`, median(bursts[`${word} ${apart} ms`]), "ms",
        single === undefined ? undefined : 1.5 * single, (b) => `≤ 1.5× a single key (${fmt(b / 1.5, "ms")})`);
    }
  }
  if (results.longQuery?.length) {
    add('"convert video to gif" 80 ms a key: median key', median(results.longQuery), "ms");
  }
  const typing = results.typing20;
  if (typing) {
    add("CPU time typing 20 queries: launcher", typing.launcherCpuSeconds, "s");
    add("CPU time typing 20 queries: launcher and core", typing.launcherCpuSeconds + typing.coreCpuSeconds, "s",
      11.24, fixed("≤ Classic's all of Offlane (11.24 s)"));
  }
  const fifty = results.after50Queries?.memoryMB;
  if (typeof fifty === "number") {
    add("Memory after 50 queries", fifty, "MB");
    const shown = after?.memoryMB60s;
    add("Memory after 50 queries, over 60 s after one show", typeof shown === "number" ? fifty - shown : undefined, "MB",
      GROWTH_MB, fixed(`≤ ${GROWTH_MB} MB more`));
  }
  rest("restAfterUse", "after use");
  return list;
}

/** Several runs' measures as one: each value's and budget's median over the runs. */
export function combine(lists) {
  const byName = new Map();
  for (const list of lists) {
    for (const m of list) {
      const entry = byName.get(m.name) ?? { ...m, values: [], budgets: [] };
      entry.values.push(m.value);
      entry.budgets.push(m.budget);
      byName.set(m.name, entry);
    }
  }
  return [...byName.values()].map(({ values, budgets, ...m }) => ({
    ...m,
    value: round(median(values)),
    budget: round(median(budgets)),
    runs: values.filter((v) => typeof v === "number" && Number.isFinite(v)).length,
  }));
}

/** Whether `value` is more than 10 % worse than its baseline `base`. */
export function worseThan(value, base) {
  if (typeof value !== "number" || typeof base !== "number") return false;
  return value > base * (1 + WORSE);
}

/**
 * Each measure judged: { ...measure, baseline, missed, known, worse, lost, ok }.
 * With `runs` (how many runs were asked), a measure taken in fewer of them
 * is lost too: a median is never taken over fewer runs than asked. A
 * measure the baseline has that no run took at all (a bench that stopped
 * early) is lost as well.
 */
export function judge(list, baseline, runs = 0) {
  const names = new Set(list.map((m) => m.name));
  const absent = Object.keys(baseline ?? {})
    .filter((name) => !names.has(name))
    .map((name) => ({ name, value: undefined, unit: "" }));
  return [...list, ...absent].map((m) => {
    const base = baseline?.[m.name];
    const short = runs > 0 && typeof m.runs === "number" && m.runs < runs;
    const taken = typeof m.value === "number" && Number.isFinite(m.value) && !short;
    const missed = taken && typeof m.budget === "number" ? m.value > m.budget : false;
    const known = missed ? KNOWN_MISSES[m.name] : undefined;
    const gates = gatesOnBaseline(m);
    const worse = taken && gates && worseThan(m.value, base);
    // A measure with a budget, or one the baseline has, that wasn't taken
    // fails too: a bench that broke passes nothing.
    const lost = !taken && (m.describe !== undefined || typeof base === "number");
    return { ...m, baseline: base, gates, missed, known, worse, lost, ok: (!missed || !!known) && !worse && !lost };
  });
}

export function report(judged, notes = [], runs = 1) {
  const lines = [
    `Medians over ${runs} run${runs === 1 ? "" : "s"}.`,
    "",
    "Baseline: gates marks the measures judged against it (more than 10 % worse fails); the others are held to their budgets alone.",
    "",
    "| Measure | Native | Budget | Baseline | |",
    "| --- | --- | --- | --- | --- |",
    ...judged.map((m) => {
      const mark = m.missed
        ? m.known ? `❌ budget (known miss for ${m.known})` : "❌ budget"
        : m.worse ? "❌ worse than baseline"
        : m.lost ? (typeof m.value === "number" ? `❌ taken in ${m.runs} of ${runs} runs` : "❌ not taken") : "✅";
      const budget = m.describe && typeof m.budget === "number" ? m.describe(m.budget) : "";
      return `| ${m.name} | ${fmt(m.value, m.unit)} | ${budget} | ${fmt(m.baseline, m.unit)}${m.gates ? " (gates)" : ""} | ${mark} |`;
    }),
  ];
  for (const note of notes) lines.push("", `Note: ${note}`);
  return lines.join("\n") + "\n";
}

/** The runs' results: every run-N/results.json in a folder, or one file. */
export function readRuns(where) {
  if (fs.statSync(where).isDirectory()) {
    const runs = fs
      .readdirSync(where)
      .filter((name) => /^run-\d+$/.test(name) && fs.existsSync(path.join(where, name, "results.json")))
      .sort((a, b) => Number(a.slice(4)) - Number(b.slice(4)))
      .map((name) => JSON.parse(fs.readFileSync(path.join(where, name, "results.json"), "utf8")));
    if (!runs.length && fs.existsSync(path.join(where, "results.json"))) {
      runs.push(JSON.parse(fs.readFileSync(path.join(where, "results.json"), "utf8")));
    }
    return runs;
  }
  return [JSON.parse(fs.readFileSync(where, "utf8"))];
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const folder = fs.existsSync(inputPath) && fs.statSync(inputPath).isDirectory() ? inputPath : path.dirname(inputPath);
  const reportPath = option("--report", path.join(folder, "report.md"));
  const runs = fs.existsSync(inputPath) ? readRuns(inputPath) : [];
  if (!runs.length) {
    console.error(`perf gate: no results in ${inputPath}`);
    process.exit(1);
  }
  const list = combine(runs.map(measures));
  if (writeBaseline) {
    const base = Object.fromEntries(list.filter((m) => typeof m.value === "number").map((m) => [m.name, m.value]));
    fs.mkdirSync(path.dirname(baselinePath), { recursive: true });
    fs.writeFileSync(baselinePath, JSON.stringify(base, null, 2) + "\n");
    console.log(`wrote ${baselinePath} (${Object.keys(base).length} measures, medians over ${runs.length} runs)`);
  }
  const baseline = fs.existsSync(baselinePath) ? JSON.parse(fs.readFileSync(baselinePath, "utf8")) : {};
  const judged = judge(list, baseline, runsAsked);
  const notes = runs.flatMap((r, i) => (r.notes ?? []).map((n) => (runs.length > 1 ? `run ${i + 1}: ${n}` : n)));
  const text = report(judged, notes, runs.length);
  fs.mkdirSync(path.dirname(reportPath), { recursive: true });
  fs.writeFileSync(reportPath, text);
  process.stdout.write(text);
  if (process.env.GITHUB_STEP_SUMMARY) fs.appendFileSync(process.env.GITHUB_STEP_SUMMARY, `## Performance\n\n${text}`);
  const failed = judged.filter((m) => !m.ok);
  if (runs.length < runsAsked) {
    console.error(`perf gate: ${runs.length} of ${runsAsked} runs finished; the medians need them all`);
    process.exit(1);
  }
  if (runs.some((r) => r.quick)) console.log("(quick runs: judged, but rounds are fewer)");
  if (failed.length) {
    console.error(`perf gate: ${failed.length} measure(s) failed: ${failed.map((m) => m.name).join("; ")}`);
    process.exit(1);
  }
  console.log("perf gate: every measure within its budget and baseline");
}
