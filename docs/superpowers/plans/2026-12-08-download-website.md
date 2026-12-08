# Download Website, Logo and App Icon Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship a fast, animated, bilingual one-page download site for Mess Manager on Vercel, give the app logo ক as its launcher icon and splash, point the app's update prompts at the download link, and sign release APKs with a real key.

**Architecture:** `apps/website/` is a static site (HTML + CSS + vanilla ES modules, no build step) served by Vercel. Pure logic lives in `js/core.mjs` and is tested with `node --test`; DOM wiring lives in `js/site.js`. A Node asset script renders the logo SVG to every PNG size (site + app) and converts the real screenshots to WebP. The APK is hosted on GitHub Releases under a fixed asset name so the site's button never changes.

**Tech Stack:** HTML/CSS/JS (ES2022 modules), Node 24 (`node --test`, `sharp`, `@fontsource-variable/*`), `cwebp`, Flutter (`flutter_launcher_icons`, `flutter_native_splash`), Gradle Kotlin DSL, `keytool`.

**Spec:** `docs/superpowers/specs/2026-12-08-download-website-design.md` (approved). Visual reference: canvas https://claude.ai/artifact/S6tjLdisxwc16wWFPZzfTh — artboards `Main.dc.html` (page), `HeroB.dc.html` (hero), `ShotsFlow.dc.html` (screens section), `Mark.dc.html` kind `a` (logo). Readable copies: `/private/tmp/claude-501/s/791061085436/scratchpad/site-design/project/*.dc.html`. Copy all Bangla text from those files verbatim unless this plan says otherwise.

## Global Constraints

- Colors: green `#0F5E4A`, green-dark `#0A4537`, mint `#7EE2B8`, ground `#F4F6F3`, surface `#FFFFFF`, ink `#16211C`, body `#3D4A43`, muted `#5B6660`, line `#E3E8E4`, primary-soft `#E3F1EB`. Dark theme: ground `#0B1411`, surface `#121E19`, line `#1F2E28`, ink `#EAF2EE`, muted `#9FB0A8`, accent stays mint.
- Fonts: headings `"Anek Bangla"` variable 600–800; body/UI stack `"Plus Jakarta Sans", "Anek Bangla", system-ui, sans-serif`. Self-hosted `woff2` only, `font-display: swap`, the two files used above the fold preloaded. No request to fonts.googleapis.com.
- Download URL (exact, used everywhere): `https://github.com/imamhossenbu/mess-manager/releases/latest/download/mess-manager.apk`. Release asset name is exactly `mess-manager.apk`.
- Releases page (for "all versions" and SHA-256): `https://github.com/imamhossenbu/mess-manager/releases`.
- Motion uses only `transform` and `opacity`; every animation is disabled under `prefers-reduced-motion: reduce`. Content is visible with JavaScript off (reveal classes are added by JS, never present in the HTML).
- Page weight before the APK: ≤ 600 KB total on first load at 390 px width, fonts included.
- Bangla is the default (`<html lang="bn">`); English is a toggle stored in `localStorage` key `mm-lang` (`"bn"|"en"`). Theme stored in `localStorage` key `mm-theme` (`"light"|"dark"`), default follows `prefers-color-scheme`.
- Open placeholders, kept until the user answers, each marked `data-todo` in the HTML: support email, the FAQ answer to "টাকা লাগবে?", the site's own URL in `og:url`/`og:image`. Version and size come from the release (Task 8) and are shown as `data-todo` until then.
- Never run `dart format` on the app. Never commit `key.properties` or any `.jks`. Never push or create a GitHub release without the user's OK.
- Commit trailer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. A 360 px wide phone (cheap Android): no horizontal scroll anywhere; hero headline wraps cleanly; hero phones and coverflow never push the page wider. Pinned by `check.mjs` CSS rules test + Task 8 screenshot at 360×780.
2. JavaScript blocked or `site.js` throws: every section's text and the download button still show and work. Pinned by `check.mjs` (no `reveal`/`is-hidden` classes in the HTML) and `core.test.mjs` init guards.
3. English mode: every visible string switches, numbers switch to Latin digits, `<html lang>` becomes `en`, and a missing key falls back to the Bangla text instead of showing a key. Pinned by the i18n parity test in Task 6.
4. The button downloads the newest APK: the link equals the constant above everywhere, and the release script uploads exactly `mess-manager.apk`. Pinned by `check.mjs` and Task 8 script check.
5. Updating an existing install: the new release-signed APK cannot install over an old debug-signed one. Pinned by Task 4 cert check and a release-notes line telling existing testers to uninstall once.

