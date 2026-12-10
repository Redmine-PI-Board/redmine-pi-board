// Puts a Content-Security-Policy into every page of the built viewer, as the
// first element of <head>, so the browser refuses every connection to another
// origin. The LikeC4 bundle names a web font and scripts on a CDN; the viewer
// does not need them, and the published site must load nothing from third
// parties, like the user guide. Without a dependency, so CI needs nothing more.
//
//   node tools/csp.mjs [dir]          add the policy (npm run build does this)
//   node tools/csp.mjs --check [dir]  fail unless every page starts its <head> with it
//
// dir defaults to dist. Each source below was tested with headless Chrome on
// LikeC4 1.61.1 (README.md, "The published viewer"); after an upgrade of
// LikeC4, test again before you allow more.
import { readdir, readFile, writeFile } from 'node:fs/promises';
import path from 'node:path';

const POLICY = [
  "default-src 'none'", // everything not named below, connections and workers included
  "script-src 'self'", // the bundle's own modules; no eval (zod probes for it and does without)
  "style-src 'self' 'unsafe-inline'", // the stylesheets, and the style elements Mantine adds while it runs
  "img-src 'self' data:", // the favicon, the icons inlined in the stylesheet, the PNG export
  "font-src data:", // the IBM Plex Sans font, inlined in the stylesheet
  "base-uri 'none'",
  "form-action 'none'"
].join('; ');
const TAG = `<meta http-equiv="Content-Security-Policy" content="${POLICY}">`;

const args = process.argv.slice(2);
const check = args.includes('--check');
const dir = args.find((arg) => !arg.startsWith('--')) ?? 'dist';
const pages = (await readdir(dir)).filter((name) => name.endsWith('.html'));
const failures = pages.length ? [] : [`${dir}: no HTML pages, build the viewer first`];

for (const name of pages) {
  const file = path.join(dir, name);
  const html = await readFile(file, 'utf8');
  const head = html.match(/<head[^>]*>\s*/i);
  if (!head) {
    failures.push(`${file}: no <head>`);
    continue;
  }
  const start = head.index + head[0].length;
  if (html.startsWith(TAG, start)) continue;
  if (check) failures.push(`${file}: <head> does not start with ${TAG}`);
  else await writeFile(file, `${html.slice(0, start)}${TAG}\n    ${html.slice(start)}`);
}

if (failures.length) {
  console.error(failures.join('\n'));
  console.error('Build the viewer with "npm run build" in architecture/, which adds the policy.');
  process.exit(1);
}
console.log(`Content-Security-Policy ${check ? 'present in' : 'added to'} ${pages.length} pages of ${dir}: ${POLICY}`);
