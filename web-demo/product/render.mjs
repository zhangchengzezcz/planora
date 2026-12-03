import { copy } from './content.mjs';
import { evidence as e } from './evidence.mjs';

const marks = {
  planning:'<rect x="4" y="6" width="24" height="22" rx="4"/><path d="M4 12h24M11 4v5m10-5v5m-11 12 3 3 7-7"/>',
  sync:'<path d="M24 12a9 9 0 0 0-16-2L5 14m0 0V7m0 7h7m-4 6a9 9 0 0 0 16 2l3-4m0 0v7m0-7h-7"/>',
  ee:'<rect x="4" y="7" width="24" height="18" rx="4"/><path d="m13 12 7 4-7 4z"/>',
  assistant:'<path d="M16 4c0 7-5 12-12 12 7 0 12 5 12 12 0-7 5-12 12-12-7 0-12-5-12-12Z"/>',
};

function plot(values, maximum, best = -1) {
  const points = values.map((value,i)=>[77+i*182, 217-value/maximum*181]);
  const line = points.map(([x,y],i)=>(i?'L':'M')+x+' '+y.toFixed(2)).join(' ');
  const grid = [36, 96, 156, 217].map(y=>`<line class="plot-grid" x1="22" x2="678" y1="${y}" y2="${y}"/>`).join('');
  const circles = points.map(([x,y],i)=>`<circle class="point${i===best?' best':''}" cx="${x}" cy="${y.toFixed(2)}" r="${i===best?8:5.5}"/>`).join('');
  return `<svg class="plot" viewBox="0 0 700 244" width="700" height="244" aria-hidden="true">${grid}<path class="chart-line" d="${line}" pathLength="1"/>${circles}</svg>`;
}