---

## File Structure

```
apps/website/
  index.html            page markup, Bangla copy, data-i18n keys
  privacy.html          short privacy page
  css/site.css          tokens, layout, components, dark theme, motion
  js/core.mjs           pure logic (no DOM): i18n lookup, theme/lang pick, coverflow math, digits
  js/strings.mjs        English strings keyed like data-i18n
  js/site.js            DOM wiring (imports core + strings)
  fonts/                woff2 files copied from fontsource
  img/                  logo.svg, screenshots *.webp, og.png
  favicon.svg favicon-32.png apple-touch-icon.png site.webmanifest
  vercel.json           headers/caching
  package.json          devDeps: sharp, fontsource; scripts: assets, test, check
  tools/build-assets.mjs  logo → PNGs (site + app), screenshots → WebP, fonts copy
  tools/check.mjs       static checks on index.html/css
  test/core.test.mjs    node --test for core.mjs + strings parity
apps/mobile/
  assets/branding/icon-1024.png, icon-foreground-1024.png, splash-logo.png
  pubspec.yaml          flutter_launcher_icons + flutter_native_splash config
  lib/core/env.dart     downloadUrl
  lib/features/gate/gate_screens.dart, lib/features/mess/home_screen.dart
  assets/translations/bn.json, en.json
  android/app/build.gradle.kts   release signing from key.properties
apps/admin/src/app/(panel)/app-control/config-form.tsx   copy tweak
scripts/release-apk.sh  build + rename + sha256 (+ gh release, only when asked)
```

---

### Task 1: Logo, favicons, app icon PNGs, WebP screenshots, fonts

**Files:**
- Create: `apps/website/package.json`, `apps/website/tools/build-assets.mjs`, `apps/website/img/logo.svg`, `apps/website/favicon.svg`, `apps/website/site.webmanifest`, `apps/website/test/assets.test.mjs`
- Output (committed): `apps/website/favicon-32.png`, `apps/website/apple-touch-icon.png`, `apps/website/img/og.png`, `apps/website/img/shot-*.webp`, `apps/website/fonts/*.woff2`, `apps/mobile/assets/branding/{icon-1024,icon-foreground-1024,splash-logo}.png`
- Modify: `.gitignore` (add `apps/website/node_modules/`)

**Interfaces:**
- Produces: `img/logo.svg` (the mark, viewBox 0 0 100 100); screenshot files `img/shot-home.webp`, `shot-meal.webp`, `shot-bazar.webp`, `shot-summary.webp`, `shot-chat.webp`, `shot-duty.webp`, `shot-poll.webp` (720 px wide); font files `fonts/anek-bangla-bengali.woff2`, `fonts/anek-bangla-latin.woff2`, `fonts/plus-jakarta-sans-latin.woff2`; npm scripts `assets`, `test`, `check`.

- [ ] **Step 1: Write the logo SVGs**

`img/logo.svg` and `favicon.svg` are the mark from `Mark.dc.html` kind `a`, exactly:
`<rect width="100" height="100" rx="22" fill="#0F5E4A"/>`, roof `M20 50 L50 24 L80 50` stroke `#7EE2B8` width 7 round caps/joins, plate `circle cx=50 cy=62 r=17 fill #FFFFFF`, rim `circle cx=50 cy=62 r=9.5` stroke `#0F5E4A` width 3. The app foreground variant has no `rect`, and the roof and plate are scaled to 0.62 around (50,50) so they sit inside Android's adaptive-icon safe zone; its strokes stay mint/white on a transparent background.

- [ ] **Step 2: Write the failing asset test** `test/assets.test.mjs`

