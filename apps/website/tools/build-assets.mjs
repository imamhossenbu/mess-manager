// Builds every generated asset from source: logo PNGs (site + app),
// the link-preview image, WebP screenshots and the self-hosted fonts.
// Run: npm run assets
import sharp from 'sharp';
import { execFileSync } from 'node:child_process';
import { copyFileSync, mkdirSync, readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('..', import.meta.url));
const repo = fileURLToPath(new URL('../../..', import.meta.url));
const branding = repo + 'apps/mobile/assets/branding/';
mkdirSync(branding, { recursive: true });
mkdirSync(root + 'fonts', { recursive: true });

const logo = readFileSync(root + 'img/logo.svg');
const square = readFileSync(root + 'img/logo.svg', 'utf8').replace(' rx="22"', '');
const foreground = readFileSync(root + 'tools/icon-foreground.svg');

const png = (svg, size, out) =>
  sharp(Buffer.from(svg), { density: Math.ceil((size / 100) * 72) }).resize(size, size).png().toFile(out);

// Site icons
await png(logo, 32, root + 'favicon-32.png');
await png(square, 180, root + 'apple-touch-icon.png'); // iOS rounds it itself

// App icons: full square (the launcher masks it), adaptive foreground, splash logo
await png(square, 1024, branding + 'icon-1024.png');
await png(foreground, 1024, branding + 'icon-foreground-1024.png');
await png(logo, 288, branding + 'splash-logo.png');

// Fonts
const fs = root + 'node_modules/@fontsource-variable/';
copyFileSync(fs + 'anek-bangla/files/anek-bangla-bengali-wght-normal.woff2', root + 'fonts/anek-bangla-bengali.woff2');
copyFileSync(fs + 'anek-bangla/files/anek-bangla-latin-wght-normal.woff2', root + 'fonts/anek-bangla-latin.woff2');
copyFileSync(fs + 'plus-jakarta-sans/files/plus-jakarta-sans-latin-wght-normal.woff2', root + 'fonts/plus-jakarta-sans-latin.woff2');

// Link-preview image, 1200x630. The Bangla text is drawn with the copied font.
const anek = readFileSync(root + 'fonts/anek-bangla-bengali.woff2').toString('base64');
const og = `<svg xmlns="http://www.w3.org/2000/svg" width="1200" height="630" viewBox="0 0 1200 630">
<defs><style>@font-face{font-family:A;src:url(data:font/woff2;base64,${anek}) format('woff2');font-weight:100 900}</style></defs>
<rect width="1200" height="630" fill="#F4F6F3"/>
<circle cx="1040" cy="640" r="330" fill="#0F5E4A"/>
<g transform="translate(96 150) scale(2.2)">${readFileSync(root + 'img/logo.svg', 'utf8').replace(/^<svg[^>]*>|<\/svg>\s*$/g, '')}</g>
<text x="96" y="460" font-family="A" font-weight="800" font-size="88" fill="#16211C">মেস ম্যানেজার</text>
<text x="96" y="530" font-family="A" font-weight="600" font-size="40" fill="#3D4A43">খাতা নয়, phone-এ মেসের হিসাব</text>
</svg>`;
await sharp(Buffer.from(og)).png().toFile(root + 'img/og.png');

// Screenshots → 720px WebP
const shots = {
  home: '11-manager-home', meal: '17-meal-calendar', bazar: '19-bazar-list',
  summary: '48-month-summary-meal', chat: '86-chat-reply-reaction', duty: '67-duty-week', poll: '77-poll-voted',
};
for (const [name, src] of Object.entries(shots)) {
  execFileSync('cwebp', ['-quiet', '-q', '78', '-resize', '720', '0',
    repo + `docs/screenshots/android/${src}.png`, '-o', root + `img/shot-${name}.webp`]);
}
console.log('assets built');
