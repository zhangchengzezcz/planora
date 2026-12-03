import { test } from 'node:test';
import assert from 'node:assert/strict';
import { selectReleases } from './releases.mjs';
import { render } from './render.mjs';

function release(version, windows=false, extras={}) {
  const tag = (windows ? 'windows-v' : '') + version;
  const name = 'Planora-' + version + (windows ? '-Windows-x64-Setup.exe' : '-macOS.zip');
  return {tag_name:tag,assets:[{name,state:'uploaded',digest:'sha256:'+'0'.repeat(64),size:25000000,
    browser_download_url:'https://github.com/zhangchengzezcz/planora/releases/download/'+tag+'/'+name}],...extras};
}
test('selects the highest stable validated version independently on each platform', () => {
  const data = selectReleases([
    release('2.5.9'),release('2.5.10'),release('8.0.0',false,{prerelease:true}),
    release('2.3.9',true),release('2.5.1',true),release('8.0.0',true,{draft:true}),
    release('9.0.0',true,{assets:[]}),
  ]);
  assert.equal(data.mac.version,'2.5.10');
  assert.equal(data.windows.version,'2.5.1');
});
test('does not publish if an asset is missing its verified metadata', () => {
  const unverified=release('2.5.1',true);
  unverified.assets[0].digest=null;
  assert.throws(() => selectReleases([release('2.5.1'),unverified]),/verified stable/);
});
test('renders working platform URLs, and correct locale links on both hosts', () => {
  const releases=selectReleases([release('2.5.1'),release('2.5.1',true)]);
  for (const assets of ['', '/planora/product']) {
    const opts={site:'https://planora.example'+assets,assets,demo:'/planora/'};
    for (const lang of ['zh','en']) {
      const html=render(lang,releases,opts);
      assert.ok(html.includes(releases.mac.url));
      assert.ok(html.includes(releases.windows.url));
      assert.ok(html.includes('href="'+assets+(lang === 'zh' ? '/en/' : '/')+'"'));
      assert.ok(html.includes('src="'+assets+'/media/home-light.webp"'));
    }
  }
});