```js
test('site icons exist at exact sizes', async () => {
  assert.deepEqual(await size('favicon-32.png'), [32, 32]);
  assert.deepEqual(await size('apple-touch-icon.png'), [180, 180]);
  assert.deepEqual(await size('img/og.png'), [1200, 630]);
});
test('app icon sources exist', async () => {
  assert.deepEqual(await size('../mobile/assets/branding/icon-1024.png'), [1024, 1024]);
  assert.deepEqual(await size('../mobile/assets/branding/icon-foreground-1024.png'), [1024, 1024]);
});
test('seven screenshots as 720px webp under 90 KB each', ...);
test('three woff2 fonts present', ...);
```
(`size` reads dimensions with `sharp(path).metadata()`.)

- [ ] **Step 3: Run it — expect FAIL** (`cd apps/website && npm test`)

- [ ] **Step 4: Implement `tools/build-assets.mjs`**

Uses `sharp` to render the SVGs (density high enough for 1024 px). `og.png` 1200×630: ground `#F4F6F3`, logo 220 px left, "মেস ম্যানেজার" + "খাতা নয়, phone-এ মেসের হিসাব" rendered from an inline SVG using the copied Anek Bangla font file. Screenshots: `cwebp -q 78 -resize 720 0` from `docs/screenshots/android/{11-manager-home,17-meal-calendar,19-bazar-list,48-month-summary-meal,86-chat-reply-reaction,67-duty-week,77-poll-voted}.png` to the names in Interfaces. Fonts: copy from `node_modules/@fontsource-variable/anek-bangla/files/anek-bangla-{bengali,latin}-wght-normal.woff2` and `@fontsource-variable/plus-jakarta-sans/files/plus-jakarta-sans-latin-wght-normal.woff2` to the names in Interfaces. `site.webmanifest`: name "মেস ম্যানেজার", theme_color `#0F5E4A`, background `#F4F6F3`, icons 180 + svg.

- [ ] **Step 5: Run `npm install && npm run assets && npm test` — expect PASS**

- [ ] **Step 6: Commit** (`git add apps/website .gitignore apps/mobile/assets/branding`)

---

### Task 2: App launcher icon and splash

**Files:**
- Modify: `apps/mobile/pubspec.yaml` (dev_dependencies + config blocks), generated `android/app/src/main/res/mipmap-*/`, `res/mipmap-anydpi-v26/`, `res/drawable*/launch_background.xml`, `res/values*/styles.xml`

**Interfaces:**
- Consumes: `assets/branding/icon-1024.png`, `icon-foreground-1024.png`, `splash-logo.png` from Task 1.

- [ ] **Step 1:** Add `flutter_launcher_icons` and `flutter_native_splash` (latest stable) as dev_dependencies. Config: `flutter_launcher_icons: android: true, ios: false, image_path: assets/branding/icon-1024.png, adaptive_icon_background: "#0F5E4A", adaptive_icon_foreground: assets/branding/icon-foreground-1024.png, min_sdk_android: 21`. `flutter_native_splash: color: "#0F5E4A", image: assets/branding/splash-logo.png, android_12: {color: "#0F5E4A", image: assets/branding/splash-logo.png}, ios: false, web: false`.
- [ ] **Step 2:** Run `dart run flutter_launcher_icons` and `dart run flutter_native_splash:create`.
- [ ] **Step 3: Verify** — `mipmap-anydpi-v26/ic_launcher.xml` exists; `md5 -q android/app/src/main/res/mipmap-hdpi/ic_launcher.png` ≠ `13e9c72ec37fac220397aa819fa1ef2d` (the Flutter default); `flutter analyze` → "No issues found!"; `flutter build apk --debug` succeeds.
- [ ] **Step 4: Commit.**

---

### Task 3: Update prompts open the download link

**Files:**
- Modify: `apps/mobile/lib/core/env.dart:18`, `lib/features/gate/gate_screens.dart:~90`, `lib/features/mess/home_screen.dart:~240`, `assets/translations/bn.json`, `assets/translations/en.json`, `apps/admin/src/app/(panel)/app-control/config-form.tsx:127,163`
- Test: `apps/mobile/test/update_link_test.dart`

**Interfaces:**
- Produces: `Env.downloadUrl` (String) = `String.fromEnvironment('DOWNLOAD_URL', defaultValue: 'https://github.com/imamhossenbu/mess-manager/releases/latest')`. `Env.playStoreUrl` is removed.

