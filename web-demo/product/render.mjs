import { copy, featureOrder } from './content.mjs';
import { evidence as e } from './evidence.mjs';

export const featureSlugs = featureOrder;

const marks = {
  planning: '<rect x="4" y="6" width="24" height="22" rx="5"/><path d="M4 12h24M11 4v4m10-4v4m-11 12 3 3 7-7"/>',
  managebac: '<path d="M24 12a9 9 0 0 0-16-2L5 14m0 0V7m0 7h7m-4 6a9 9 0 0 0 16 2l3-4m0 0v7m0-7h-7"/>',
  ai: '<path d="M16 4c0 7-5 12-12 12 7 0 12 5 12 12 0-7 5-12 12-12-7 0-12-5-12-12Z"/>',
  'writing-process': '<rect x="4" y="7" width="24" height="18" rx="4"/><path d="m13 12 7 4-7 4z"/>',
  platforms: '<rect x="3" y="6" width="18" height="13" rx="3"/><path d="M8 23h8"/><rect x="20" y="10" width="9" height="16" rx="2"/>',
};

function plot(values, maximum, best = -1) {
  const points = values.map((value, i) => [77 + i * 182, 169 - value / maximum * 130]);
  const line = points.map(([x, y], i) => (i ? 'L' : 'M') + x + ' ' + y.toFixed(2)).join(' ');
  const grid = [39, 104, 169].map(y => `<line class="plot-grid" x1="22" x2="678" y1="${y}" y2="${y}"/>`).join('');
  const circles = points.map(([x, y], i) => `<circle class="point${i === best ? ' best' : ''}" cx="${x}" cy="${y.toFixed(2)}" r="${i === best ? 6 : 4.5}"/>`).join('');
  return `<svg class="plot" viewBox="0 0 700 185" width="700" height="185" aria-hidden="true">${grid}<path class="chart-line" d="${line}"/>${circles}</svg>`;
}

const dims = { 'home-light.webp': [1120, 747], 'assistant-light.webp': [1120, 747], 'mac-ee.webp': [1280, 859], 'mac-menu.webp': [670, 720], 'rainy-day.webp': [960, 600], 'rainy-night.webp': [960, 600] };

function mediaImg(asset, name, alt, priority = false) {
  const [w, h] = dims[name] || [1120, 747];
  return `<img src="${asset(name)}" width="${w}" height="${h}" alt="${alt}" ${priority ? 'fetchpriority="high"' : 'loading="lazy"'}>`;
}

function headerBar(t, language, paths, activePage = 'overview') {
  const asset = (name) => paths.assets + '/media/' + name;
  const homeUrl = paths.assets + (language === 'en' ? '/en/' : '/');
  const otherUrl = activePage === 'overview'
    ? paths.assets + (language === 'en' ? '/' : '/en/')
    : paths.assets + (language === 'en' ? '/features/' + activePage + '/' : '/en/features/' + activePage + '/');
  const aiUrl = paths.assets + (language === 'en' ? '/en/features/ai/' : '/features/ai/');
  return `<header class="mast glass-nav"><nav class="shell nav" aria-label="${t.nav}">
<a class="wordmark" href="${homeUrl}"><img src="${asset('icon.png')}" width="25" height="25" alt="">Planora</a>
<div class="sections"><a href="${homeUrl}">${t.overview}</a><a href="${homeUrl}#features">${t.explore}</a><a href="${aiUrl}">${t.aiNav}</a><a href="${homeUrl}#download">${t.download}</a></div>
<div class="nav-end"><a class="glass-pill ghost" data-lang-switch="${language === 'en' ? 'zh' : 'en'}" href="${otherUrl}" lang="${language === 'en' ? 'zh-Hans' : 'en'}">${t.langLink}</a><a class="glass-pill primary" href="${homeUrl}#download">${t.download}</a></div></nav></header>`;
}

function whatsNewSection(t) {
  return `<section class="shell section whats-new" id="whats-new" aria-labelledby="whats-new-title">
  <div class="section-head">
    <div><p class="eyebrow">${t.whatsNewEyebrow}</p><h2 id="whats-new-title">${t.whatsNewTitle}</h2></div>
    <p>${t.whatsNewSub}</p>
  </div>
  <dl class="glass-card whats-new-list">
    ${t.whatsNewPlatforms.map(([name, summary]) => `<div class="whats-new-row"><dt>${name}</dt><dd>${summary}</dd></div>`).join('')}
  </dl>
</section>`;
}

