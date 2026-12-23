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
//
// A time fails only when it is over its limit by more than 2 ms (the
// owner's rule, 19 Dec 2026): a smaller miss is a warning in the report
// (⚠️, with by how much), and the gate still passes. That holds for a
// budget and for the baseline alike (there: more than 10 % worse and more
// than 2 ms worse). Measures that aren't times (memory, CPU at rest,
// wakeups) have no such grace.
// A report-only measure (REPORT_ONLY below) is taken and shown like the
// others, and a miss of its budget is a warning whatever its size: it never
// fails the gate.
// With --runs n (the perf job: 5) it also fails when fewer than n runs
// finished, so a median is never taken over fewer runs than asked.
//
// The first letter is judged by the launcher's own part: each sample's
// time from the key to its rows laid out, less the core's own time for that
// search (its line in core-trace.txt beside the run's results, joined by the
// trace id). The core's time is shared with the Electron launcher and judged
// apart from this gate; the report shows it.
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

/** By how much a time may be over its limit and only warn: 2 ms. */
export const GRACE_MS = 2;

/**
 * That grace in a measure's own unit: 2 for ms, 0.002 for s; none for what
 * isn't a time (MB, %, /s).
 */
export const grace = (unit) => (unit === "ms" ? GRACE_MS : unit === "s" ? GRACE_MS / 1000 : 0);

/**
 * How a value stands to its limit: "over" when it is more than the grace
 * over it, "near" when it is over by the grace or less (a warning), nil
 * when it is within it.
 */
export function against(value, limit, unit) {
  if (typeof value !== "number" || typeof limit !== "number") return undefined;
  // Rounded, so float dust at the edge doesn't decide.
  const by = Math.round((value - limit) * 1e6) / 1e6;
  if (by <= 0) return undefined;
  return by > grace(unit) ? "over" : "near";
}

/** Whether a measure is judged against the baseline: memory, and CPU seconds of typing. */
export const gatesOnBaseline = (m) => m.unit === "MB" || m.unit === "s";

/** The Electron launcher's numbers on the owner's bench (app 1.12.0). */
export const CLASSIC = { firstLetter: { safari: 73.0, zoom: 46.3 } };

/**
 * Budgets missed by this version, accepted by the owner: shown ❌, not
 * failing. None now: the bursts at 5 ms (accepted for 0.10.1) are judged
 * again, as the core stops a search as soon as a later one comes and the
 * launcher asks every key at once.
 */
export const KNOWN_MISSES = {};

/**
 * Report-only measures, by name: taken and shown with their value, budget
 * and baseline like the others, but a budget missed is a warning (⚠️
 * report-only), never a failure, whatever the size of the miss, and is not
 * counted among the failed. (Not taken at all still fails: a bench that
 * broke passes nothing.)
 *
 * The 5 ms burst of "weather tokyo" (owner, 23 Dec 2026): on unchanged code
 * it passes on one run and fails on the next (32.8 ms against 27.4, 41.3
 * against 33.5, 38.9 against 33.9). Its budget is a ratio to the single key
 * after a pause, so it fails when that key happens to be fast, and the
 * burst's last answer replaces the whole result list, which costs more than
 * updating it. Back to judged (taken off this list) once replacing the
 * whole result list costs about what updating it does.
 */
export const REPORT_ONLY = ['Burst "weather tokyo", keys 5 ms apart: last key'];

/**
 * How much slower than a later key (the second letter) a first letter's own
 * part may be: the launcher's, the core's own time taken away from each.
 */
export const FIRST_LETTER = 1.5;

/**
 * The core's own lines (OFFLANE_TRACE=launcher), by trace id: what the core
 * says of each search, from `launcher-trace ` lines of its log.
 */
export function coreLines(text) {
  const byId = new Map();
  for (const line of (text ?? "").split("\n")) {
    const at = line.indexOf("launcher-trace ");
    if (at < 0) continue;
    try {
      const record = JSON.parse(line.slice(at + "launcher-trace ".length));
      if (record?.side === "core" && typeof record.id === "string") byId.set(record.id, record);
    } catch {
      // Not a whole line: left out.
    }
  }
  return byId;
}

/**
 * A first-letter measure's samples split in two, each joined by its trace
 * id to the core's line: `core`, the core's own time (from the request's
 * arrival to its answer written, `ms.sent`), and `own`, the sample less
 * that. A sample whose core line is missing is left out of both.
 */