- [ ] **Step 1: Failing test** — `Env.downloadUrl` starts with `https://`; `'gate.update.button'.tr()` is `নতুন version নামান` in bn and `Download the new version` in en (use `useLanguage` from `test/support/lang.dart`); neither bn nor en translation file contains `Play Store`.
- [ ] **Step 2:** Run `flutter test test/update_link_test.dart` — FAIL.
- [ ] **Step 3:** Implement. Copy (exact):
  - `gate.update.button` bn `নতুন version নামান`, en `Download the new version`
  - `home.updateAvailable` bn `App-এর নতুন version এসেছে। চাপ দিয়ে নামিয়ে নিন।`, en `A new version of the app is out. Tap to download it.`
  - The home `MessageBox` becomes tappable and opens `Env.downloadUrl` with `LaunchMode.externalApplication` (wrap it; do not change `MessageBox` for other callers).
  - Admin: "Play Store-এ নতুন version দেওয়ার পর" → "GitHub-এ নতুন release দেওয়ার পর"; drop "Play Store ও" from the second line.
- [ ] **Step 4:** `flutter test` (all) and `flutter analyze` — PASS / no issues; `cd apps/admin && npm run lint` clean.
- [ ] **Step 5: Commit.**

---

### Task 4: Release signing key

**Files:**
- Modify: `apps/mobile/android/app/build.gradle.kts`
- Create (git-ignored, never committed): `apps/mobile/android/app/upload-keystore.jks`, `apps/mobile/android/key.properties`
- Create: `apps/mobile/android/key.properties.example`

- [ ] **Step 1:** Generate the keystore: `keytool -genkeypair -v -keystore android/app/upload-keystore.jks -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias upload -dname "CN=Mess Manager"` with a random 24-char password (same for store and key), written into `key.properties` as `storePassword`, `keyPassword`, `keyAlias=upload`, `storeFile=upload-keystore.jks`. Confirm `git check-ignore` lists both files before going on.
- [ ] **Step 2:** In `build.gradle.kts`, load `key.properties` (from `rootProject.file("key.properties")`) into a `signingConfigs.create("release")`; the release build type uses it. If the file is missing, a release build fails with the message `Missing android/key.properties — see key.properties.example` (debug builds unaffected).
- [ ] **Step 3: Verify** — `flutter build apk --release` succeeds; `$ANDROID_HOME/build-tools/*/apksigner verify --print-certs build/app/outputs/flutter-apk/app-release.apk` prints `CN=Mess Manager` and not `CN=Android Debug`. Temporarily renaming `key.properties` makes the release build fail with the message above (rename it back).
- [ ] **Step 4: Commit** (gradle file + example only).

---

### Task 5: Page markup and styles (static, no JS)

**Files:**
- Create: `apps/website/index.html`, `apps/website/privacy.html`, `apps/website/css/site.css`, `apps/website/tools/check.mjs`
- Test: `apps/website/test/check.test.mjs` (runs `check.mjs` functions)

**Interfaces:**
- Consumes: Task 1 assets and font names.
- Produces for Task 6: element ids `top`, `features`, `screens`, `steps`, `install`, `faq`, `download`; hooks `[data-i18n="<key>"]` on every text node (keys dot-separated, e.g. `hero.title`); `[data-coverflow]` on the screens stage with children `[data-shot]` (in order meal, bazar, chat, home, summary, duty, poll; home is index 3) and chip buttons `[data-shot-chip]`; buttons `[data-lang-toggle]`, `[data-theme-toggle]`; `<details data-faq>`; hero parts `[data-hero-word]`, `[data-hero-phone]`; class hooks Task 6 adds: `is-revealed`, `reveal`, `is-active`. CSS custom properties `--offset` (integer, per shot) and theme via `[data-theme="dark"]` on `<html>`.

