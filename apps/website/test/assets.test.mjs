import { test } from 'node:test';
import assert from 'node:assert/strict';
import { statSync, existsSync } from 'node:fs';
import sharp from 'sharp';

import { fileURLToPath } from 'node:url';
const root = fileURLToPath(new URL('..', import.meta.url));
const p = (f) => root + f;
const size = async (f) => {
  const m = await sharp(p(f)).metadata();
  return [m.width, m.height];
};

test('site icons exist at exact sizes', async () => {
  assert.deepEqual(await size('favicon-32.png'), [32, 32]);
  assert.deepEqual(await size('apple-touch-icon.png'), [180, 180]);
  assert.deepEqual(await size('img/og.png'), [1200, 630]);
});

test('app icon sources exist at 1024px', async () => {
  assert.deepEqual(await size('../mobile/assets/branding/icon-1024.png'), [1024, 1024]);
  assert.deepEqual(await size('../mobile/assets/branding/icon-foreground-1024.png'), [1024, 1024]);
  assert.ok(existsSync(p('../mobile/assets/branding/splash-logo.png')));
});

test('seven screenshots as 720px webp under 90 KB each', async () => {
  for (const n of ['home', 'meal', 'bazar', 'summary', 'chat', 'duty', 'poll']) {
    const f = `img/shot-${n}.webp`;
    const m = await sharp(p(f)).metadata();
    assert.equal(m.format, 'webp', f);
    assert.equal(m.width, 720, f);
    assert.ok(statSync(p(f)).size < 90 * 1024, `${f} is ${statSync(p(f)).size} bytes`);
  }
});

test('three woff2 fonts present', () => {
  for (const f of ['anek-bangla-bengali', 'anek-bangla-latin', 'plus-jakarta-sans-latin']) {
    assert.ok(existsSync(p(`fonts/${f}.woff2`)), f);
  }
});
