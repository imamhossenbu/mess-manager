// Static checks on the website. `npm run check` prints problems and exits 1 if any.
// The same checks run as tests in test/check.test.mjs.
import { readFileSync, existsSync, statSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

export const ROOT = fileURLToPath(new URL('..', import.meta.url));
export const DOWNLOAD_URL = 'https://github.com/imamhossenbu/mess-manager/releases/latest/download/mess-manager.apk';
const read = (f) => readFileSync(ROOT + f, 'utf8');
const attr = (tag, name) => (tag.match(new RegExp(`\\s${name}="([^"]*)"`)) || [])[1];

export function checks() {
  const html = read('index.html');
  const css = read('css/site.css');
  const tags = (name) => html.match(new RegExp(`<${name}\\b[^>]*>`, 'g')) || [];
  const list = [];
  const add = (name, fn) => list.push({ name, fn });

  add('html lang is bn and title is exact', () => {
    const p = [];
    if (!/<html lang="bn"/.test(html)) p.push('<html lang="bn"> missing');
    if (!html.includes('<title>মেস ম্যানেজার — মেসের হিসাব, এক app-এ</title>')) p.push('title wrong');
    return p;
  });

  add('download links all use the release URL, at least 3', () => {
    const hrefs = tags('a').map((t) => attr(t, 'href'));
    const apk = hrefs.filter((h) => h && h.includes('.apk'));
    const p = apk.filter((h) => h !== DOWNLOAD_URL).map((h) => `bad apk link ${h}`);
    if (apk.length < 3) p.push(`only ${apk.length} download links`);
    return p;
  });

  add('every #anchor has a target id', () => {
    const ids = new Set([...html.matchAll(/\sid="([^"]+)"/g)].map((m) => m[1]));
    return [...html.matchAll(/href="#([^"]*)"/g)].map((m) => m[1]).filter((id) => id && !ids.has(id)).map((id) => `#${id} has no target`);
  });

  add('images have alt, width, height; only hero centre is eager', () => {
    const p = [];
    let eager = 0;
    for (const t of tags('img')) {
      if (attr(t, 'alt') === undefined) p.push(`img without alt: ${t.slice(0, 80)}`);
      for (const a of ['width', 'height']) if (!attr(t, a)) p.push(`img without ${a}: ${t.slice(0, 80)}`);
      if (attr(t, 'loading') !== 'lazy') eager++;
    }
    if (eager > 3) p.push(`${eager} eager images (logo + hero only)`);
    return p;
  });

  add('every local file referenced exists', () => {
    const refs = [...html.matchAll(/\s(?:src|href)="([^"#][^"]*)"/g)].map((m) => m[1].split('?')[0]).filter((f) => !f.includes(':'));
    const cssRefs = [...css.matchAll(/url\(["']?(?!data:)([^)"']+)["']?\)/g)].map((m) => 'css/' + m[1]);
    return [...refs, ...cssRefs].filter((f) => !existsSync(ROOT + f.replace(/^\//, ''))).map((f) => `missing file ${f}`);
  });

  add('no JS-only hidden state in the HTML', () =>
    /class="[^"]*\b(reveal|is-hidden)\b/.test(html) ? ['reveal / is-hidden class in HTML'] : []);

  add('placeholders are marked data-todo', () => {
    const p = [];
    for (const m of html.matchAll(/<([a-z0-9]+)\b([^>]*)>([^<]*\[[^\]<]+\][^<]*)</g)) {
      if (!/data-todo/.test(m[2])) p.push(`unmarked placeholder: ${m[3].trim().slice(0, 60)}`);
    }
    return p;
  });

  add('head has viewport, description, og, theme-color, icons', () => {
    const need = ['name="viewport"', 'name="description"', 'property="og:title"', 'property="og:image"',
      'name="theme-color" content="#0F5E4A"', 'href="favicon.svg"', 'href="apple-touch-icon.png"', 'href="site.webmanifest"'];
    return need.filter((n) => !html.includes(n)).map((n) => `head missing ${n}`);
  });

  add('first load stays under 600 KB', () => {
    const size = (f) => statSync(ROOT + f).size;
    let total = size('index.html') + size('css/site.css');
    for (const t of tags('link')) if (attr(t, 'rel') === 'preload') total += size(attr(t, 'href'));
    for (const t of tags('img')) if (attr(t, 'loading') !== 'lazy') total += size(attr(t, 'src'));
    for (const t of tags('script')) { const s = attr(t, 'src'); if (s) total += size(s); }
    return total > 600 * 1024 ? [`first load ${Math.round(total / 1024)} KB`] : [];
  });

  add('css: reduced motion, no sideways scroll', () => {
    const p = [];
    if (!css.includes('@media (prefers-reduced-motion: reduce)')) p.push('no reduced-motion block');
    if (!/body\s*\{[^}]*overflow-x:\s*clip/.test(css)) p.push('body lacks overflow-x: clip');
    if (/width:\s*1[0-9]{2,}vw/.test(css)) p.push('width wider than the viewport');
    return p;
  });

  return list;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const problems = checks().flatMap((c) => c.fn().map((p) => `${c.name}: ${p}`));
  console.log(problems.length ? problems.join('\n') : 'check: all good');
  process.exit(problems.length ? 1 : 0);
}
