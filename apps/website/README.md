# মেস ম্যানেজার — download website

শুধু HTML, CSS আর ছোট একটা JavaScript। কোনো build লাগে না। APK আসে GitHub Release থেকে:
`https://github.com/imamhossenbu/mess-manager/releases/latest/download/mess-manager.apk`

## Vercel-এ তোলা (একবারই)

1. Vercel-এ **Add New → Project**, তারপর এই GitHub repo import করুন।
2. **Root Directory**: `apps/website`
3. **Framework Preset**: Other। Build আর Install command `vercel.json` থেকে আসবে (কিছু চালায় না), Output Directory `.`
4. **Deploy** চাপুন। এরপর `main`-এ push করলেই site নিজে থেকে update হবে।

## Deploy-এর পর site-এর ঠিকানা বসানো

ধরুন ঠিকানা `https://mess-manager.vercel.app`:

- `index.html`-এ `og:url`-এ পুরো ঠিকানা দিন, আর `og:image`-এ `https://mess-manager.vercel.app/img/og.png`। তারপর দুটোর `data-todo` মুছে দিন।
- চাইলে app-এর update বোতাম সরাসরি website-এ পাঠাতে পারেন: `apps/mobile/lib/core/env.dart`-এ `DOWNLOAD_URL`-এর
  `defaultValue` বদলান, অথবা build-এর সময় `--dart-define=DOWNLOAD_URL=https://...` দিন।

## যেগুলো এখনো খালি (`data-todo`)

`grep -n data-todo *.html` চালালে সব পাবেন। প্রতিটা `[...]` লেখা বদলে আসল তথ্য দিন, তারপর ওই tag থেকে
`data-todo="..."` attribute মুছে দিন:

- hero আর শেষ অংশে version ও APK-এর size। নতুন release-এর পর `scripts/release-apk.sh` এগুলো দেখায়।
- FAQ "টাকা লাগবে?"-র উত্তর
- footer আর `privacy.html`-এ support email
- `og:url`, `og:image` (উপরে দেখুন)

## কাজ করার সময়

```bash
cd apps/website
npm install        # একবার (sharp আর font package)
npm test           # unit test + page check
npm run check      # শুধু page check: link, ছবি, placeholder, first load ≤ 600 KB
npm run assets     # logo/icon/screenshot/font আবার বানাতে চাইলে
python3 -m http.server 8000   # তারপর http://localhost:8000
```

- লেখা বদলাতে: বাংলা লেখা সরাসরি `index.html`-এ, English লেখা `js/strings.mjs`-এ, একই key দিয়ে। Test দুই দিকের key মিলিয়ে দেখে।
- Animation `js/site.js`-এ। কেউ phone-এ "Reduce motion" চালু রাখলে কোনো animation চলে না।
