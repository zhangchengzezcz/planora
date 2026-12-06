import { cp, mkdir, readFile, writeFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import esbuild from 'esbuild';
import { featureSlugs, render, renderFeaturePage } from './render.mjs';
import { selectReleases } from './releases.mjs';

const destination = resolve(process.argv[2] || 'out/product');
const site = (process.env.PLANORA_PRODUCT_ORIGIN || 'https://zhangchengzezcz.github.io/planora/product').replace(/\/$/, '');
const assets = new URL(site).pathname.replace(/\/$/, '');
const demo = process.env.PLANORA_DEMO_PATH || '/planora/';
const source = new URL('.', import.meta.url);
const fixture = process.env.PLANORA_RELEASE_FIXTURE;
const headers = { Accept: 'application/vnd.github+json', 'User-Agent': 'Planora-web-build' };
if (process.env.GITHUB_TOKEN) headers.Authorization = 'Bearer ' + process.env.GITHUB_TOKEN;
let data;
if (fixture) data = JSON.parse(await readFile(fixture, 'utf8'));
else {
  const res = await fetch('https://api.github.com/repos/zhangchengzezcz/planora/releases?per_page=100', { headers, signal: AbortSignal.timeout(20000) });
  if (!res.ok) throw Error('GitHub Releases: ' + res.status);
  data = await res.json();
}
const releases = selectReleases(data);
await mkdir(destination + '/en', { recursive: true });
await cp(new URL('media', source), destination + '/media', { recursive: true });
await cp(new URL('site.css', source), destination + '/site.css');
await cp(new URL('site.js', source), destination + '/site.js');
await esbuild.build({
  entryPoints: [fileURLToPath(new URL('glisse-app.tsx', source))],
  bundle: true,
  minify: true,
  format: 'esm',
  jsx: 'automatic',
  outfile: destination + '/glisse-app.js',
  define: { 'process.env.NODE_ENV': '"production"' },
});
for (const [lang, file] of [['zh', 'index.html'], ['en', 'en/index.html']]) {
  await writeFile(destination + '/' + file, render(lang, releases, { site, assets, demo }));
  for (const slug of featureSlugs) {
    const dir = destination + (lang === 'en' ? '/en' : '') + '/features/' + slug;
    await mkdir(dir, { recursive: true });
    await writeFile(dir + '/index.html', renderFeaturePage(lang, slug, releases, { site, assets, demo }));
  }
}
await writeFile(destination + '/releases.json', JSON.stringify(releases, null, 2) + '\n');
console.log('Planora official downloads:', releases.mac.version, releases.windows.version, releases.android?.version || 'none');
