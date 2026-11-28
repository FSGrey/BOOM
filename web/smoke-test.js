// Headless smoke test: serve web/dist, load an IWAD through the page, take screenshots.
//   node web/smoke-test.js path/to/freedoom2.wad [outdir] [extra args...]
const { chromium } = require('playwright');
const { spawn } = require('child_process');
const path = require('path');

const iwad = process.argv[2];
const outdir = process.argv[3] || '.';
const extra = process.argv.slice(4).join(' ');
if (!iwad) { console.error('usage: node smoke-test.js IWAD [outdir] [args]'); process.exit(2); }

(async () => {
  const server = spawn('python3', [path.join(__dirname, 'serve.py'), '8099'], { stdio: 'ignore' });
  await new Promise((r) => setTimeout(r, 1000));
  const browser = await chromium.launch({ args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'] });
  const page = await browser.newPage({ viewport: { width: 960, height: 600 } });
  const lines = [];
  page.on('console', (m) => lines.push(`[${m.type()}] ${m.text()}`));
  page.on('pageerror', (e) => lines.push(`[pageerror] ${e.message}`));
  try {
    await page.goto('http://localhost:8099/', { waitUntil: 'load' });
    console.log('crossOriginIsolated:', await page.evaluate(() => crossOriginIsolated));
    await page.waitForFunction(() => !document.getElementById('play').textContent.includes('Loading'), null, { timeout: 120000 });
    await page.setInputFiles('#iwad', iwad);
    if (extra) await page.fill('#args', extra);
    await page.click('#play');
    for (const t of [15, 30, 60]) {
      await page.waitForTimeout(t === 15 ? 15000 : 15000 * (t === 30 ? 1 : 2));
      await page.screenshot({ path: path.join(outdir, `smoke-${t}s.png`) });
      console.log('screenshot at', t, 's');
    }
  } catch (e) {
    console.log('ERROR', e.message);
  } finally {
    console.log(lines.slice(-200).join('\n'));
    await browser.close();
    server.kill();
  }
})();
