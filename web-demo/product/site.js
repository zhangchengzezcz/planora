(() => {
  const persistLang = (lang) => {
    if (lang !== 'zh' && lang !== 'en') return;
    try { localStorage.setItem('planora_lang', lang); } catch {}
    document.cookie = 'planora_lang=' + lang + '; path=/; max-age=31536000; SameSite=Lax';
  };

  const readSavedLang = () => {
    const cookieMatch = /(?:^|;\s*)planora_lang=(zh|en)(?:;|$)/.exec(document.cookie);
    if (cookieMatch) return cookieMatch[1];
    try {
      const stored = localStorage.getItem('planora_lang');
      if (stored === 'zh' || stored === 'en') return stored;
    } catch {}
    return null;
  };

  const params = new URLSearchParams(location.search);
  const queryLang = params.get('lang');
  if (queryLang === 'zh' || queryLang === 'en') {
    persistLang(queryLang);
    params.delete('lang');
    const nextSearch = params.toString();
    history.replaceState(null, '', location.pathname + (nextSearch ? '?' + nextSearch : '') + location.hash);
  }

  for (const link of document.querySelectorAll('[data-lang-switch]')) {
    link.addEventListener('click', () => persistLang(link.dataset.langSwitch));
  }

  const pageLang = document.documentElement.lang.toLowerCase();
  const isZhRoot = pageLang.startsWith('zh') && (
    location.pathname === '/' ||
    location.pathname === '/index.html' ||
    location.pathname.endsWith('/product/') ||
    location.pathname.endsWith('/product/index.html')
  );
  if (isZhRoot && !readSavedLang()) {
    const browserLang = (navigator.languages?.[0] || navigator.language || '').toLowerCase();
    if (browserLang && !browserLang.startsWith('zh')) {
      const enAlt = document.querySelector('link[rel="alternate"][hreflang="en"]')?.getAttribute('href');
      if (enAlt) location.replace(enAlt);
    }
  }

  for (const chart of document.querySelectorAll('#capability, #training')) {
    const rows = [...chart.querySelectorAll('.plot-caption > div')];
    if (!rows.length) continue;
    const parts = rows.map(row => row.querySelector('dd')?.textContent.trim().split('/').map(Number) ?? []);
    const counts = chart.id === 'capability';
    const ceiling = counts ? parts[0][1] : Math.max(0.8, ...parts.map(p => p[0]));
    if (!(ceiling > 0) || !parts.every(p => p.length === (counts ? 2 : 1) &&
        Number.isFinite(p[0]) && p[0] >= 0 && p[0] <= ceiling && (!counts || p[1] === ceiling))) continue;
    rows.forEach((row, i) => row.style.setProperty('--extent', (100 * parts[i][0] / ceiling) + '%'));
    chart.classList.add('bar-comparison');
  }

  const plots = [...document.querySelectorAll('[data-plot]')];
  const buttons = [...document.querySelectorAll('[data-chart]')];
  const canAnimate = 'IntersectionObserver' in window && !matchMedia('(prefers-reduced-motion: reduce)').matches;
  const observer = canAnimate ? new IntersectionObserver(entries => {
    for (const entry of entries) if (entry.isIntersecting) {
      entry.target.classList.add('drawn');
      observer.unobserve(entry.target);
    }
  }, { threshold: .22 }) : null;

  if (plots.length && buttons.length) {
    document.documentElement.classList.add('charts-ready');
    if (canAnimate) document.documentElement.classList.add('can-animate');
    const select = (id, animateSwitch = false) => {
      for (const button of buttons) button.setAttribute('aria-pressed', String(button.dataset.chart === id));
      for (const plot of plots) {
        plot.hidden = plot.id !== id;
        if (!plot.hidden && !plot.classList.contains('drawn')) {
          if (animateSwitch && canAnimate) requestAnimationFrame(() => plot.classList.add('drawn'));
          else observer?.observe(plot);
        }
      }
    };
    for (const button of buttons) {
      button.setAttribute('aria-controls', button.dataset.chart);
      button.addEventListener('click', () => select(button.dataset.chart, true));
    }
    select(buttons[0].dataset.chart);
  }
})();