function downloadSection(t, releases, paths, asset) {
  const card = (key, title, req, label, fmt) => {
    const a = releases[key];
    if (!a) {
      return `<div class="platform glass-card"><h3>${title}</h3><p>${req}</p><span class="glass-pill disabled">${t.comingSoon}</span></div>`;
    }
    return `<div class="platform glass-card"><h3>${title}</h3><p>${req}</p><a class="glass-pill primary" href="${a.url}">${label}</a><div class="release-row"><span>${a.version} · ${fmt} · ${(a.bytes / 1e6).toFixed(1)} MB</span><a class="inline-link" href="${a.notes}">${t.releases} <span aria-hidden="true">↗</span></a></div></div>`;
  };
  const appleCard = (title, req, label) =>
    `<div class="platform glass-card"><h3>${title}</h3><p>${req}</p><a class="glass-pill" href="${paths.demo}">${label}</a><div class="release-row"><span>${t.appleNote}</span><a class="inline-link" href="https://github.com/zhangchengzezcz/planora">${t.source} <span aria-hidden="true">↗</span></a></div></div>`;
  return `<section class="section download" id="download"><div class="shell install"><div class="install-head"><img src="${asset('icon.png')}" width="52" height="52" alt=""><p class="eyebrow">${t.getEyebrow}</p><h2>${t.get}</h2><p class="lead-sm">${t.getSub}</p><a class="inline-link" href="${paths.demo}">${t.openDemo} <span aria-hidden="true">↗</span></a></div><div class="platforms">${card('mac', 'macOS', t.mac, t.dlMac, 'DMG')}${card('windows', 'Windows', t.windows, t.dlWindows, 'EXE')}${card('android', 'Android', t.android, t.dlAndroid, 'APK')}${appleCard('iOS', t.ios, t.dlIos)}${appleCard('iPadOS', t.ipados, t.dlIpados)}</div></div></section>`;
}

function pageShell({ t, title, description, canonical, altZh, altEn, ogImage, cssHref, jsHref, glisseCssHref, glisseJsHref, bootstrapJson, iconHref, header, body, footerSource }) {
  return `<!doctype html>
<html lang="${t.lang}"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="theme-color" content="#ffffff">
<title>${title}</title><meta name="description" content="${description}">
<link rel="canonical" href="${canonical}"><link rel="alternate" hreflang="zh-Hans" href="${altZh}"><link rel="alternate" hreflang="en" href="${altEn}">
<meta property="og:title" content="${title}"><meta property="og:description" content="${description}"><meta property="og:image" content="${ogImage}">
<link rel="icon" href="${iconHref}"><link rel="stylesheet" href="${cssHref}"><link rel="stylesheet" href="${glisseCssHref}"><script src="${jsHref}" defer></script></head>
<body><a class="skip" href="#main">${t.skip}</a><div id="planora-root">${header}<main id="main">${body}</main>
<footer class="shell footer"><strong>Planora</strong><a class="inline-link" href="https://github.com/zhangchengzezcz/planora">${footerSource} <span aria-hidden="true">↗</span></a></footer></div><script id="planora-bootstrap" type="application/json">${bootstrapJson}</script><script type="module" src="${glisseJsHref}"></script></body></html>`;
}