- [ ] **Step 1: Failing test** — `check.test.mjs` asserts on `index.html`:
  - `<html lang="bn">`; `<title>` is `মেস ম্যানেজার — মেসের হিসাব, এক app-এ`
  - every `href` equal to the Download URL constant is the only download target; at least 3 such links (hero, header, final band)
  - every `href="#x"` has a matching `id="x"`
  - every `<img>` has non-empty `alt`, `width`, `height`; all but the hero's middle phone have `loading="lazy"`
  - every referenced local file exists
  - no `class="reveal"` / `is-hidden` in the HTML (Review Focus 2)
  - every `[` placeholder sits on an element with `data-todo`
  - `meta name="viewport"`, `meta name="description"`, `og:title`, `og:image`, `theme-color #0F5E4A`, favicon links present
  - total bytes of html + css + fonts preloaded + images without `loading="lazy"` ≤ 600 KB (Global Constraint)
  - `site.css` contains `@media (prefers-reduced-motion: reduce)` and no `vw`-based widths over `100vw`; `body` has `overflow-x: clip` (Review Focus 1)
- [ ] **Step 2:** `npm test` — FAIL.
- [ ] **Step 3:** Build `index.html` + `site.css` from `Main.dc.html` with `HeroB.dc.html` as the hero and `ShotsFlow.dc.html` as the screens section, sections in the spec's order. Header uses `img/logo.svg`. Replace the canvas placeholder phones with the WebP shots (hero: bazar, home, poll). Layout must hold at 360 px: hero headline `clamp(40px, 9vw, 76px)`; hero phones scale with `clamp`; coverflow becomes a horizontal scroll-snap row under 640 px. Dark theme via `[data-theme="dark"]` tokens. `privacy.html`: same header/footer, Bangla text saying the site stores only the language and theme choice in the browser, the app's data lives in the mess's Supabase account visible to members of that mess, and how to ask for deletion (support email `data-todo`).
- [ ] **Step 4:** `npm test && npm run check` — PASS.
- [ ] **Step 5: Commit.**

---

### Task 6: Behaviour and motion (`core.mjs`, `strings.mjs`, `site.js`)

**Files:**
- Create: `apps/website/js/core.mjs`, `apps/website/js/strings.mjs`, `apps/website/js/site.js`
- Modify: `apps/website/css/site.css` (motion classes), `apps/website/index.html` (`<script type="module" src="js/site.js">`)
- Test: `apps/website/test/core.test.mjs`

**Interfaces:**
- Produces in `core.mjs`:
  - `pickLang(stored: string|null, navLangs: string[]): 'bn'|'en'` — stored wins if valid; else `'bn'` (Bangla default regardless of browser).
  - `pickTheme(stored: string|null, prefersDark: boolean): 'light'|'dark'`
  - `t(key: string, lang: 'bn'|'en', strings: Record<string,string>, fallback: string): string` — en with missing key returns `fallback` (the Bangla text from the DOM).
  - `toDigits(text: string, lang): string` — en maps ০-৯ to 0-9; bn maps 0-9 to ০-৯ only inside `[data-num]` text.
  - `wrapIndex(i: number, n: number): number` — modulo that handles negatives.
  - `shotStyle(offset: number): {x: number, z: number, rotateY: number, scale: number, opacity: number, zIndex: number}` — x = offset·200, z = −|offset|·120, rotateY = 0 / −28 / +28 by sign, opacity 1 − |offset|·0.16 and 0 when |offset| > 3, zIndex 20 − |offset| (the canvas values).
- `strings.mjs`: `export const en = {...}` with one entry per `data-i18n` key in `index.html`.

- [ ] **Step 1: Failing tests** in `core.test.mjs`:
  - `pickLang(null, ['en-US'])` → `'bn'`; `pickLang('en', [])` → `'en'`; `pickLang('xx', [])` → `'bn'`
  - `pickTheme(null, true)` → `'dark'`; `pickTheme('light', true)` → `'light'`
  - `t('missing.key', 'en', {}, 'বাংলা')` → `'বাংলা'`
  - `toDigits('৳৭০.৫৯', 'en')` → `'৳70.59'`
  - `wrapIndex(-1, 7)` → `6`; `wrapIndex(7, 7)` → `0`
  - `shotStyle(0)` → `{x:0, z:0, rotateY:0, scale:1, opacity:1, zIndex:20}`; `shotStyle(-2).rotateY` → `28`; `shotStyle(4).opacity` → `0`
  - parity: every `data-i18n` key in `index.html` (and `privacy.html`) exists in `en`, and `en` has no keys the HTML lacks.
