// rgf21.com - small progressive enhancements. Everything works without JS.
(() => {
  const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;

  // Dates in the visitor's own time zone (server renders UTC as a fallback).
  for (const t of document.querySelectorAll('time[data-ts]:not([data-fmt])')) {
    const d = new Date(Number(t.dataset.ts));
    if (!isNaN(d)) t.textContent = d.toLocaleString(undefined, { dateStyle: 'medium', timeStyle: 'short' });
  }

  // Sticky glass navbar + mobile menu.
  const nav = document.querySelector('.nav');
  const onScroll = () => nav && nav.classList.toggle('scrolled', scrollY > 8);
  addEventListener('scroll', onScroll, { passive: true }); onScroll();
  const mb = document.querySelector('.menu-btn');
  if (mb && nav) {
    mb.addEventListener('click', () => { const o = nav.classList.toggle('open'); mb.setAttribute('aria-expanded', String(o)); });
    nav.querySelectorAll('nav a').forEach((a) => a.addEventListener('click', () => { nav.classList.remove('open'); mb.setAttribute('aria-expanded', 'false'); }));
  }

  // Scroll reveal.
  const rv = document.querySelectorAll('.rv');
  if (reduce || !('IntersectionObserver' in window)) rv.forEach((e) => e.classList.add('in'));
  else {
    const io = new IntersectionObserver((es) => es.forEach((e) => { if (e.isIntersecting) { e.target.classList.add('in'); io.unobserve(e.target); } }), { rootMargin: '0px 0px -8% 0px', threshold: 0.08 });
    rv.forEach((e) => io.observe(e));
  }

  // Hero screenshot: starts tilted back, straightens as you scroll.
  const tilt = document.querySelector('.tilt');
  if (tilt && !reduce) {
    let raf = 0;
    const upd = () => {
      raf = 0;
      const r = tilt.getBoundingClientRect();
      const p = Math.min(1, Math.max(0, (innerHeight - r.top) / (innerHeight * 0.9)));
      tilt.style.setProperty('--t', (1 - p).toFixed(3));
    };
    addEventListener('scroll', () => { if (!raf) raf = requestAnimationFrame(upd); }, { passive: true });
    addEventListener('resize', upd); upd();
  } else if (tilt) tilt.style.setProperty('--t', '0');

  // Feature cards: glow follows the cursor.
  document.querySelectorAll('.feat').forEach((c) => c.addEventListener('pointermove', (e) => {
    const r = c.getBoundingClientRect();
    c.style.setProperty('--mx', `${e.clientX - r.left}px`); c.style.setProperty('--my', `${e.clientY - r.top}px`);
  }));

  // Screenshot gallery tabs.
  const tabs = document.querySelectorAll('.tabs [role=tab]');
  tabs.forEach((b) => b.addEventListener('click', () => {
    tabs.forEach((x) => { const on = x === b; x.setAttribute('aria-selected', String(on)); x.tabIndex = on ? 0 : -1; const p = document.getElementById(x.getAttribute('aria-controls')); if (p) { p.classList.toggle('on', on); p.hidden = false; } });
  }));
  document.querySelector('.tabs')?.addEventListener('keydown', (e) => {
    if (e.key !== 'ArrowRight' && e.key !== 'ArrowLeft') return;
    const a = [...tabs], i = a.indexOf(document.activeElement);
    if (i < 0) return;
    const n = a[(i + (e.key === 'ArrowRight' ? 1 : a.length - 1)) % a.length]; n.focus(); n.click();
  });

  // Referral link: copy button.
  document.querySelectorAll('[data-copy]').forEach((b) => b.addEventListener('click', async () => {
    const inp = document.getElementById(b.dataset.copy);
    if (!inp) return;
    const label = b.querySelector('span');
    try { await navigator.clipboard.writeText(inp.value); }
    catch { inp.select(); try { document.execCommand('copy'); } catch { /* user can copy by hand */ } }
    b.classList.add('copied'); if (label) label.textContent = 'Copied!';
    setTimeout(() => { b.classList.remove('copied'); if (label) label.textContent = 'Copy'; }, 2000);
  }));
  document.querySelectorAll('.reflink input').forEach((i) => i.addEventListener('focus', () => i.select()));

  // FAQ: one open at a time.
  const ds = document.querySelectorAll('.faq details');
  ds.forEach((d) => d.addEventListener('toggle', () => { if (d.open) ds.forEach((o) => { if (o !== d) o.open = false; }); }));
})();
(() => {
  // Dates only (changelog, history): the visitor's own locale.
  for (const t of document.querySelectorAll('time[data-fmt="date"]')) {
    const d = new Date(Number(t.dataset.ts));
    if (!isNaN(d)) t.textContent = d.toLocaleDateString(undefined, { dateStyle: 'medium' });
  }
  // Premium countdown (account page): "12d 4h 03m", refreshed every 30 s.
  const cds = document.querySelectorAll('.countdown[data-until]');
  if (!cds.length) return;
  const tick = () => cds.forEach((el) => {
    const ms = Number(el.dataset.until) - Date.now();
    if (!(ms > 0)) { el.textContent = 'Expired'; return; }
    const d = Math.floor(ms / 864e5), h = Math.floor(ms / 36e5) % 24, m = Math.floor(ms / 6e4) % 60;
    el.textContent = `${d ? `${d}d ` : ''}${h}h ${String(m).padStart(2, '0')}m left`;
  });
  tick(); setInterval(tick, 30000);
})();
