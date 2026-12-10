#!/usr/bin/env node
// The job cards' buttons and words, as the Electron launcher reads them
// from the core's quickJobs.ts (reference/offlane-app at APP_PIN), for the
// native launcher's JobCards tests:
//   Tests/LauncherKitTests/Fixtures/golden/jobs.json
// Every state a run can be in (running, done, failed; made 0, 1 or more;
// retry, copies) with its buttons and their titles; the bar's words for
// runs under way; what VoiceOver is told as a list of runs changes.
// Run: npm run gen:jobs (part of npm run gen).
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

import * as esbuild from 'esbuild';

import { appCorePlugin, appModule } from './appCore.mjs';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const out = join(root, 'Tests/LauncherKitTests/Fixtures/golden/jobs.json');

const built = await esbuild.build({
  stdin: {
    contents: `export * from ${JSON.stringify(appModule('shared/launcher/quickJobs'))};`,
    resolveDir: root,
    loader: 'js',
  },
  bundle: true,
  format: 'esm',
  platform: 'node',
  write: false,
  plugins: [appCorePlugin],
  logLevel: 'error',
});
const tmp = join(root, 'node_modules/.cache/gen-golden-jobs-bundle.mjs');
mkdirSync(dirname(tmp), { recursive: true });
writeFileSync(tmp, built.outputFiles[0].text);
const mod = await import(pathToFileURL(tmp).href + `?${Date.now()}`);
const { quickJobActions, quickJobTitles, runningSummary, jobAnnouncement } = mod;
if (!quickJobActions || !quickJobTitles || !runningSummary || !jobAnnouncement) {
  console.error('gen-golden-jobs: quickJobs.ts lacks what the cards read');
  process.exit(1);
}

let n = 0;
const job = (over) => ({
  id: `j${++n}`, toolId: 'convert-audio', label: 'job5.wav', title: 'Converting job5.wav',
  detail: '', state: 'running', progress: null, made: 0, ...over,
});
const cases = [];
for (const state of ['running', 'done', 'failed']) {
  for (const made of [0, 1, 3]) {
    for (const retry of [false, true]) {
      for (const copies of [false, true]) {
        const one = job({ state, made, ...(retry ? { retry: true } : {}), ...(copies ? { copies: true } : {}) });
        cases.push({ job: one, actions: quickJobActions(one) });
      }
    }
  }
}
const summaries = [
  [],
  [job({ state: 'done', made: 1 })],
  [job({ progress: 40 })],
  [job({ progress: 40 }), job({ progress: 51 })],
  [job({ progress: 40 }), job({ progress: null })],
  [job({ progress: 12.5 }), job({ state: 'failed' })],
].map((jobs) => ({ jobs, said: runningSummary(jobs) }));
// One list of runs after another, as the topic brings them.
const a = job({ title: 'Converting job5.wav', progress: 10 });
const b = job({ title: 'Muting clip.mov', progress: null });
const steps = [
  [a],
  [{ ...a, progress: 60 }],
  [b, { ...a, progress: 90 }],
  [b, { ...a, state: 'done', made: 1, title: 'Converted job5.mp3', detail: 'Saved as job5.m4a (124 KB).' }],
  [{ ...b, state: 'failed', title: 'Couldn’t mute clip.mov' }],
  [],
  [b],
];
const told = new Map();
const announced = steps.map((jobs) => ({ jobs, said: jobAnnouncement(told, jobs) }));

const appPin = readFileSync(join(root, 'APP_PIN'), 'utf8').trim();
writeFileSync(
  out,
  JSON.stringify(
    { generatedBy: 'scripts/gen-golden-jobs.mjs', appPin, titles: quickJobTitles, cases, summaries, announced },
    null,
    2,
  ) + '\n',
);
console.log(`jobs: ${cases.length} cards, ${summaries.length} summaries, ${announced.length} announcements -> ${out}`);