- [ ] **Step 2:** `npm test` — FAIL.
- [ ] **Step 3:** Implement `core.mjs` and `strings.mjs` (English copy: natural, short; brand name "Mess Manager"; hero title "Your mess accounts, on your phone — not in a notebook").
- [ ] **Step 4:** Implement `site.js` wiring, each part guarded so one failure doesn't stop the rest:
  - language toggle (text swap via `t`, `lang` attr, digits, persist `mm-lang`), theme toggle (persist `mm-theme`), set both before first paint via a tiny inline `<head>` script that only sets attributes.
  - hero intro: words rise 24px→0 + fade, 70 ms stagger; phones rise from +120px with `cubic-bezier(.2,.9,.25,1.15)` 900 ms, side phones 150 ms later; after landing, a 6 s ±6px float loop; one pulse ring on the download button at 1.6 s.
  - scroll reveal: `IntersectionObserver` threshold 0.15 adds `reveal` then `is-revealed` (fade up 20px, 600 ms), stagger 70 ms within a section, once.
  - coverflow: applies `shotStyle(offset)` to each `[data-shot]`, 450 ms ease; chips, taps, ←/→ keys and swipe (≥40 px) move it; auto-advance every 4000 ms, stopped for good on the first user interaction or when the tab is hidden; below 640 px it is a native scroll-snap row and the script only syncs the active chip.
  - FAQ: animate `<details>` height open/close 250 ms.
  - `prefers-reduced-motion: reduce` → skip intro, reveal, float, pulse and auto-advance; coverflow switches instantly.
- [ ] **Step 5:** `npm test && npm run check` — PASS. Serve with `npx serve apps/website` and open it once to confirm there are no console errors.
- [ ] **Step 6: Commit.**

---

### Task 7: Vercel config and docs

**Files:**
- Create: `apps/website/vercel.json`, `apps/website/README.md`
- Modify: `README.md` (root: one line linking the website folder)

- [ ] **Step 1:** `vercel.json`: `cleanUrls: true`; cache headers — `/fonts/*` and `/img/*` `public, max-age=31536000, immutable`; HTML `public, max-age=0, must-revalidate`; security headers `X-Content-Type-Options: nosniff`, `Referrer-Policy: strict-origin-when-cross-origin`.
- [ ] **Step 2:** `README.md` (Bangla): Vercel setup (import repo, Root Directory `apps/website`, Framework "Other", no build command, output `.`), how to set the site URL afterwards (`og:url`/`og:image` in `index.html` and `DOWNLOAD_URL` default in `env.dart`), how to fill the `data-todo` placeholders.
- [ ] **Step 3:** Verify JSON parses (`node -e "JSON.parse(require('fs').readFileSync('apps/website/vercel.json'))"`).
- [ ] **Step 4: Commit.**

---

### Task 8: Release script and final checks

**Files:**
- Create: `scripts/release-apk.sh`

- [ ] **Step 1:** `scripts/release-apk.sh <version>`: checks `apps/mobile/android/key.properties` exists; checks `pubspec.yaml` version matches `<version>`; runs `flutter build apk --release --dart-define-from-file=env/prod.json` (fall back to `env/dev.json` with a warning if prod is missing); copies to `build/release/mess-manager.apk`; prints size (MB) and `shasum -a 256`; verifies the cert is not `Android Debug`; prints the exact `gh release create v<version> build/release/mess-manager.apk --title ... --notes ...` command (notes include the SHA-256 and the line "আগে test version install করা থাকলে একবার uninstall করে নতুনটা বসান।") but does **not** run it unless `--publish` is passed.
- [ ] **Step 2:** Run `scripts/release-apk.sh 1.0.0` (without `--publish`). Expect: APK built, file named `mess-manager.apk`, size and SHA printed, cert check passes.
- [ ] **Step 3:** Fill version and size in `index.html` from that output (remove their `data-todo`); `npm test && npm run check` PASS.
- [ ] **Step 4: Visual check** — `npx playwright screenshot --viewport-size=360,780 --full-page` and `--viewport-size=1440,900 --full-page` of the served page (light and dark, bn and en via `localStorage` init script); look at each for overflow, clipping, overlap. Fix what's wrong.
- [ ] **Step 5: Commit.** Report to the user: the `gh release create` command to run (or ask to run it with `--publish`), Vercel steps, and the three open placeholders.
