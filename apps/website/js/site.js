// Page behaviour: language, theme, hero intro, scroll reveal, coverflow, FAQ.
// Every part is guarded so one failure leaves the rest (and the plain page) working.
import { pickLang, pickTheme, t, toDigits, wrapIndex, shotStyle } from './core.mjs';
import { en } from './strings.mjs';

const root = document.documentElement;
const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;
const $$ = (sel, el = document) => [...el.querySelectorAll(sel)];
const store = {
  get: (k) => { try { return localStorage.getItem(k); } catch { return null; } },
  set: (k, v) => { try { localStorage.setItem(k, v); } catch { /* private mode */ } },
};
const guard = (name, fn) => { try { fn(); } catch (e) { console.error(`[site] ${name}`, e); } };

// ---------- Language ----------
const bangla = new WeakMap(); // element -> original Bangla text / aria-label
let lang = 'bn';
const langListeners = [];

function applyLang(next) {
  lang = next;
  root.lang = next;
  for (const el of $$('[data-i18n]')) {
    if (!bangla.has(el)) bangla.set(el, el.textContent);
    el.textContent = t(el.dataset.i18n, next, en, bangla.get(el));
  }
  for (const el of $$('[data-i18n-aria]')) {
    if (!bangla.has(el)) bangla.set(el, el.getAttribute('aria-label') ?? '');
    el.setAttribute('aria-label', t(el.dataset.i18nAria, next, en, bangla.get(el)));
  }
  for (const el of $$('[data-num]')) el.textContent = toDigits(el.textContent, next);
  langListeners.forEach((fn) => fn(next));
}

guard('lang', () => {
  const initial = pickLang(store.get('mm-lang'), navigator.languages ?? []);
  if (initial !== 'bn') applyLang(initial);
  for (const btn of $$('[data-lang-toggle]')) {
    btn.addEventListener('click', () => {
      const next = lang === 'bn' ? 'en' : 'bn';
      store.set('mm-lang', next);
      applyLang(next);
    });
  }
});

// ---------- Theme ----------
guard('theme', () => {
  const dark = matchMedia('(prefers-color-scheme: dark)');
  root.dataset.theme = pickTheme(store.get('mm-theme'), dark.matches);
  for (const btn of $$('[data-theme-toggle]')) {
    btn.addEventListener('click', () => {
      const next = root.dataset.theme === 'dark' ? 'light' : 'dark';
      root.dataset.theme = next;
      store.set('mm-theme', next);
    });
  }
  dark.addEventListener('change', (e) => {
    if (!store.get('mm-theme')) root.dataset.theme = e.matches ? 'dark' : 'light';
  });
});

// ---------- Header shadow ----------
guard('header', () => {
  const header = document.querySelector('.site-header');
  if (!header) return;
  const update = () => header.classList.toggle('scrolled', scrollY > 8);
  addEventListener('scroll', update, { passive: true });
  update();
});

// ---------- Hero intro ----------
// The <head> script adds `intro` (hidden start state) to <html> when motion is allowed.
guard('intro', () => {
  if (reduced || !root.classList.contains('intro')) { root.classList.remove('intro'); return; }
  $$('[data-hero-word]').forEach((el, i) => el.style.setProperty('--delay', `${i * 70}ms`));
  const phones = $$('[data-hero-phone]');
  phones.forEach((el, i) => {
    const side = !el.classList.contains('hero-phone-mid');
    el.style.setProperty('--delay', `${200 + (side ? 150 : 0)}ms`);
    el.style.setProperty('--float-delay', `${-i * 2}s`);
  });
  requestAnimationFrame(() => requestAnimationFrame(() => root.classList.add('intro-run')));
  // After the phones land (200 + 150 + 900 ms), hand over to the float loop.
  setTimeout(() => {
    root.classList.remove('intro', 'intro-run');
    document.querySelector('.hero')?.classList.add('float');
  }, 1300);
  setTimeout(() => document.querySelector('.hero .btn-dark')?.classList.add('pulse'), 1600);
});

// ---------- Scroll reveal ----------
const REVEAL = ['.section-head', '.cards > *', '.flow', '.chips', '.install-steps > li', 'details', '.final'];
guard('reveal', () => {
  if (reduced || !('IntersectionObserver' in window)) return;
  const io = new IntersectionObserver((entries) => {
    for (const e of entries) {
      if (!e.isIntersecting) continue;
      e.target.classList.add('is-revealed');
      io.unobserve(e.target);
    }
  }, { threshold: 0.15 });
  for (const section of $$('main section:not(.hero)')) {
    // Only hide what is still below the fold, so nothing on screen blinks out.
    const items = $$(REVEAL.join(','), section).filter((el) => el.getBoundingClientRect().top > innerHeight);
    items.forEach((el, i) => {
      el.style.setProperty('--delay', `${Math.min(i, 6) * 70}ms`);
      el.classList.add('reveal');
      io.observe(el);
    });
  }
});

