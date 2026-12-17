#!/usr/bin/env node
// The performance gate: judges what scripts/perf/bench.swift measured
// (build/perf/results.json) against the launcher's budgets, and against
// perf/baseline.json (the last accepted run's numbers). Fails when a budget
// is missed, or a measure is more than 10 % worse than its baseline (and
// worse by more than its unit's noise floor, so a 0.02 % CPU reading or a
// 1 ms wobble can't fail it alone).
//   node scripts/perf-gate.mjs [results.json] [--baseline perf/baseline.json]
//        [--write-baseline] [--report build/perf/report.md]
import fs from "node:fs";
import path from "node:path";

const args = process.argv.slice(2);
const option = (name, fallback) => {
  const at = args.indexOf(name);
  return at >= 0 && args[at + 1] ? args[at + 1] : fallback;
};
const valued = new Set(["--baseline", "--report"]);
const resultsPath =
  args.find((a, i) => !a.startsWith("--") && !(i > 0 && valued.has(args[i - 1]))) ?? "build/perf/results.json";
const baselinePath = option("--baseline", "perf/baseline.json");
const reportPath = option("--report", path.join(path.dirname(resultsPath), "report.md"));
const writeBaseline = args.includes("--write-baseline");

/** How much worse than the baseline a measure may be: 10 %, and its unit's noise. */
export const WORSE = 0.1;
// A key's time moves by more than 10 % between GitHub's Macs (batch 40's
// first letter: 20 to 44 ms on the same code), hence 15 ms for ms.
export const FLOOR = { ms: 15, MB: 3, "%": 0.03, "/s": 0.5, s: 0.5 };

/** The Electron launcher's numbers on the same bench (app 1.12.0). */
export const CLASSIC = { firstLetter: { safari: 73.0, zoom: 46.3 } };

export function median(values) {
  const sorted = (values ?? []).filter((v) => typeof v === "number").sort((a, b) => a - b);
  if (!sorted.length) return undefined;
  const middle = Math.floor(sorted.length / 2);
  return sorted.length % 2 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2;
}

const round = (v) => (typeof v === "number" ? Math.round(v * 100) / 100 : undefined);
const fmtMs = (v) => (typeof v === "number" ? `${round(v)} ms` : "not taken");

/**
 * The measures, each { name, value, unit, budget?, budgetText? }: budget is
 * the most the value may be; a measure without one is held to its baseline only.
 */
export function measures(results) {
  const list = [];
  const add = (name, value, unit, budget, budgetText) =>
    list.push({ name, value: round(value), unit, budget: round(budget), budgetText });
  const rest = (key, label) => {
    const r = results[key];
    if (!r) return;
    add(`CPU at rest, ${label}`, r.cpuPercent, "%", 0.1, "< 0.1 %");
    add(`Idle wakeups at rest, ${label}`, r.idleWakeupsPerSecond, "/s", 1, "< 1 /s");
  };
  if (results.restNeverShown) add("Memory at rest, never shown", results.restNeverShown.memoryMB, "MB", 40, "< 40 MB");
  rest("restNeverShown", "never shown");
  const after = results.afterOneShow;
  if (after) {
    add("Memory 5 s after one show", after.memoryMB5s, "MB", 40, "< 40 MB");
    add("Memory 60 s after one show", after.memoryMB60s, "MB", 40, "< 40 MB");
    add("CPU at rest after one show", after.cpuPercent, "%", 0.1, "< 0.1 %");
    add("Idle wakeups at rest after one show", after.idleWakeupsPerSecond, "/s", 1, "< 1 /s");
  }
  const first = results.firstLetter ?? {};
  for (const word of ["safari", "zoom"]) {
    const one = median(first[`${word}:first`]);
    const later = median(first[`${word}:third on`]);
    const second = median(first[`${word}:second`]);
    // Held to its baseline only: its budget (≤ 1.5× a later key, ≤
    // Classic) waits for the owner to move the first letter into the gate.
    add(`First letter "${word[0]}" from the empty query (Classic ${CLASSIC.firstLetter[word]} ms)`, one, "ms");
    add(`Second letter "${word.slice(0, 2)}"`, second, "ms");
    add(`First letter "${word[0]}" typed at once after the hotkey`, median(first[`${word}:first at once`]), "ms");
    add(`Later keys of "${word}" (third on)`, later, "ms");
  }
  const bursts = results.bursts ?? {};
  for (const word of ["safari", "weather tokyo"]) {
    const single = median(bursts[`${word} single key`]);
    add(`"${word}": a single key after a pause`, single, "ms");
    for (const apart of [5, 80]) {
      add(`Burst "${word}", keys ${apart} ms apart: last key`, median(bursts[`${word} ${apart} ms`]), "ms",
        single === undefined ? undefined : 1.5 * single, `≤ 1.5× a single key (${fmtMs(single)})`);
    }
  }
  if (results.longQuery?.length) {
    add('"convert video to gif" 80 ms a key: median key', median(results.longQuery), "ms");
  }
  const typing = results.typing20;
  if (typing) {
    add("CPU time typing 20 queries: launcher", typing.launcherCpuSeconds, "s");
    add("CPU time typing 20 queries: launcher and core", typing.launcherCpuSeconds + typing.coreCpuSeconds, "s",
      11.24, "≤ Classic's all of Offlane (11.24 s)");
  }
  if (results.after50Queries) add("Memory after 50 queries", results.after50Queries.memoryMB, "MB", 40, "< 40 MB");
  rest("restAfterUse", "after use");
  return list;
}

