# Download website, logo and app icon — design

Date: 2026-12-08 · Status: approved by the user (design ক, hero ক-২, logo ক)

## Why

Mess Manager is not on the Play Store. People in a mess need one link they can open on their phone, see what the app does, trust it, and install the APK. The website is that link. The app also needs its own logo: it still ships Flutter's blue default icon and splash.

## Goals

- A single-page download website in Bangla first, with an English toggle.
- One big download button that always gets the newest APK.
- Real app screenshots (demo mess "সবুজ ছায়া মেস"), shown in the middle of the page.
- A clear install guide for sideloading, and an honest trust section.
- Logo ক ("ঘর আর থালা") used as the app launcher icon, splash, website logo and favicon.
- The app's "update" button opens the website instead of the Play Store.

## Non-goals

- No Play Store listing, no iOS build.
- No accounts, forms, analytics or backend on the website.
- No new app screenshots: the existing ones in `docs/screenshots/android/` are used.

## Anti-goals (would make it a failure)

- A slow page on a cheap phone with bad internet.
- A download button that points to an old version.
- Updates that fail because a release was signed with a different key.

## Approved visual design

Canvas: https://claude.ai/artifact/S6tjLdisxwc16wWFPZzfTh — design **ক** with **hero ক-২**. Section order:

1. Header: logo ক + "মেস ম্যানেজার", links (সুবিধা, কীভাবে চলে, ছবি, Install গাইড, প্রশ্নোত্তর), বাংলা/EN switch, dark-mode button.
2. Hero ক-২: centered headline "খাতা নয়, phone-এ মেসের হিসাব", download + install-guide buttons, meta line, three phones (বাজার, হোম, Poll) rising from a green half-circle.
3. Features: six cards.
4. Screens (middle): coverflow of 7 real screenshots (হোম in the middle), with name chips; tapping a phone or chip brings it to the center.
5. ৩ ধাপে শুরু.
6. Install guide: 4 steps.
7. FAQ.
8. Final download band, footer (Privacy, GitHub, support email).

The user approved this layout from a screenshot of the canvas (2026-12-08) and asked for proper animation and a premium font on top of it.

Colors follow the app: green `#0F5E4A`, mint `#7EE2B8`, ground `#F4F6F3`, ink `#16211C`.

### Type (premium)
- Headings: **Anek Bangla** variable (weights 600–800), tight line height, slight negative tracking on the largest sizes.
- Body and UI: **Plus Jakarta Sans** first in the stack for Latin words ("app", "phone", "PDF"), **Anek Bangla** second for Bangla glyphs, so mixed lines look like one family. Digits stay Bangla in Bangla mode.
- Fonts are self-hosted as subset `woff2` with `font-display: swap` and `<link rel="preload">` for the two heading/body files (no Google Fonts request at runtime).

### Motion
- Hero on load: headline words rise and fade in one after another; the three phones rise from the green half-circle with a spring ease, the side phones settling to their tilt a beat after the middle one.
- Scroll reveal: each section's heading and cards fade up once as they enter the screen (IntersectionObserver, 60–80 ms stagger).
- Hero phones: a slow float (a few px) after they land; slight parallax on scroll.
- Coverflow: 450 ms eased transform between screens; swipe and arrow keys move it; it auto-advances every 4 s until the visitor touches it.
- Buttons: lift and shadow on hover, press-down on tap; the download button has a soft pulse ring once after the hero settles.
- FAQ: smooth open/close height animation.
- Everything respects `prefers-reduced-motion` (no movement, instant states), and uses only `transform`/`opacity` so it stays smooth on cheap phones.

## Approaches considered

- **APK hosting:** (picked) GitHub Releases, with the button pointing at `https://github.com/imamhossenbu/mess-manager/releases/latest/download/mess-manager.apk`, so a new release never needs a website deploy. Rejected: APK inside the Vercel deploy (100 MB upload limit, redeploy per version).
- **Website stack:** (picked) plain HTML/CSS + a little vanilla JS in `apps/website/`, deployed to Vercel as a static site with no build step. Rejected: Next.js like the admin panel (too heavy for one page).
- **Screenshots:** (picked) the existing real screenshots from `docs/screenshots/android/`, converted to WebP. Rejected: new captures from the live DB.

## What gets built

### Website (`apps/website/`)
- `index.html`, `privacy.html`, `css/site.css`, `js/site.js`, `img/` (WebP screenshots, logo SVG), favicon set (`favicon.svg`, `favicon-32.png`, `apple-touch-icon.png` 180px, `site.webmanifest`).
- Language: Bangla in the HTML; English strings in `js/site.js`; the choice is stored in `localStorage` and sets `<html lang>`.
- Dark mode: follows the phone, and the header button overrides it, stored in `localStorage`.
- Coverflow: CSS transforms driven by a small script; works with tap and keyboard; on narrow phones it becomes a horizontal swipe row.
- Images lazy-loaded except the hero; whole page target under ~600 KB before the APK.
- Meta tags for link previews (title, description, image) so a link shared in Messenger shows a card.
- `vercel.json` only if needed for clean URLs and caching headers.

### App (`apps/mobile/`)
- Launcher icon from logo ক: Android mipmaps plus an adaptive icon (green background, mint/white foreground), generated with `flutter_launcher_icons`.
- Splash screen uses logo ক on green instead of the Flutter logo (`flutter_native_splash`).
- `Env.playStoreUrl` becomes `Env.downloadUrl` (the website); the update copy changes from "Play Store" to "নতুন version নামান" / "Download the new version" in both translation files.
- Release signing: a new release keystore, loaded from `android/key.properties` (git-ignored); the release build stops using the debug key. The user keeps a backup of the keystore and its passwords.

### Release
- Build `flutter build apk --release` (a single universal APK), name it `mess-manager.apk`, publish as a GitHub Release with its SHA-256 in the notes.

## Left to the user

- The Vercel deploy itself (connect the repo, root `apps/website`), and telling me the final URL so the app's update link and the site's preview tags use it.
- Backing up the keystore.
- Answers for the placeholders below.

## Placeholders still open

- Support email shown in the footer.
- Answer to "টাকা লাগবে?" (is the app free?).
- Website URL (known after the first Vercel deploy).
- Version and size are filled from the first release.