export function render(language, releases, paths) {
  const t = copy[language];
  const locale = language === 'en' ? '/en/' : '/';
  const site = paths.site;
  const asset = (name) => paths.assets + '/media/' + name;
  const featureUrl = (slug) => paths.assets + (language === 'en' ? '/en/features/' : '/features/') + slug + '/';
  const chev = '<span class="chev" aria-hidden="true">›</span>';
  const arrow = '<span aria-hidden="true">↗</span>';

  const card = (slug, idx) => {
    const f = t.features[slug];
    return `<a class="topic-card glass-card" data-topic="${slug}" href="${featureUrl(slug)}"><div class="card-top"><svg viewBox="0 0 32 32" width="32" height="32" class="card-icon" aria-hidden="true">${marks[slug]}</svg><span class="card-index">0${idx + 1}</span></div><div class="card-body"><p class="card-eyebrow">${f.eyebrow}</p><h3>${f.name}</h3><p>${f.hook}</p></div><span class="card-more"><span>${t.learnMore}</span>${chev}</span></a>`;
  };

  const body = `
<section class="hero shell" aria-labelledby="hero-title">
  <p class="eyebrow hero-label">${t.heroEyebrow}</p>
  <h1 id="hero-title">${t.heroTitle}</h1>
  <p class="lead">${t.heroSub}</p>
  <div class="actions">
    <a class="glass-pill primary lg" href="#download">${t.download}</a>
    <a class="glass-pill lg" href="${paths.demo}">${t.demo} ${arrow}</a>
  </div>
  <figure class="hero-figure">
    <div class="hero-media glass-frame">${mediaImg(asset, 'home-light.webp', t.heroAlt, true)}</div>
    <figcaption>${t.heroCaption}</figcaption>
  </figure>
</section>

<section class="shell section spotlight-intro" aria-label="${t.overview}">
  <p class="eyebrow">${t.spotlightEyebrow}</p>
  <h2>${t.spotlightTitle}</h2>
  <p class="lead-sm">${t.spotlightSub}</p>
</section>

<section class="shell section showcase-pair" aria-label="Featured Highlights">
  <article class="showcase-band glass-card">
    <div class="showcase-copy">
      <p class="eyebrow">${t.aiSpotEyebrow}</p>
      <h2>${t.aiSpotTitle}</h2>
      <p>${t.aiSpotBody}</p>
      <a class="learn-link" data-topic="ai" href="${featureUrl('ai')}">${t.aiSpotLink} ${chev}</a>
    </div>
    <div class="showcase-media glass-frame">${mediaImg(asset, 'assistant-light.webp', t.aiAlt)}</div>
  </article>
  <article class="showcase-band glass-card reverse">
    <div class="showcase-copy">
      <p class="eyebrow">${t.eeSpotEyebrow}</p>
      <h2>${t.eeSpotTitle}</h2>
      <p>${t.eeSpotBody}</p>
      <a class="learn-link" data-topic="writing-process" href="${featureUrl('writing-process')}">${t.eeSpotLink} ${chev}</a>
    </div>
    <div class="showcase-media glass-frame">${mediaImg(asset, 'mac-ee.webp', t.eeAlt)}</div>
  </article>
  <article class="showcase-band glass-card">
    <div class="showcase-copy">
      <p class="eyebrow">${t.rainSpotEyebrow}</p>
      <h2>${t.rainSpotTitle}</h2>
      <p>${t.rainSpotBody}</p>
    </div>
    <div class="showcase-media glass-frame">${mediaImg(asset, 'rainy-day.webp', t.rainSpotAltDay)}</div>
  </article>
</section>

<section class="shell section features" id="features" aria-labelledby="feature-title">
  <div class="section-head">
    <div><p class="eyebrow">${t.gridEyebrow}</p><h2 id="feature-title">${t.gridTitle}</h2></div>
    <p>${t.gridSub}</p>
  </div>
  <div class="topic-grid">${featureOrder.map(card).join('')}</div>
</section>

${whatsNewSection(t)}

${downloadSection(t, releases, paths, asset)}`;

  return pageShell({
    t,
    title: 'Planora',
    description: t.heroSub,
    canonical: site + locale,
    altZh: site + '/',
    altEn: site + '/en/',
    ogImage: site + '/media/home-light.webp',
    cssHref: paths.assets + '/site.css?v=20261206-9',
    jsHref: paths.assets + '/site.js?v=20261206-9',
    glisseCssHref: paths.assets + '/glisse-app.css?v=20261206-9',
    glisseJsHref: paths.assets + '/glisse-app.js?v=20261206-9',
    bootstrapJson: JSON.stringify({ language, page: 'overview', releases, assets: paths.assets, demo: paths.demo }).replace(/</g, '\\u003c'),
    iconHref: asset('icon.png'),
    header: headerBar(t, language, paths, 'overview'),
    body,
    footerSource: t.source,
  });
}

