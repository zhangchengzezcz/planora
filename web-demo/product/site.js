(() => {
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
    const select = (id) => {
      for (const button of buttons) button.setAttribute('aria-pressed', String(button.dataset.chart === id));
      for (const plot of plots) {
        plot.hidden = plot.id !== id;
        if (!plot.hidden && !plot.classList.contains('drawn')) observer?.observe(plot);
      }
    };
    for (const button of buttons) {
      button.setAttribute('aria-controls', button.dataset.chart);
      button.addEventListener('click', () => select(button.dataset.chart));
    }
    select(buttons[0].dataset.chart);
  }
})();
