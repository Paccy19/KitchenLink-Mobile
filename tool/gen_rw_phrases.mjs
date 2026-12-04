// Regenerates lib/i18n/rw_phrases.dart from the website's Kinyarwanda
// dictionary (../KitchenLink-frontend/src/i18n/rw.js and the files it merges).
//   node tool/gen_rw_phrases.mjs
import { writeFileSync } from 'node:fs';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { dirname, resolve } from 'node:path';

const here = dirname(fileURLToPath(import.meta.url));
const { phrases } = await import(pathToFileURL(resolve(here, '../../KitchenLink-frontend/src/i18n/rw.js')).href);
const dart = (s) => JSON.stringify(String(s)).replace(/\$/g, '\\$');
const lines = Object.entries(phrases)
  .sort(([a], [b]) => a.localeCompare(b))
  .map(([en, rw]) => `  ${dart(en)}: ${dart(rw)},`);
writeFileSync(
  resolve(here, '../lib/i18n/rw_phrases.dart'),
  `// GENERATED from the website's src/i18n/rw*.js by tool/gen_rw_phrases.mjs. Do not edit:\n// change the website's dictionary (or lib/i18n/rw_app.dart for app-only wording) and regenerate.\n\nconst Map<String, String> rwPhrases = {\n${lines.join('\n')}\n};\n`,
);
console.log(`${lines.length} phrases`);