export function renderFeaturePage(language, slug, releases, paths) {
  const t = copy[language];
  const f = t.features[slug];
  if (!f) throw Error('Unknown feature slug: ' + slug);
  const site = paths.site;
  const asset = (name) => paths.assets + '/media/' + name;
  const homeUrl = paths.assets + (language === 'en' ? '/en/' : '/');
  const localePath = (language === 'en' ? '/en' : '') + '/features/' + slug + '/';
  const nextSlug = featureOrder[(featureOrder.indexOf(slug) + 1) % featureOrder.length];
  const nextFeature = t.features[nextSlug];
  const nextUrl = paths.assets + (language === 'en' ? '/en/features/' : '/features/') + nextSlug + '/';
  const chev = '<span class="chev" aria-hidden="true">›</span>';
  const arrow = '<span aria-hidden="true">↗</span>';
  const captions = (labels, values) => `<dl class="plot-caption">${labels.map((label, i) => `<div><dt>${label}</dt><dd>${values[i]}</dd></div>`).join('')}</dl>`;

  const visualBlock = f.image
    ? `<figure class="detail-figure"><div class="glass-frame">${mediaImg(asset, f.image, f.alt, true)}</div></figure>`
    : '';

  const modelChartsBlock = f.includeModelCharts ? `
<section class="shell section model" id="model" aria-labelledby="model-title">
  <div class="section-head">
    <div><p class="eyebrow">MINICPM5 1B · V10</p><h2 id="model-title">${t.compareHeading}</h2></div>
    <p>${t.compareBody}</p>
  </div>
  <div class="chart-area glass-card">
    <div class="chart-header"><p class="chip">${e.model}</p><div class="chart-switch" aria-label="${t.tabLabel}"><button type="button" data-chart="capability">${t.compare}</button><button type="button" data-chart="training">${t.training}</button></div></div>
    <section class="chart" id="capability" data-plot><div class="graph-intro"><h3>${t.compareHeading}</h3><p>${t.compareAxis}</p></div>${plot(e.extraction.values, e.extraction.total)}${captions(e.extraction.versions, e.extraction.values.map(x => x + '/' + e.extraction.total))}<p class="graph-note">${t.compareBody}</p></section>
    <section class="chart" id="training" data-plot><div class="graph-intro"><h3>${t.trainingHeading}</h3><p>${t.trainingAxis}</p></div>${plot(e.validation.values, 0.8, e.validation.best)}${captions(t.epochs, e.validation.values.map(x => x.toFixed(4)))}<p class="graph-note">${t.trainingBody}</p></section>
  </div>
  <div class="model-bottom">
    <div class="speed glass-card"><h3>${t.loadTitle}</h3><p class="speed-value">${e.modelLoadSeconds.toFixed(2)} <span>${t.loadUnit}</span></p><p class="fine">${t.loadNote}</p></div>
    <div class="scope glass-card"><p class="fine">${t.limits}</p><a class="inline-link" href="${e.modelRelease}">${t.modelSource} ${arrow}</a></div>
  </div>
</section>` : '';

  const body = `
<section class="shell detail-hero" aria-labelledby="detail-title">
  <a class="back-link glass-pill" href="${homeUrl}#features"><span aria-hidden="true">‹</span> ${t.backOverview}</a>
  <p class="eyebrow detail-eyebrow">${f.eyebrow}</p>
  <h1 id="detail-title">${f.title}</h1>
  <p class="lead">${f.intro}</p>
  ${visualBlock}
</section>
<section class="shell section detail-pillars">
  <div class="pillar-grid">
    ${f.sections.map(([head, copyText], idx) => `<article class="pillar-card glass-card"><span class="card-index">0${idx + 1}</span><h2>${head}</h2><p>${copyText}</p></article>`).join('')}
  </div>
  <div class="detail-actions">
    <a class="glass-pill primary lg" href="${homeUrl}#download">${t.download}</a>
    <a class="glass-pill lg" href="${paths.demo}">${t.openDemo} ${arrow}</a>
    <a class="learn-link" href="${nextUrl}">${t.nextFeature}: ${nextFeature.name} ${chev}</a>
  </div>
</section>
${modelChartsBlock}`;

  return pageShell({
    t,
    title: `${f.name} · Planora`,
    description: f.intro,
    canonical: site + localePath,
    altZh: site + '/features/' + slug + '/',
    altEn: site + '/en/features/' + slug + '/',
    ogImage: site + '/media/' + (f.image || 'home-light.webp'),
    cssHref: paths.assets + '/site.css?v=20261206-9',
    jsHref: paths.assets + '/site.js?v=20261206-9',
    glisseCssHref: paths.assets + '/glisse-app.css?v=20261206-9',
    glisseJsHref: paths.assets + '/glisse-app.js?v=20261206-9',
    bootstrapJson: JSON.stringify({ language, page: slug, releases, assets: paths.assets, demo: paths.demo }).replace(/</g, '\\u003c'),
    iconHref: asset('icon.png'),
    header: headerBar(t, language, paths, slug),
    body,
    footerSource: t.source,
  });
}
