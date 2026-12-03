const copy = {
  zh: {
    lang:'zh-Hans', features:'功能', download:'下载', demo:'打开交互演示', skip:'跳到正文',
    headline:'把这一周，\n安排得明明白白。', summary:'给 IB 和 IGCSE 学生的学习计划工具。把作业、课程和考试放在一起，先看今天该做什么。',
    today:'一天，从手上的事开始。', todayBody:'打开 Planora 就能看到今天的任务、临近截止的作业和本周进度。',
    todayAlt:'Planora Windows 首页，显示今日任务和学习进度',
    ee:'保留写论文的过程。', eeBody:'为 EE 设置截屏间隔，写完后选出关键画面，导出过程视频或 A4 故事板。',
    eeAlt:'Planora 的 EE 写作过程项目设置界面',
    sync:'不用切窗口，也知道接下来做什么。', syncBody:'在 Mac 菜单栏就能查看待办和截止日期。连接 ManageBac 后，打开任务还能看到老师的原文。',
    menuAlt:'Planora 的 Mac 菜单栏助手，显示任务和截止日期',
    get:'下载 Planora', mac:'Apple 芯片 · macOS 26 或更新', windows:'Windows 11 · x64',
    release:'发行说明', source:'源代码', dlMac:'下载 Mac 版', dlWindows:'下载 Windows 版',
  },
  en: {
    lang:'en', features:'Features', download:'Download', demo:'Try the interactive demo', skip:'Skip to content',
    headline:'See what’s next.\nMake time for it.', summary:'A planner for IB and IGCSE students. Keep assignments, classes and exams together, and see what needs your attention today.',
    today:'Start with what’s due.', todayBody:'Open Planora to see today’s tasks, upcoming deadlines and your progress this week.',
    todayAlt:'Planora for Windows showing today’s tasks and study progress',
    ee:'Keep a record of your writing.', eeBody:'Set a capture interval for your Extended Essay, then choose the moments you want to export as a video or an A4 storyboard.',
    eeAlt:'Planora’s Extended Essay writing project settings',
    sync:'Your next task, one click away.', syncBody:'See tasks and due dates in the Mac menu bar. Connect ManageBac to read the teacher’s original instructions in the app.',
    menuAlt:'The Planora Mac menu bar assistant showing tasks and deadlines',
    get:'Get Planora', mac:'Apple silicon · macOS 26 or later', windows:'Windows 11 · x64',
    release:'Release notes', source:'Source code', dlMac:'Download for Mac', dlWindows:'Download for Windows',
  },
};
export function render(language, releases, paths) {
  const t = copy[language];
  const asset = (name) => paths.assets + '/media/' + name;
  const locale = language === 'en' ? '/en/' : '/';
  const site = paths.site;
  const image = (name, alt, size, priority = false) =>
    `<img src="${asset(name)}" alt="${alt}" width="${size[0]}" height="${size[1]}" ${priority ? 'fetchpriority="high"' : 'loading="lazy"'}>`;
  const option = (platform, name, requirements, label, format) => {
    const a = releases[platform];
    return `<div class="platform"><h3>${name}</h3><p>${requirements}</p><a class="button" href="${a.url}">${label}</a><p class="meta">${a.version} · ${format} · ${(a.bytes/1e6).toFixed(1)} MB</p><a class="text" href="${a.notes}">${t.release} <span aria-hidden="true">↗</span></a></div>`;
  };
  return `<!doctype html>
<html lang="${t.lang}"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="theme-color" content="#fafaf8">
<title>Planora</title><meta name="description" content="${t.summary}">
<link rel="canonical" href="${site}${locale}"><link rel="alternate" hreflang="zh-Hans" href="${site}/"><link rel="alternate" hreflang="en" href="${site}/en/">
<meta property="og:title" content="Planora"><meta property="og:description" content="${t.summary}"><meta property="og:image" content="${site}/media/home-light.webp">
<link rel="icon" href="${asset('icon.png')}"><link rel="stylesheet" href="${paths.assets}/site.css"></head>
<body><a class="skip" href="#main">${t.skip}</a><header class="nav"><nav class="shell" aria-label="${t.features}">
<a class="wordmark" href="#main"><img src="${asset('icon.png')}" width="28" height="28" alt="">Planora</a><div class="navlinks"><a class="feature-link" href="#features">${t.features}</a><a href="${paths.assets}${language === 'en' ? '/' : '/en/'}" lang="${language === 'en' ? 'zh-Hans' : 'en'}">${language === 'en' ? '中文' : 'EN'}</a><a class="button small" href="#download">${t.download}</a></div></nav></header>
<main id="main"><section class="hero shell"><h1>${t.headline.split('\n').join('<br>')}</h1><p>${t.summary}</p><div class="actions"><a class="button" href="#download">${t.download}</a><a class="text" href="${paths.demo}">${t.demo} <span aria-hidden="true">↗</span></a></div>
<figure class="hero-image">${image('home-light.webp',t.todayAlt,[1120,747],true)}<figcaption>Planora for Windows</figcaption></figure></section>
<section class="features" id="features"><div class="shell quiet"><h2>${t.today}</h2><p>${t.todayBody}</p></div>
<article class="dark"><div class="shell pair"><div><h2>${t.ee}</h2><p>${t.eeBody}</p></div><video controls playsinline preload="none" width="1280" height="859" poster="${asset('mac-ee.webp')}" src="${asset('mac-ee-setup.mp4')}" aria-label="${t.eeAlt}"></video></div></article>
<article class="shell pair light"><div><h2>${t.sync}</h2><p>${t.syncBody}</p></div>${image('mac-menu.webp',t.menuAlt,[670,720])}</article></section>
<section class="download" id="download"><div class="shell"><img width="62" height="62" src="${asset('icon.png')}" alt=""><h2>${t.get}</h2><div class="platforms">${option('mac','macOS',t.mac,t.dlMac,'ZIP')}${option('windows','Windows',t.windows,t.dlWindows,'EXE')}</div></div></section></main>
<footer class="shell footer"><strong>Planora</strong><a href="https://github.com/zhangchengzezcz/planora">${t.source} <span aria-hidden="true">↗</span></a></footer></body></html>`;
}
