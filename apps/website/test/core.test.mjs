import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { pickLang, pickTheme, t, toDigits, wrapIndex, shotStyle } from '../js/core.mjs';
import { en } from '../js/strings.mjs';

const ROOT = fileURLToPath(new URL('..', import.meta.url));

test('pickLang: Bangla by default, stored value wins when valid', () => {
  assert.equal(pickLang(null, ['en-US']), 'bn');
  assert.equal(pickLang('en', []), 'en');
  assert.equal(pickLang('xx', []), 'bn');
});

test('pickTheme: stored wins, else system preference', () => {
  assert.equal(pickTheme(null, true), 'dark');
  assert.equal(pickTheme(null, false), 'light');
  assert.equal(pickTheme('light', true), 'light');
});

test('t: English with missing key falls back to the Bangla text', () => {
  assert.equal(t('missing.key', 'en', {}, 'বাংলা'), 'বাংলা');
  assert.equal(t('a', 'en', { a: 'A' }, 'ক'), 'A');
  assert.equal(t('a', 'bn', { a: 'A' }, 'ক'), 'ক');
});

test('toDigits swaps digits both ways', () => {
  assert.equal(toDigits('৳৭০.৫৯', 'en'), '৳70.59');
  assert.equal(toDigits('12', 'bn'), '১২');
});

test('wrapIndex handles negatives and overflow', () => {
  assert.equal(wrapIndex(-1, 7), 6);
  assert.equal(wrapIndex(7, 7), 0);
  assert.equal(wrapIndex(3, 7), 3);
});

test('shotStyle matches the canvas values', () => {
  assert.deepEqual(shotStyle(0), { x: 0, z: 0, rotateY: 0, scale: 1, opacity: 1, zIndex: 20 });
  assert.equal(shotStyle(-2).rotateY, 28);
  assert.equal(shotStyle(2).rotateY, -28);
  assert.equal(shotStyle(1).x, 200);
  assert.equal(shotStyle(-1).z, -120);
  assert.equal(shotStyle(4).opacity, 0);
  assert.ok(Math.abs(shotStyle(2).opacity - 0.68) < 1e-9);
});

const keysIn = (file) => {
  const html = readFileSync(ROOT + file, 'utf8');
  return [...html.matchAll(/data-i18n(?:-aria)?="([^"]+)"/g)].map((m) => m[1]);
};

test('every data-i18n key has English copy, and no extras', () => {
  const htmlKeys = new Set([...keysIn('index.html'), ...keysIn('privacy.html')]);
  for (const k of htmlKeys) assert.ok(k in en, `missing en["${k}"]`);
  for (const k of Object.keys(en)) assert.ok(htmlKeys.has(k), `en has extra key "${k}"`);
});

test('t works on browsers without Object.hasOwn (Chrome < 93)', () => {
  const saved = Object.hasOwn;
  delete Object.hasOwn;
  try {
    assert.equal(t('a', 'en', { a: 'A' }, 'ক'), 'A');
  } finally {
    Object.hasOwn = saved;
  }
});

test('coverflow can be swiped: no native image drag, browser leaves horizontal gestures to us', () => {
  const html = readFileSync(ROOT + 'index.html', 'utf8');
  const css = readFileSync(ROOT + 'css/site.css', 'utf8');
  const shots = [...html.matchAll(/<figure class="phone flow-shot[^>]*><img [^>]*>/g)].map((m) => m[0]);
  assert.equal(shots.length, 7);
  for (const s of shots) assert.match(s, /draggable="false"/);
  assert.match(css, /\.flow\s*\{[^}]*touch-action:\s*pan-y/);
});
