// The offlane-core package the Electron launcher's files import
// (`offlane-core/...`), as scripts/update-reference.sh copies it into
// reference/offlane-app/offlane-core. Every esbuild build of the reference
// takes this plugin so those imports find it.
import { existsSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

export const appCore = join(dirname(fileURLToPath(import.meta.url)), '../reference/offlane-app/offlane-core');

export const appCorePlugin = {
  name: 'offlane-core',
  setup(build) {
    build.onResolve({ filter: /^offlane-core(\/|$)/ }, (args) => {
      const rest = args.path.slice('offlane-core'.length).replace(/^\//, '');
      return build.resolve(`./${rest || 'shared'}`, { kind: args.kind, resolveDir: appCore });
    });
  },
};

/** A launcher module by its path under src/ (`shared/launcher/escape`): from
 *  offlane-app's src/ where it still is, else from the core package, where
 *  offlane-app moved much of shared/launcher. */
export function appModule(path) {
  const ref = join(appCore, '..');
  for (const base of [join(ref, 'src'), appCore]) {
    for (const ext of ['.ts', '.tsx', '/index.ts']) {
      if (existsSync(join(base, path + ext))) return join(base, path + ext);
    }
  }
  throw new Error(`${path}: in neither reference/offlane-app/src nor its offlane-core`);
}