export function render(language, releases, paths) {
  const t=copy[language];
  const locale=language==='en'?'/en/':'/';
  const site=paths.site;
  const asset=(name)=>paths.assets+'/media/'+name;
  const dims={'home-light.webp':[1120,747],'assistant-light.jpg':[1440,960],'mac-ee.webp':[1280,859]};
  const img=(name,alt,priority=false)=>{
    const [w,h]=dims[name];
    return `<img src="${asset(name)}" width="${w}" height="${h}" alt="${alt}" ${priority?'fetchpriority="high"':'loading="lazy"'}>`;
  };
  const arrow='<span aria-hidden="true">↗</span>';
  const plus='<span class="plus" aria-hidden="true">+</span>';
  const topicLink=(key,label,style='open-topic')=>`<a class="${style}" data-topic="${key}" href="#topic-${key}">${label} ${plus}</a>`;
  const card=(key,index)=>{
    const c=t.topics[key];
    return `<a class="topic-card" data-topic="${key}" href="#topic-${key}"><div class="card-top"><svg viewBox="0 0 32 32" width="34" height="34" class="card-icon" aria-hidden="true">${marks[key]}</svg><span class="card-index">0${index+1}</span></div><div class="card-body"><h3>${c.name}</h3><p>${c.blurb}</p></div><span class="card-more"><span>${t.more}</span>${plus}</span></a>`;
  };
  const captions=(labels,values)=>`<dl class="plot-caption">${labels.map((label,i)=>`<div><dt>${label}</dt><dd>${values[i]}</dd></div>`).join('')}</dl>`;
  const downloads=(key,name,requirements,label,fmt)=>{
    const a=releases[key];
    return `<div class="platform"><h3>${name}</h3><p>${requirements}</p><a class="button" href="${a.url}">${label}</a><div class="release-row"><span>${a.version} · ${fmt} · ${(a.bytes/1e6).toFixed(1)} MB</span><a class="inline-link" href="${a.notes}">${t.releases} ${arrow}</a></div></div>`;
  };
  const topicBodies=Object.entries(t.topics).map(([key,item])=>`<details class="topic-fallback" id="topic-${key}"><summary>${item.name}</summary><div class="topic-detail"><p class="eyebrow">${item.name}</p><h2 class="topic-title">${item.title}</h2><p class="topic-intro">${item.blurb}</p>${item.image?`<figure class="media-frame">${img(item.image,item.alt)}</figure>`:''}${key==='ee'?`<video controls playsinline preload="none" width="1280" height="859" poster="${asset('mac-ee.webp')}" src="${asset('mac-ee-setup.mp4')}" aria-label="${item.alt}"></video>`:''}<div class="topic-notes">${item.parts.map(([head,body])=>`<section><h3>${head}</h3><p>${body}</p></section>`).join('')}</div>${key==='research'?`<a class="inline-link" href="${e.modelRelease}">${t.modelSource} ${arrow}</a>`:key==='sync'||key==='planning'?`<a class="inline-link" href="${paths.demo}">${t.openDemo} ${arrow}</a>`:''}</div></details>`).join('');
  const metrics=[e.cases.train,e.cases.validation,e.cases.appChat,e.cases.appBench];
  return `<!doctype html>
<html lang="${t.lang}"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="theme-color" content="#ffffff">
<title>Planora</title><meta name="description" content="${t.heroSub}">
<link rel="canonical" href="${site}${locale}"><link rel="alternate" hreflang="zh-Hans" href="${site}/"><link rel="alternate" hreflang="en" href="${site}/en/">
<meta property="og:title" content="Planora"><meta property="og:description" content="${t.heroSub}"><meta property="og:image" content="${site}/media/home-light.webp">
<link rel="icon" href="${asset('icon.png')}"><link rel="stylesheet" href="${paths.assets}/site.css?v=20261203-2"><script src="${paths.assets}/site.js?v=20261203-2" defer></script></head>
<body><a class="skip" href="#main">${t.skip}</a><header class="mast"><nav class="shell nav" aria-label="${t.nav}">
<a class="wordmark" href="#main"><img src="${asset('icon.png')}" width="25" height="25" alt="">Planora</a>
<div class="sections"><a href="#main">${t.overview}</a><a href="#ai">${t.ai}</a><a href="#features">${t.explore}</a></div>
<div class="nav-end"><a href="${paths.assets}${language==='en'?'/':'/en/'}" lang="${language==='en'?'zh-Hans':'en'}">${t.langLink}</a><a class="button compact" href="#download">${t.download}</a></div></nav></header>
<main id="main">
<section class="hero shell" aria-labelledby="hero-title"><p class="eyebrow hero-label">PLANORA <span aria-hidden="true">/</span> IB · IGCSE</p><h1 id="hero-title">${t.hero.join('<br class="hero-break">')}</h1><p class="lead">${t.heroSub}</p>
<div class="actions"><a class="button" href="#download">${t.download}</a><a class="inline-link" href="${paths.demo}">${t.demo} ${arrow}</a></div>
<figure class="hero-figure"><div class="hero-media">${img('home-light.webp',t.heroAlt,true)}</div><figcaption>${t.heroCaption}</figcaption></figure></section>
<section class="shell section intro" aria-label="${t.overview}"><h2>${t.highlights}</h2><p>${t.highlightsSub}</p></section>
<section class="shell section ai" id="ai" aria-labelledby="ai-title"><div class="chapter"><span>01</span><p class="eyebrow">PLANORA AI</p></div>
<div class="section-head"><h2 id="ai-title">${t.aiTitle.replace('\n','<br>')}</h2><div><p>${t.aiSub}</p>${topicLink('assistant',t.aiMore)}</div></div>
<figure class="product-figure"><div class="ai-media">${img('assistant-light.jpg',t.aiAlt)}</div><figcaption>${t.aiCaption}</figcaption></figure>
<div class="ai-points">${t.aiPoints.map(([a,b])=>`<article><h3>${a}</h3><p>${b}</p></article>`).join('')}</div></section>
<section class="shell section model" id="model" aria-labelledby="model-title"><div class="chapter"><span>02</span><p class="eyebrow">${t.modelEyebrow}</p></div>
<div class="section-head"><h2 id="model-title">${t.modelTitle}</h2><div><p>${t.modelLead}</p>${topicLink('research',t.trainMore)}</div></div>
<div class="chart-area"><div class="chart-header"><div class="chip">${e.model}</div><div class="chart-switch" aria-label="${t.tabLabel}"><button type="button" data-chart="capability">${t.compare}</button><button type="button" data-chart="training">${t.training}</button></div></div>
<section class="chart" id="capability" data-plot><div class="graph-intro"><h3>${t.compareHeading}</h3><p>${t.compareAxis}</p></div>${plot(e.extraction.values,e.extraction.total)}${captions(e.extraction.versions,e.extraction.values.map(x=>x+'/'+e.extraction.total))}<p class="graph-note">${t.compareBody}</p></section>
<section class="chart" id="training" data-plot><div class="graph-intro"><h3>${t.trainingHeading}</h3><p>${t.trainingAxis}</p></div>${plot(e.validation.values,0.8,e.validation.best)}${captions(t.epochs,e.validation.values.map(x=>x.toFixed(4)))}<p class="graph-note">${t.trainingBody}</p></section>
</div>
<dl class="metrics">${metrics.map((v,i)=>`<div><dt>${t.trainCounts[i]}</dt><dd>${v}</dd></div>`).join('')}</dl>
<p class="fine">${t.limits} <a class="inline-link" href="${e.modelRelease}">${t.modelSource} ${arrow}</a></p></section>
<section class="shell section features" id="features" aria-labelledby="feature-title"><div class="chapter"><span>03</span><p class="eyebrow">${t.featureEyebrow}</p></div>
<div class="section-head"><h2 id="feature-title">${t.featureTitle}</h2><p>${t.featureSub}</p></div><div class="topic-grid">${['planning','sync','ee','assistant'].map(card).join('')}</div></section>
<div class="shell topic-fallbacks">${topicBodies}</div>
<section class="section download" id="download"><div class="shell install"><div><img src="${asset('icon.png')}" width="49" height="49" alt=""><h2>${t.get}</h2><a class="inline-link" href="${paths.demo}">${t.openDemo} ${arrow}</a></div><div class="platforms">${downloads('mac','macOS',t.mac,t.dlMac,'DMG')}${downloads('windows','Windows',t.windows,t.dlWindows,'EXE')}</div></div></section></main>
<footer class="shell footer"><strong>Planora</strong><a class="inline-link" href="https://github.com/zhangchengzezcz/planora">${t.source} ${arrow}</a></footer>
<dialog class="topic-dialog" id="topic-dialog" aria-labelledby="dialog-title"><button type="button" class="dialog-close" aria-label="${t.close}">×</button><div class="dialog-content"></div></dialog></body></html>`;
}