// ---------- Coverflow ----------
guard('coverflow', () => {
  const flow = document.querySelector('[data-coverflow]');
  if (!flow) return;
  const shots = $$('[data-shot]', flow);
  const chips = $$('[data-shot-chip]');
  const title = document.querySelector('[data-flow-title]');
  const body = document.querySelector('[data-flow-body]');
  const bodies = $$('[data-i18n]', document.querySelector('template[data-shot-text]')?.content ?? document.createDocumentFragment());
  const narrow = matchMedia('(max-width: 640px)');
  let active = Math.max(0, shots.findIndex((s) => s.classList.contains('is-active')));
  let timer = null;

  const caption = () => {
    if (title && chips[active]) {
      title.textContent = chips[active].textContent;
      title.dataset.i18n = chips[active].dataset.i18n;
      bangla.set(title, bangla.get(chips[active]) ?? chips[active].textContent);
    }
    const b = bodies[active];
    if (body && b) {
      body.dataset.i18n = b.dataset.i18n;
      bangla.set(body, b.textContent);
      body.textContent = t(b.dataset.i18n, lang, en, b.textContent);
    }
  };

  const render = () => {
    shots.forEach((el, i) => {
      el.classList.toggle('is-active', i === active);
      el.setAttribute('aria-hidden', String(i !== active && !narrow.matches));
      if (narrow.matches) { el.style.transform = ''; el.style.opacity = ''; el.style.zIndex = ''; return; }
      let off = i - active;
      if (off > shots.length / 2) off -= shots.length;
      if (off < -shots.length / 2) off += shots.length;
      const s = shotStyle(off);
      el.style.transform = `translateX(${s.x}px) translateZ(${s.z}px) rotateY(${s.rotateY}deg) scale(${s.scale})`;
      el.style.opacity = String(s.opacity);
      el.style.zIndex = String(s.zIndex);
      el.style.pointerEvents = s.opacity === 0 ? 'none' : '';
    });
    chips.forEach((c, i) => {
      c.classList.toggle('is-active', i === active);
      c.setAttribute('aria-pressed', String(i === active));
    });
    caption();
  };

  const go = (i, { scroll = true } = {}) => {
    active = wrapIndex(i, shots.length);
    render();
    if (narrow.matches && scroll) {
      const s = shots[active];
      flow.scrollTo({ left: s.offsetLeft - (flow.clientWidth - s.clientWidth) / 2, behavior: reduced ? 'auto' : 'smooth' });
    }
  };

  const stop = () => { clearInterval(timer); timer = null; };
  const interact = (fn) => (e) => { stop(); fn(e); };

  chips.forEach((c, i) => c.addEventListener('click', interact(() => go(i))));
  // A swipe ends with a click on the shot under the finger; `swiped` stops that click undoing the move.
  let swiped = false;
  shots.forEach((s, i) => s.addEventListener('click', interact(() => {
    if (swiped) { swiped = false; return; }
    if (!narrow.matches) go(i);
  })));
  flow.addEventListener('keydown', (e) => {
    if (e.key === 'ArrowLeft') { e.preventDefault(); stop(); go(active - 1); }
    if (e.key === 'ArrowRight') { e.preventDefault(); stop(); go(active + 1); }
  });

  let startX = null;
  flow.addEventListener('pointerdown', (e) => { stop(); startX = e.clientX; });
  flow.addEventListener('pointerup', (e) => {
    if (startX === null || narrow.matches) { startX = null; return; }
    const dx = e.clientX - startX;
    startX = null;
    swiped = Math.abs(dx) >= 40;
    if (swiped) { go(active + (dx < 0 ? 1 : -1)); setTimeout(() => { swiped = false; }, 0); }
  });
  flow.addEventListener('pointercancel', () => { startX = null; });

  // Narrow screens: native scroll-snap row; keep the chip in step with what is centred.
  let raf = 0;
  flow.addEventListener('scroll', () => {
    if (!narrow.matches) return;
    cancelAnimationFrame(raf);
    raf = requestAnimationFrame(() => {
      const mid = flow.scrollLeft + flow.clientWidth / 2;
      let best = 0;
      shots.forEach((s, i) => {
        if (Math.abs(s.offsetLeft + s.clientWidth / 2 - mid) < Math.abs(shots[best].offsetLeft + shots[best].clientWidth / 2 - mid)) best = i;
      });
      if (best !== active) { active = best; render(); }
    });
  }, { passive: true });
  flow.addEventListener('touchstart', stop, { passive: true });
  narrow.addEventListener('change', () => go(active));

  document.addEventListener('visibilitychange', () => { if (document.hidden) stop(); });
  langListeners.push(caption);

  render();
  if (narrow.matches) requestAnimationFrame(() => go(active));

  if (!reduced && 'IntersectionObserver' in window) {
    let started = false;
    const io = new IntersectionObserver(([e]) => {
      if (!e.isIntersecting || started || document.hidden) return;
      started = true;
      io.disconnect();
      timer = setInterval(() => go(active + 1, { scroll: true }), 4000);
    }, { threshold: 0.4 });
    io.observe(flow);
  }
});

// ---------- FAQ ----------
guard('faq', () => {
  if (reduced || !Element.prototype.animate) return;
  for (const d of $$('details[data-faq]')) {
    const summary = d.querySelector('summary');
    let anim = null;
    summary.addEventListener('click', (e) => {
      e.preventDefault();
      const from = d.offsetHeight;
      const opening = !d.open || d.dataset.closing === '1';
      anim?.cancel();
      if (opening) {
        delete d.dataset.closing;
        d.open = true;
        const to = d.offsetHeight;
        anim = d.animate({ height: [`${from}px`, `${to}px`] }, { duration: 250, easing: 'ease' });
        anim.onfinish = () => { anim = null; };
      } else {
        d.dataset.closing = '1';
        const to = summary.offsetHeight + (d.offsetHeight - d.clientHeight);
        anim = d.animate({ height: [`${from}px`, `${to}px`] }, { duration: 250, easing: 'ease' });
        anim.onfinish = () => { d.open = false; delete d.dataset.closing; anim = null; };
      }
    });
  }
});
