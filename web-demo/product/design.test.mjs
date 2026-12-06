import test from 'node:test';
import assert from 'node:assert/strict';
import { featureSlugs, render, renderFeaturePage } from './render.mjs';
import { evidence } from './evidence.mjs';
import { detectPlatformKey } from './device.mjs';
import { readFile } from 'node:fs/promises';

const releases = {
  mac: { version: '2.5.4', url: 'https://example.test/mac.dmg', bytes: 26000000, notes: 'https://example.test/mac' },
  windows: { version: '2.5.3', url: 'https://example.test/windows.exe', bytes: 12000000, notes: 'https://example.test/windows' },
  android: { version: '2.5.4', url: 'https://example.test/android.apk', bytes: 62000000, notes: 'https://example.test/android' },
};

test('Apple-style overview homepage links cleanly to all 5 feature detail pages in zh and en', () => {
  for (const lang of ['zh', 'en']) {
    for (const assets of ['', '/planora/product']) {
      const prefix = assets + (lang === 'en' ? '/en' : '');
      const html = render(lang, releases, { site: 'https://example.test' + assets, assets, demo: '/planora/' });
      assert.ok(html.includes('src="' + assets + '/site.js?'));
      assert.ok(html.includes('href="' + assets + '/site.css?'));
      assert.ok(html.includes('src="' + assets + '/media/assistant-light.webp"'));
      for (const id of featureSlugs) {
        assert.ok(html.includes('data-topic="' + id + '"'));
        assert.ok(html.includes('href="' + prefix + '/features/' + id + '/"'));
      }
      assert.ok(html.includes('data-lang-switch="' + (lang === 'en' ? 'zh' : 'en') + '"'));
      // Overview keeps deep modal/detail walls off the landing page.
      assert.ok(!html.includes('id="topic-dialog"'));
      // Overview displays all 5 platforms, 2.5.7 What's New updates, and Rainy Fog Glass showcase.
      for (const platform of ['macOS', 'Windows', 'Android', 'iOS', 'iPadOS']) {
        assert.ok(html.includes(platform), `missing platform ${platform}`);
      }
      assert.ok(html.includes('id="whats-new"'));
      assert.ok(html.includes('whats-new-list'));
      assert.ok(html.includes('2.5.7'));
      assert.ok(html.includes('rainy-day.webp'));
    }
  }
});

test('Feature detail pages render rich sections, model evidence on ai, and clean mac-ee image on writing-process without repeated download grids or video', () => {
  for (const lang of ['zh', 'en']) {
    const assets = '/planora/product';
    for (const slug of featureSlugs) {
      const page = renderFeaturePage(lang, slug, releases, { site: 'https://example.test' + assets, assets, demo: '/planora/' });
      assert.ok(page.includes('href="' + assets + (lang === 'en' ? '/en/' : '/') + '#features"'));
      assert.ok(!page.includes('id="download"'), `feature page ${slug} should not repeat download section`);
      assert.ok(!page.includes('class="platforms"'), `feature page ${slug} should not repeat platform cards`);
      if (slug === 'ai') {
        for (const value of evidence.validation.values) assert.ok(page.includes(value.toFixed(4)));
        assert.ok(page.includes('4/12') && page.includes('12/12'));
        assert.ok(page.includes('0.33'));
      }
      if (slug === 'writing-process') {
        assert.ok(page.includes('mac-ee.webp'));
        assert.ok(!page.includes('mac-ee-setup.mp4'));
        assert.ok(!page.includes('<video'));
      }
    }
  }
});

test('Liquid glass CSS, Apple comparison bars, Glisse runtime hooks, top-only nav, and smooth refraction settings are preserved', async () => {
  const css = await readFile(new URL('./site.css', import.meta.url), 'utf8');
  const js = await readFile(new URL('./site.js', import.meta.url), 'utf8');
  const app = await readFile(new URL('./glisse-app.tsx', import.meta.url), 'utf8');
  const glisseCss = await readFile(new URL('./glisse-site.css', import.meta.url), 'utf8');
  const html = render('zh', releases, { site: 'https://example.test', assets: '', demo: '/planora/' });
  assert.ok(html.includes('id="planora-bootstrap"'));
  assert.ok(html.includes('/glisse-app.js?'));
  assert.ok(html.includes('/glisse-app.css?'));
  assert.ok(app.includes('from "glisse"'));
  assert.ok(app.includes('data-glisse-backdrop'));
  assert.ok(app.includes('data-glisse-refraction="off"'));
  assert.ok(app.includes('variant="clear"') && app.includes('variant="regular"'));
  assert.ok(app.includes('SegmentedControl') && app.includes('gl-nav'));
  assert.ok(!app.includes('gl-hero-pill') && !app.includes('Toolbar'));
  assert.ok(!app.includes('TabBar') && !app.includes('gl-mobile-tabbar') && !app.includes('gl-backdrop-canvas'));
  assert.ok(!app.includes('mac-ee-setup.mp4'));
  assert.ok(app.includes('detectPlatformKey'));
  assert.ok(app.includes('githubUrl') && app.includes('gl-alt-sources'));
  assert.ok(app.includes('gl-rec-kicker') && !app.includes('gl-rec-pill'));
  assert.ok(app.includes('gl-stage-win') && app.includes('gl-stage-mac'));
  assert.ok(glisseCss.includes('.gl-media-stage.gl-stage-win') && glisseCss.includes('.gl-media-stage.gl-stage-mac') && !glisseCss.includes('.gl-rec-pill'));
  assert.ok(glisseCss.includes('#f7f8f7') && glisseCss.includes('gl-header-dock') && !glisseCss.includes('gl-mobile-tabbar'));
  assert.match(css, /body\{margin:0;background:#fff/);
  assert.match(css, /backdrop-filter:saturate\(185%\) blur\(24px\)/);
  assert.match(css, /#model \.bar-comparison \.plot\{display:none\}/);
  assert.match(css, /#5997f9/);
  assert.match(css, /@keyframes compare-fill/);
  assert.match(css, /@media\(prefers-reduced-motion:reduce\)/);
  assert.match(css, /@keyframes draw\{from\{clip-path:inset\(0 100% 0 0\)\}to\{clip-path:inset\(0 0 0 0\)\}\}/);
  assert.ok(js.includes('bar-comparison'));
  assert.ok(js.includes('--extent'));
});

test('Device detection identifies macOS, Windows, Android, iOS, iPadOS, and falls back to null on unknown OS', () => {
  assert.equal(detectPlatformKey({ userAgent: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)', platform: 'MacIntel', maxTouchPoints: 0 }), 'mac');
  assert.equal(detectPlatformKey({ userAgent: 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)', platform: 'Win32' }), 'windows');
  assert.equal(detectPlatformKey({ userAgent: 'Mozilla/5.0 (Linux; Android 15; Pixel 9)', platform: 'Linux armv8l' }), 'android');
  assert.equal(detectPlatformKey({ userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 19_0 like Mac OS X)', platform: 'iPhone', maxTouchPoints: 5 }), 'ios');
  assert.equal(detectPlatformKey({ userAgent: 'Mozilla/5.0 (iPad; CPU OS 19_0 like Mac OS X)', platform: 'iPad', maxTouchPoints: 5 }), 'ipados');
  assert.equal(detectPlatformKey({ userAgent: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)', platform: 'MacIntel', maxTouchPoints: 5 }), 'ipados');
  assert.equal(detectPlatformKey({ userAgent: 'Mozilla/5.0 (X11; Linux x86_64)', platform: 'Linux x86_64' }), null);
});