/** Each measure judged: { ...measure, baseline, missed, worse, ok }. */
export function judge(list, baseline) {
  return list.map((m) => {
    const base = baseline?.[m.name];
    const taken = typeof m.value === "number" && Number.isFinite(m.value);
    const missed = taken && typeof m.budget === "number" ? m.value > m.budget : false;
    const floor = FLOOR[m.unit] ?? 0;
    const worse = taken && typeof base === "number" ? m.value > base * (1 + WORSE) + floor : false;
    // A measure with a budget, or one the baseline has, that this run
    // didn't take fails too: a bench that broke passes nothing.
    const lost = !taken && (m.budgetText !== undefined || typeof base === "number");
    return { ...m, baseline: base, missed, worse, lost, ok: !missed && !worse && !lost };
  });
}

export function report(judged, results) {
  const fmt = (v, unit) => (typeof v === "number" ? `${v} ${unit}` : "not taken");
  const lines = [
    "| Measure | Native | Budget | Baseline | |",
    "| --- | --- | --- | --- | --- |",
    ...judged.map((m) => {
      const mark = m.missed ? "❌ budget" : m.worse ? "❌ >10 % worse" : m.lost ? "❌ not taken" : "✅";
      return `| ${m.name} | ${fmt(m.value, m.unit)} | ${m.budgetText ?? ""} | ${fmt(m.baseline, m.unit)} | ${mark} |`;
    }),
  ];
  for (const note of results.notes ?? []) lines.push("", `Note: ${note}`);
  return lines.join("\n") + "\n";
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const results = JSON.parse(fs.readFileSync(resultsPath, "utf8"));
  const list = measures(results);
  if (writeBaseline) {
    const base = Object.fromEntries(list.filter((m) => typeof m.value === "number").map((m) => [m.name, m.value]));
    fs.mkdirSync(path.dirname(baselinePath), { recursive: true });
    fs.writeFileSync(baselinePath, JSON.stringify(base, null, 2) + "\n");
    console.log(`wrote ${baselinePath} (${Object.keys(base).length} measures)`);
  }
  const baseline = fs.existsSync(baselinePath) ? JSON.parse(fs.readFileSync(baselinePath, "utf8")) : {};
  const judged = judge(list, baseline);
  const text = report(judged, results);
  fs.mkdirSync(path.dirname(reportPath), { recursive: true });
  fs.writeFileSync(reportPath, text);
  process.stdout.write(text);
  if (process.env.GITHUB_STEP_SUMMARY) fs.appendFileSync(process.env.GITHUB_STEP_SUMMARY, `## Performance\n\n${text}`);
  const failed = judged.filter((m) => !m.ok);
  if (results.quick) console.log("(a quick run: judged, but rounds are fewer)");
  if (failed.length) {
    console.error(`perf gate: ${failed.length} measure(s) failed: ${failed.map((m) => m.name).join("; ")}`);
    process.exit(1);
  }
  console.log("perf gate: every measure within its budget and baseline");
}
