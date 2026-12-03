import test from 'node:test';
import assert from 'node:assert/strict';
import {render} from './render.mjs';
import {evidence} from './evidence.mjs';
import {readFile} from 'node:fs/promises';

const releases={
  mac:{version:'2.5.1',url:'https://example.test/mac.dmg',bytes:26000000,notes:'https://example.test/mac'},
  windows:{version:'2.5.1',url:'https://example.test/windows.exe',bytes:12000000,notes:'https://example.test/windows'}
};
test('featured topics, observed model data and external assets in both languages', () => {
  for(const lang of ['zh','en']) {
    for(const assets of ['', '/planora/product']) {
      const html=render(lang,releases,{site:'https://example.test'+assets,assets,demo:'/planora/'});
      assert.ok(html.includes('src="'+assets+'/site.js?'));
      assert.ok(html.includes('href="'+assets+'/site.css?'));
      assert.ok(html.includes('src="'+assets+'/media/assistant-light.webp"'));
      for(const id of ['planning','sync','ee','assistant','research']) {
        assert.ok(html.includes('data-topic="'+id+'"'));
        assert.ok(html.includes('id="topic-'+id+'"'));
      }
      for(const value of evidence.validation.values) assert.ok(html.includes(value.toFixed(4)));
      assert.ok(html.includes('4/12') && html.includes('12/12'));
      assert.ok(html.includes('0.33'));
      assert.ok(html.includes('id="topic-dialog"'));
    }
  }
});
test('content can be seen without animation and respects reduce motion', async () => {
  const css=await readFile(new URL('./site.css',import.meta.url),'utf8');
  assert.match(css,/body\{margin:0;background:#fff\}/);
  assert.match(css,/@media\(prefers-reduced-motion:reduce\)/);
  assert.match(css,/@keyframes draw\{from\{clip-path:inset\(0 100% 0 0\)\}to\{clip-path:inset\(0 0 0 0\)\}\}/);
});
