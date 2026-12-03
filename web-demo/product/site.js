(() => {
  const dialog = document.querySelector('#topic-dialog');
  if (dialog && typeof dialog.showModal === 'function') {
    const body = dialog.querySelector('.dialog-content');
    const close = dialog.querySelector('.dialog-close');
    let opener;
    const openTopic = (key, link) => {
      const detail = document.getElementById('topic-' + key)?.querySelector('.topic-detail');
      if (!detail || dialog.open) return false;
      opener = link;
      const clone = detail.cloneNode(true);
      clone.querySelector('h2').id = 'dialog-title';
      body.replaceChildren(clone);
      dialog.scrollTop = 0;
      dialog.showModal();
      close.focus();
      return true;
    };
    document.documentElement.classList.add('topic-dialog-ready');
    for (const link of document.querySelectorAll('[data-topic]')) {
      link.setAttribute('aria-haspopup','dialog');
      link.addEventListener('click', event => {
        if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
        if (openTopic(link.dataset.topic,link)) event.preventDefault();
      });
    }
    close.addEventListener('click',()=>dialog.close());
    dialog.addEventListener('click',event=>{
      const r=dialog.getBoundingClientRect();
      if (event.target===dialog && (event.clientX<r.left || event.clientX>r.right || event.clientY<r.top || event.clientY>r.bottom)) dialog.close();
    });
    dialog.addEventListener('close',()=>{body.replaceChildren();opener?.focus({preventScroll:true});});
    if (location.hash.startsWith('#topic-')) openTopic(location.hash.slice(7),null);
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
    const select = (id) => {
      for (const button of buttons) button.setAttribute('aria-pressed',String(button.dataset.chart===id));
      for (const plot of plots) {
        plot.hidden = plot.id!==id;
        if (!plot.hidden && !plot.classList.contains('drawn')) observer?.observe(plot);
      }
    };
    for (const button of buttons) {
      button.setAttribute('aria-controls',button.dataset.chart);
      button.addEventListener('click',()=>select(button.dataset.chart));
    }
    select(buttons[0].dataset.chart);
  }
})();
