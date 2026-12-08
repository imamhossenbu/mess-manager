// Pure helpers for site.js. No DOM access here, so Node tests can import them.

const BN_DIGITS = '০১২৩৪৫৬৭৮৯';

/** Bangla is the default for everyone; only an explicit stored choice switches. */
export function pickLang(stored, _navLangs) {
  return stored === 'en' || stored === 'bn' ? stored : 'bn';
}

export function pickTheme(stored, prefersDark) {
  if (stored === 'light' || stored === 'dark') return stored;
  return prefersDark ? 'dark' : 'light';
}

/** Bangla lives in the DOM; English comes from `strings`, falling back to the Bangla. */
export function t(key, lang, strings, fallback) {
  if (lang !== 'en') return fallback;
  return Object.prototype.hasOwnProperty.call(strings, key) ? strings[key] : fallback;
}

export function toDigits(text, lang) {
  if (lang === 'en') return text.replace(/[০-৯]/g, (d) => String(BN_DIGITS.indexOf(d)));
  return text.replace(/[0-9]/g, (d) => BN_DIGITS[Number(d)]);
}

export function wrapIndex(i, n) {
  return ((i % n) + n) % n;
}

/** Coverflow position for a shot `offset` steps from the active one. */
export function shotStyle(offset) {
  const d = Math.abs(offset);
  return {
    x: offset * 200,
    z: d === 0 ? 0 : -d * 120,
    rotateY: offset === 0 ? 0 : offset < 0 ? 28 : -28,
    scale: 1,
    opacity: d > 3 ? 0 : 1 - d * 0.16,
    zIndex: 20 - d,
  };
}
