// Saves pictures of views of the built viewer (dist/) the way LikeC4's own
// "likec4 export png" does, through the viewer's export page, but with the
// Chrome that is installed instead of a browser Playwright would download. The
// images of the developer guide come from here (README.md, "Images in the guide").
//
//   node tools/screenshots.mjs OUT_DIR view-id[:sequence] ...
//
// Writes OUT_DIR/architecture-<view-id>.png. ":sequence" draws a dynamic view
// as a sequence diagram. Needs a built viewer (npm run build), Google Chrome or
// Chromium (CHROME, default /usr/bin/google-chrome) and Playwright, which npm ci
// installs together with LikeC4. The viewer is served by a throw-away server on
// 127.0.0.1 below a sub-path, as GitLab Pages serves it; the script fails if a
// page asks for anything from another origin.
import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { chromium } from 'playwright';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const dist = path.join(root, 'dist');
const [outDir, ...views] = process.argv.slice(2);
if (!outDir || !views.length) {
  console.error('Usage: node tools/screenshots.mjs OUT_DIR view-id[:sequence] ...');
  process.exit(1);
}
const prefix = '/architecture/';
const types = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.svg': 'image/svg+xml', '.ico': 'image/x-icon' };

const server = createServer(async (req, res) => {
  const name = decodeURIComponent(new URL(req.url, 'http://x').pathname);
  const file = path.join(dist, name.startsWith(prefix) ? name.slice(prefix.length) : '\0');
  if (!file.startsWith(dist)) {
    res.writeHead(404).end();
    return;
  }
  try {
    res.writeHead(200, { 'Content-Type': types[path.extname(file)] || 'application/octet-stream' }).end(await readFile(file));
  } catch {
    res.writeHead(404).end();
  }
});
await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
const origin = `http://127.0.0.1:${server.address().port}`;

const browser = await chromium.launch({ executablePath: process.env.CHROME || '/usr/bin/google-chrome', args: ['--headless=new'] });
const external = [];
try {
  for (const arg of views) {
    const [id, variant] = arg.split(':');
    const page = await browser.newPage({ viewport: { width: 4000, height: 4000 }, colorScheme: 'light' });
    page.on('request', (request) => {
      if (!request.url().startsWith(origin) && !request.url().startsWith('data:')) external.push(request.url());
    });
    const query = `padding=20&theme=light&dynamic=${variant === 'sequence' ? 'sequence' : 'diagram'}`;
    await page.goto(`${origin}${prefix}index.html#/export/${encodeURIComponent(id)}/?${query}`);
    await page.waitForSelector('.react-flow.initialized', { timeout: 30000 });
    const file = path.join(outDir, `architecture-${id.replaceAll('_', '-')}.png`);
    await page.getByTestId('export-page').screenshot({ path: file, animations: 'disabled' });
    console.log(file);
    await page.close();
  }
} finally {
  await browser.close();
  server.close();
}
if (external.length) {
  console.error(`Requests to other origins:\n${external.join('\n')}`);
  process.exit(1);
}