export function splitByCore(results, key) {
  const totals = results.firstLetter?.[key] ?? [];
  const ids = results.firstLetterIds?.[key] ?? [];
  const lines = results.coreTrace instanceof Map ? results.coreTrace : new Map();
  const core = [];
  const own = [];
  totals.forEach((total, i) => {
    const sent = lines.get(ids[i])?.ms?.sent;
    if (typeof total !== "number" || typeof sent !== "number") return;
    core.push(sent);
    own.push(total - sent);
  });
  return { core, own };
}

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
    const one = word[0];
    const two = word.slice(0, 2);
    const classic = CLASSIC.firstLetter[word];
    // Key to rows, all of it: the core's time and the launcher's.
    add(`First letter "${one}" from the empty query (Classic ${classic} ms)`, median(first[`${word}:first`]), "ms");
    add(`Second letter "${two}"`, median(first[`${word}:second`]), "ms");
    // The launcher's own part: at most 1.5× a later key's (the second
    // letter's, as the owner's bench set them side by side).
    const firstSplit = splitByCore(results, `${word}:first`);
    const secondSplit = splitByCore(results, `${word}:second`);
    const secondOwn = median(secondSplit.own);
    add(`First letter "${one}": the launcher's own part (less the core's time)`, median(firstSplit.own), "ms",
      secondOwn === undefined ? undefined : FIRST_LETTER * secondOwn,
      (b) => `≤ ${FIRST_LETTER}× the second letter's own part (${fmt(b / FIRST_LETTER, "ms")})`);
    add(`Second letter "${two}": the launcher's own part`, secondOwn, "ms");
    // The core's own time, shared with the Electron launcher: shown, judged
    // apart from this gate.
    add(`First letter "${one}": the core's own time`, median(firstSplit.core), "ms");
    add(`Second letter "${two}": the core's own time`, median(secondSplit.core), "ms");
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
 * Each measure judged: { ...measure, baseline, missed, known, worse, lost,
 * near, reportOnly, ok }. `reportOnly` is a budget missed by a report-only
 * measure: shown as a warning, failing nothing (`missed` is false for it). `near` is a warning that fails nothing: a time over its
 * budget ("budget"), or more than 10 % worse than its baseline
 * ("baseline"), by the grace or less.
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
    const budget = taken ? against(m.value, m.budget, m.unit) : undefined;
    // A report-only measure over its budget is reported, not a miss.
    const reportOnly = budget === "over" && REPORT_ONLY.includes(m.name);
    const missed = budget === "over" && !reportOnly;
    const known = missed ? KNOWN_MISSES[m.name] : undefined;
    const gates = gatesOnBaseline(m);
    // Worse than the baseline: by more than 10 %, and (a time) by more
    // than the grace too.
    const tenth = taken && gates && worseThan(m.value, base);
    const based = tenth ? against(m.value, base, m.unit) : undefined;
    const worse = based === "over";
    const near = budget === "near" ? "budget" : based === "near" ? "baseline" : undefined;
    // A measure with a budget, or one the baseline has, that wasn't taken
    // fails too: a bench that broke passes nothing.
    const lost = !taken && (m.describe !== undefined || typeof base === "number");
    return { ...m, baseline: base, gates, missed, known, worse, lost, near, reportOnly, ok: (!missed || !!known) && !worse && !lost };
  });
}

/** A warning's words: over which limit, by how much, within the grace. */
export function warning(m) {
  const limit = m.near === "budget" ? m.budget : m.baseline;
  const which = m.near === "budget" ? "over budget" : "worse than baseline";
  // Always said in ms, seconds of CPU too.
  const by = (m.value - limit) * (m.unit === "s" ? 1000 : 1);
  return `⚠️ ${which} by ${fmt(by, "ms")} (within ${GRACE_MS} ms: passes)`;
}

/** A report-only miss's words: by how much over its budget, and that it fails nothing. */
export function reported(m) {
  return `⚠️ report-only: over budget by ${fmt(m.value - m.budget, m.unit)} (never fails)`;
}

export function report(judged, notes = [], runs = 1) {
  const lines = [
    `Medians over ${runs} run${runs === 1 ? "" : "s"}.`,
    "",
    "Baseline: gates marks the measures judged against it (more than 10 % worse fails); the others are held to their budgets alone.",
    "",
    `A time fails only when it is over its limit by more than ${GRACE_MS} ms; a smaller miss is a warning (⚠️) and passes.`,
    "",
    "Report-only measures are shown with their value, budget and baseline, and never fail: a budget missed is a warning (⚠️ report-only) whatever its size." +
      (REPORT_ONLY.length ? ` Report-only now: ${REPORT_ONLY.join("; ")}.` : ""),
    "",
    "| Measure | Native | Budget | Baseline | |",
    "| --- | --- | --- | --- | --- |",
    ...judged.map((m) => {
      const mark = m.missed
        ? m.known ? `❌ budget (known miss for ${m.known})` : "❌ budget"
        : m.worse ? "❌ worse than baseline"
        : m.lost ? (typeof m.value === "number" ? `❌ taken in ${m.runs} of ${runs} runs` : "❌ not taken")
        : m.reportOnly ? reported(m)
        : m.near ? warning(m) : "✅";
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
      .map((name) => readRun(path.join(where, name)));
    if (!runs.length && fs.existsSync(path.join(where, "results.json"))) runs.push(readRun(where));
    return runs;
  }
  return [readRun(path.dirname(where), path.basename(where))];
}

/** One run's results, with the core's own lines beside them (core-trace.txt), if any. */
export function readRun(folder, file = "results.json") {
  const results = JSON.parse(fs.readFileSync(path.join(folder, file), "utf8"));
  const trace = path.join(folder, "core-trace.txt");
  results.coreTrace = coreLines(fs.existsSync(trace) ? fs.readFileSync(trace, "utf8") : "");
  return results;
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
  const shown = judged.filter((m) => m.reportOnly);
  if (shown.length) {
    console.log(`perf gate: ${shown.length} report-only measure(s) over budget, shown and not failing: ` +
      shown.map((m) => `${m.name} (${reported(m)})`).join("; "));
  }
  const warned = judged.filter((m) => m.near);
  if (warned.length) {
    console.log(`perf gate: passed with ${warned.length} warning(s), each over its limit by ${GRACE_MS} ms or less: ` +
      warned.map((m) => `${m.name} (${warning(m)})`).join("; "));
  } else {
    console.log(shown.length
      ? "perf gate: passed; every judged measure within its budget and baseline"
      : "perf gate: every measure within its budget and baseline");
  }
}
