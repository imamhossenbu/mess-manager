# Fonts

- **Hind Siliguri** (OFL.txt): all Bangla and Latin text.
- **BnDigits**: Anek Bangla (OFL-AnekBangla.txt), cut down to only the
  Bangla digits ০-৯ and ৳, so numbers use Anek Bangla while words stay in Hind Siliguri.
  The theme sets `fontFamily: 'BnDigits'` with `fontFamilyFallback: ['HindSiliguri']`.

Rebuild the digit files (needs `pip install fonttools`):

```sh
curl -sLo anek.ttf "https://github.com/google/fonts/raw/main/ofl/anekbangla/AnekBangla%5Bwdth%2Cwght%5D.ttf"
for w in 400 500 600 700; do
  fonttools varLib.instancer anek.ttf wght=$w wdth=100 -o inst-$w.ttf
  pyftsubset inst-$w.ttf --unicodes="U+09E6-09EF,U+09F3" --layout-features='*' --name-IDs='*' \
    --output-file=AnekBanglaDigits-$w.ttf
done
```
