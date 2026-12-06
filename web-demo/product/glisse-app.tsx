import "glisse/styles.css";
import "./glisse-site.css";

import { useEffect, useState } from "react";
import { createRoot } from "react-dom/client";
import { Button, Glass, SegmentedControl } from "glisse";
import { copy, featureOrder } from "./content.mjs";
import { detectPlatformKey } from "./device.mjs";
import { evidence } from "./evidence.mjs";

type Language = "zh" | "en";
type PlatformKey = "mac" | "windows" | "android" | "ios" | "ipados";

interface ReleaseAsset {
  version: string;
  filename: string;
  url: string;
  githubUrl?: string;
  bytes: number;
  checksum?: string;
  notes: string;
}

interface BootstrapData {
  language: Language;
  page: string;
  releases: {
    mac?: ReleaseAsset | null;
    windows?: ReleaseAsset | null;
    android?: ReleaseAsset | null;
  };
  assets: string;
  demo: string;
}

const iconPaths: Record<string, string> = {
  planning: "M4 6h16v14H4zM4 10h16M8 3v4M16 3v4M8 14l2.5 2.5L16 11",
  managebac: "M17 9a6 6 0 0 0-10-2L4 10m0 0V5m0 5h5m-2 5a6 6 0 0 0 10 2l3-3m0 0v5m0-5h-5",
  ai: "M12 3c0 5-4 9-9 9 5 0 9 4 9 9 0-5 4-9 9-9-5 0-9-4-9-9Z",
  "writing-process": "M4 6h16v12H4zM10 9l5 3-5 3z",
  platforms: "M3 5h13v10H3zM7 19h5M18 9h3v10h-3z",
};

const themeIcons = {
  dark: (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M20 15.5A8.5 8.5 0 0 1 8.5 4 8.5 8.5 0 1 0 20 15.5Z" />
    </svg>
  ),
  light: (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <circle cx="12" cy="12" r="4" />
      <path d="M12 3v2M12 19v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M3 12h2M19 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4" />
    </svg>
  ),
};

function persistLang(lang: Language) {
  try {
    localStorage.setItem("planora_lang", lang);
  } catch {}
  document.cookie = `planora_lang=${lang}; path=/; max-age=31536000; SameSite=Lax`;
}

function go(url: string, langSwitch?: Language) {
  if (langSwitch) persistLang(langSwitch);
  window.location.href = url;
}

const platformOrder: PlatformKey[] = ["mac", "windows", "android", "ios", "ipados"];

const mediaMeta: Record<string, { width: number; height: number; stageClass: string; figureClass?: string }> = {
  "home-light.webp": { width: 1106, height: 740, stageClass: "gl-stage-win" },
  "assistant-light.webp": { width: 1106, height: 740, stageClass: "gl-stage-win" },
  "mac-ee.webp": { width: 1278, height: 857, stageClass: "gl-stage-mac" },
  "mac-menu.webp": { width: 670, height: 720, stageClass: "gl-stage-popover", figureClass: "gl-figure-popover" },
  "rainy-day.webp": { width: 960, height: 600, stageClass: "gl-stage-win" },
  "rainy-night.webp": { width: 960, height: 600, stageClass: "gl-stage-win" },
};

function detectClientPlatform(): PlatformKey | null {
  if (typeof navigator === "undefined") return null;
  const uaDataPlatform = (navigator as Navigator & { userAgentData?: { platform?: string } }).userAgentData?.platform ?? "";
  return detectPlatformKey({
    userAgent: navigator.userAgent,
    platform: navigator.platform,
    maxTouchPoints: navigator.maxTouchPoints,
    uaDataPlatform,
  }) as PlatformKey | null;
}

function PlanoraProductApp({ data }: { data: BootstrapData }) {
  const { language, page, releases, assets, demo } = data;
  const t = copy[language];
  const isOverview = page === "overview";
  const [rainPreview, setRainPreview] = useState<"day" | "night">("day");

  const [dark, setDark] = useState<boolean>(() => {
    try {
      const saved = localStorage.getItem("planora_theme");
      if (saved === "dark") return true;
      if (saved === "light") return false;
    } catch {}
    return typeof window !== "undefined" && window.matchMedia?.("(prefers-color-scheme: dark)").matches;
  });

  const [chartTab, setChartTab] = useState<string>("capability");
  const [detectedPlatform] = useState<PlatformKey | null>(() => detectClientPlatform());

  useEffect(() => {
    document.documentElement.dataset.theme = dark ? "dark" : "light";
    try {
      localStorage.setItem("planora_theme", dark ? "dark" : "light");
    } catch {}
  }, [dark]);

  const asset = (name: string) => `${assets}/media/${name}?v=20261206-9`;
  const homeUrl = `${assets}${language === "en" ? "/en/" : "/"}`;
  const otherLang: Language = language === "en" ? "zh" : "en";
  const otherUrl = isOverview
    ? `${assets}${language === "en" ? "/" : "/en/"}`
    : `${assets}${language === "en" ? "/features/" + page + "/" : "/en/features/" + page + "/"}`;
  const featureUrl = (slug: string) => `${assets}${language === "en" ? "/en/features/" : "/features/"}${slug}/`;

  const navLinks = [
    { label: t.overview, href: homeUrl, active: isOverview },
    { label: t.explore, href: `${homeUrl}#features`, active: false },
    { label: t.aiNav, href: featureUrl("ai"), active: page === "ai" },
    { label: t.download, href: `${homeUrl}#download`, active: false },
  ];

  const platformInfo: Record<
    PlatformKey,
    { title: string; req: string; label: string; fmt?: string; releaseKey?: "mac" | "windows" | "android" }
  > = {
    mac: { title: "macOS", req: t.mac, label: t.dlMac, fmt: "DMG", releaseKey: "mac" },
    windows: { title: "Windows", req: t.windows, label: t.dlWindows, fmt: "EXE", releaseKey: "windows" },
    android: { title: "Android", req: t.android, label: t.dlAndroid, fmt: "APK", releaseKey: "android" },
    ios: { title: "iOS", req: t.ios, label: t.dlIos },
    ipados: { title: "iPadOS", req: t.ipados, label: t.dlIpados },
  };

  const getAlternateSources = (key: "mac" | "windows" | "android", rel: ReleaseAsset) => {
    const tagPrefix = key === "windows" ? `windows-v${rel.version}/` : key === "android" ? `android-v${rel.version}/` : `${rel.version}/`;
    const githubDirect = rel.githubUrl || `https://github.com/zhangchengzezcz/planora/releases/download/${tagPrefix}${rel.filename}`;
    const mirrorUrl = `https://planora-studytool.pages.dev/get/${tagPrefix}${rel.filename}`;
    const isCf = rel.url.startsWith("/get/");
    const sources = [
      isCf
        ? { label: language === "zh" ? "GitHub 官方直链" : "GitHub Direct", url: githubDirect }
        : { label: language === "zh" ? "Cloudflare 加速镜像" : "Cloudflare Mirror", url: mirrorUrl },
    ];
    if (key === "mac") {
      const onCfHost = typeof window !== "undefined" && (window.location.hostname.endsWith("pages.dev") || window.location.hostname.endsWith("de5.net"));
      sources.push({
        label: language === "zh" ? "macOS ZIP 兼容包" : "macOS ZIP",
        url: onCfHost ? "/download/mac" : `https://github.com/zhangchengzezcz/planora/releases/download/${rel.version}/Planora-${rel.version}-macOS.zip`,
      });
    }
    sources.push({ label: t.releases, url: rel.notes });
    return sources;
  };

  const heroPlatform = detectedPlatform ? platformInfo[detectedPlatform] : null;
  const heroRelease = heroPlatform?.releaseKey ? releases[heroPlatform.releaseKey] : null;
  const heroPrimaryLabel =
    heroPlatform && heroRelease
      ? `${heroPlatform.label} (${heroRelease.version})`
      : heroPlatform
      ? heroPlatform.label
      : t.download;
  const heroPrimaryAction = () => {
    if (heroRelease) go(heroRelease.url);
    else go("#download");
  };

  const featuredKey: PlatformKey = detectedPlatform ?? "mac";
  const featuredInfo = platformInfo[featuredKey];
  const featuredRel = featuredInfo.releaseKey ? releases[featuredInfo.releaseKey] : null;
  const otherPlatformKeys = platformOrder.filter((k) => k !== featuredKey);

  const renderOverview = () => (
    <>
      <section className="gl-hero gl-shell" aria-labelledby="hero-title">
        <p className="gl-eyebrow gl-hero-kicker">
          2.5.6 · macOS · Windows · Android · iOS · iPadOS
        </p>
        <h1 id="hero-title" dangerouslySetInnerHTML={{ __html: t.heroTitle }} />
        <p className="gl-lead">{t.heroSub}</p>
        <div className="gl-actions">
          <Button variant="filled" size="lg" onClick={heroPrimaryAction}>
            {heroPrimaryLabel}
          </Button>
          <Button size="lg" onClick={() => go(demo)}>
            {t.demo} ↗
          </Button>
        </div>
        <div className="gl-device-hint-wrap">
          <a className="gl-device-hint" href="#download">
            {heroPlatform
              ? language === "zh"
                ? `已自动识别设备：${heroPlatform.title} · 查看其他平台与备用下载源 ↓`
                : `Detected ${heroPlatform.title} · Other platforms & download sources ↓`
              : language === "zh"
              ? "选择适合你设备的安装包或备用下载源 ↓"
              : "Choose your platform or alternate download source ↓"}
          </a>
        </div>
        <figure className="gl-media-figure">
          <div className="gl-media-stage gl-stage-win" data-glisse-refraction="on">
            <img
              data-glisse-backdrop=""
              src={asset("home-light.webp")}
              width={1106}
              height={740}
              alt={t.heroAlt}
              fetchPriority="high"
            />
            <Glass variant="clear" className="gl-clear-badge">
              {t.heroCaption}
            </Glass>
          </div>
        </figure>
      </section>

      <section className="gl-shell gl-spotlight-intro" aria-label={t.overview}>
        <p className="gl-eyebrow">{t.spotlightEyebrow}</p>
        <h2>{t.spotlightTitle}</h2>
        <p className="gl-lead-sm">{t.spotlightSub}</p>
      </section>

      <section className="gl-shell gl-showcase-stack" aria-label="Featured Highlights">
        <Glass variant="regular" className="gl-showcase-card">
          <div className="gl-showcase-grid">
            <div className="gl-showcase-copy">
              <p className="gl-eyebrow">{t.aiSpotEyebrow}</p>
              <h2 dangerouslySetInnerHTML={{ __html: t.aiSpotTitle }} />
              <p>{t.aiSpotBody}</p>
              <Button onClick={() => go(featureUrl("ai"))}>{t.aiSpotLink} ›</Button>
            </div>
            <div className="gl-showcase-visual">
              <div className="gl-media-stage gl-stage-win" data-glisse-refraction="on">
                <img
                  data-glisse-backdrop=""
                  src={asset("assistant-light.webp")}
                  width={1106}
                  height={740}
                  loading="lazy"
                  alt={t.aiAlt}
                />
                <Glass variant="clear" className="gl-clear-badge">
                  MiniCPM5 1B · v10
                </Glass>
              </div>
            </div>
          </div>
        </Glass>

        <Glass variant="regular" className="gl-showcase-card">
          <div className="gl-showcase-grid">
            <div className="gl-showcase-copy">
              <p className="gl-eyebrow">{t.rainSpotEyebrow}</p>
              <h2 dangerouslySetInnerHTML={{ __html: t.rainSpotTitle }} />
              <p>{t.rainSpotBody}</p>
              <div style={{ marginTop: 14 }}>
                <SegmentedControl
                  aria-label={t.rainSpotEyebrow}
                  value={rainPreview}
                  onValueChange={(val) => setRainPreview(val as "day" | "night")}
                  items={[
                    { value: "day", label: t.rainSpotDayLabel },
                    { value: "night", label: t.rainSpotNightLabel },
                  ]}
                />
              </div>
            </div>
            <div className="gl-showcase-visual">
              <div className="gl-media-stage gl-stage-win" data-glisse-refraction="on">
                <img
                  data-glisse-backdrop=""
                  src={asset(rainPreview === "night" ? "rainy-night.webp" : "rainy-day.webp")}
                  width={960}
                  height={600}
                  loading="lazy"
                  alt={rainPreview === "night" ? t.rainSpotAltNight : t.rainSpotAltDay}
                />
                <Glass variant="clear" className="gl-clear-badge">
                  {rainPreview === "night" ? t.rainSpotNightLabel : t.rainSpotDayLabel}
                </Glass>
              </div>
            </div>
          </div>
        </Glass>

        <Glass variant="regular" className="gl-showcase-card">
          <div className="gl-showcase-grid reverse">
            <div className="gl-showcase-copy">
              <p className="gl-eyebrow">{t.eeSpotEyebrow}</p>
              <h2>{t.eeSpotTitle}</h2>
              <p>{t.eeSpotBody}</p>
              <Button onClick={() => go(featureUrl("writing-process"))}>
                {t.eeSpotLink} ›
              </Button>
            </div>
            <div className="gl-showcase-visual">
              <div className="gl-media-stage gl-stage-mac" data-glisse-refraction="on">
                <img
                  data-glisse-backdrop=""
                  src={asset("mac-ee.webp")}
                  width={1278}
                  height={857}
                  loading="lazy"
                  alt={t.eeAlt}
                />
                <Glass variant="clear" className="gl-clear-badge">
                  A4 Storyboard · H.265
                </Glass>
              </div>
            </div>
          </div>
        </Glass>
      </section>

      <section className="gl-shell gl-section" id="features" aria-labelledby="feature-title">
        <div className="gl-section-head">
          <div>
            <p className="gl-eyebrow">{t.gridEyebrow}</p>
            <h2 id="feature-title">{t.gridTitle}</h2>
          </div>
          <p>{t.gridSub}</p>
        </div>
        <div className="gl-topic-grid">
          {featureOrder.map((slug, idx) => {
            const f = (t.features as Record<string, any>)[slug];
            return (
              <Glass
                key={slug}
                variant="regular"
                interactive
                role="link"
                tabIndex={0}
                className="gl-topic-card"
                onClick={() => go(featureUrl(slug))}
                onKeyDown={(e) => {
                  if (e.key === "Enter" || e.key === " ") {
                    e.preventDefault();
                    go(featureUrl(slug));
                  }
                }}
              >
                <div>
                  <div className="gl-card-top">
                    <svg viewBox="0 0 24 24" className="gl-card-icon" aria-hidden="true">
                      <path d={iconPaths[slug]} />
                    </svg>
                    <span className="gl-card-index">0{idx + 1}</span>
                  </div>
                  <div className="gl-topic-body">
                    <p className="gl-eyebrow">{f.eyebrow}</p>
                    <h3>{f.name}</h3>
                    <p>{f.hook}</p>
                  </div>
                </div>
                <div className="gl-card-more">
                  <span>{t.learnMore}</span>
                  <span aria-hidden="true">›</span>
                </div>
              </Glass>
            );
          })}
        </div>
      </section>

      <section className="gl-shell gl-section" id="whats-new" aria-labelledby="whats-new-title">
        <div className="gl-section-head">
          <div>
            <p className="gl-eyebrow">{t.whatsNewEyebrow}</p>
            <h2 id="whats-new-title">{t.whatsNewTitle}</h2>
          </div>
          <p>{t.whatsNewSub}</p>
        </div>
        <Glass variant="regular" className="gl-whats-new-card">
          <dl>
            {t.whatsNewPlatforms.map(([name, summary]: string[]) => (
              <div key={name} className="gl-whats-new-row">
                <dt>{name}</dt>
                <dd>{summary}</dd>
              </div>
            ))}
          </dl>
        </Glass>
      </section>

      <section className="gl-shell gl-section" id="download" aria-labelledby="download-title">
        <div className="gl-install-head">
          <img src={asset("icon.png")} width={52} height={52} alt="" />
          <p className="gl-eyebrow">{t.getEyebrow}</p>
          <h2 id="download-title">{t.get}</h2>
          <p className="gl-lead-sm" style={{ marginInline: 0 }}>{t.getSub}</p>
          <div style={{ marginTop: 12 }}>
            <a className="gl-inline-link" href={demo}>
              {t.openDemo} ↗
            </a>
          </div>
        </div>

        <Glass variant="regular" className="gl-recommended-card">
          <div className="gl-recommended-main">
            <div>
              <p className="gl-eyebrow gl-rec-kicker">
                {detectedPlatform
                  ? language === "zh"
                    ? `已为你自动匹配 · ${featuredInfo.title}`
                    : `Recommended for your device · ${featuredInfo.title}`
                  : language === "zh"
                  ? `当前推荐 · ${featuredInfo.title}`
                  : `Featured · ${featuredInfo.title}`}
              </p>
              <h3>{featuredInfo.title}</h3>
              <p>{featuredInfo.req}</p>
              {featuredRel && (
                <p className="gl-rec-meta">
                  {featuredRel.version} · {featuredInfo.fmt} · {(featuredRel.bytes / 1e6).toFixed(1)} MB
                </p>
              )}
            </div>
            <div className="gl-recommended-actions">
              {featuredInfo.releaseKey ? (
                featuredRel ? (
                  <Button size="lg" variant="filled" onClick={() => go(featuredRel.url)}>
                    {featuredInfo.label}
                  </Button>
                ) : (
                  <Button size="lg" disabled>{t.comingSoon}</Button>
                )
              ) : (
                <Button size="lg" variant="filled" onClick={() => go(demo)}>
                  {featuredInfo.label}
                </Button>
              )}
            </div>
          </div>
          <div className="gl-alt-sources">
            <span className="gl-alt-label">
              {language === "zh" ? "其他下载来源：" : "Other sources:"}
            </span>
            {featuredInfo.releaseKey && featuredRel ? (
              getAlternateSources(featuredInfo.releaseKey, featuredRel).map((src) => (
                <Button key={src.label} size="sm" onClick={() => go(src.url)}>
                  {src.label} ↗
                </Button>
              ))
            ) : (
              <>
                <Button size="sm" onClick={() => go(demo)}>
                  {t.openDemo} ↗
                </Button>
                <Button size="sm" onClick={() => go("https://github.com/zhangchengzezcz/planora")}>
                  {t.source} ↗
                </Button>
              </>
            )}
          </div>
        </Glass>

        <p className="gl-other-platforms-title">
          {language === "zh" ? "其他平台与全部下载" : "Other platforms"}
        </p>

        <div className="gl-platforms">
          {otherPlatformKeys.map((pKey) => {
            const info = platformInfo[pKey];
            const rel = info.releaseKey ? releases[info.releaseKey] : null;
            if (info.releaseKey) {
              const alts = rel ? getAlternateSources(info.releaseKey, rel) : [];
              return (
                <Glass key={pKey} variant="regular" className="gl-platform-card">
                  <div>
                    <h3>{info.title}</h3>
                    <p>{info.req}</p>
                  </div>
                  {rel ? (
                    <>
                      <Button size="lg" variant="filled" onClick={() => go(rel.url)}>
                        {info.label}
                      </Button>
                      <div className="gl-release-row">
                        <span>
                          {rel.version} · {info.fmt} · {(rel.bytes / 1e6).toFixed(1)} MB
                        </span>
                      </div>
                      <div className="gl-card-sources">
                        {alts.map((src) => (
                          <a key={src.label} className="gl-inline-link" href={src.url}>
                            {src.label} ↗
                          </a>
                        ))}
                      </div>
                    </>
                  ) : (
                    <Button disabled>{t.comingSoon}</Button>
                  )}
                </Glass>
              );
            }
            return (
              <Glass key={pKey} variant="regular" className="gl-platform-card">
                <div>
                  <h3>{info.title}</h3>
                  <p>{info.req}</p>
                </div>
                <Button size="lg" onClick={() => go(demo)}>{info.label}</Button>
                <div className="gl-release-row">
                  <span>{t.appleNote}</span>
                  <a className="gl-inline-link" href="https://github.com/zhangchengzezcz/planora">
                    {t.source} ↗
                  </a>
                </div>
              </Glass>
            );
          })}
        </div>
      </section>
    </>
  );

  const renderDetail = (slug: string) => {
    const f = (t.features as Record<string, any>)[slug];
    const meta = f.image
      ? mediaMeta[f.image] ?? { width: 1106, height: 740, stageClass: "gl-stage-win" }
      : null;
    const nextSlug = featureOrder[(featureOrder.indexOf(slug) + 1) % featureOrder.length];
    const nextFeature = (t.features as Record<string, any>)[nextSlug];

    const barRows =
      chartTab === "capability"
        ? evidence.extraction.versions.map((ver, i) => ({
            label: ver,
            valueText: `${evidence.extraction.values[i]}/${evidence.extraction.total}`,
            percent: (100 * evidence.extraction.values[i]) / evidence.extraction.total,
          }))
        : t.epochs.map((epoch: string, i: number) => ({
            label: epoch,
            valueText: evidence.validation.values[i].toFixed(4),
            percent: (100 * evidence.validation.values[i]) / Math.max(0.8, ...evidence.validation.values),
          }));

    return (
      <>
        <section className="gl-shell gl-detail-hero" aria-labelledby="detail-title">
          <div style={{ marginBottom: 18 }}>
            <Button onClick={() => go(`${homeUrl}#features`)}>‹ {t.backOverview}</Button>
          </div>
          <p className="gl-eyebrow">{f.eyebrow}</p>
          <h1 id="detail-title">{f.title}</h1>
          <p className="gl-lead">{f.intro}</p>
          {f.image && (
            <figure className={`gl-media-figure${meta?.figureClass ? ` ${meta.figureClass}` : ""}`}>
              <div className={`gl-media-stage ${meta?.stageClass ?? ""}`} data-glisse-refraction="on">
                <img
                  data-glisse-backdrop=""
                  src={asset(f.image)}
                  width={meta?.width ?? 1106}
                  height={meta?.height ?? 740}
                  alt={f.alt}
                />
                <Glass variant="clear" className="gl-clear-badge">
                  {f.name}
                </Glass>
              </div>
            </figure>
          )}
        </section>

        <section className="gl-shell gl-section" style={{ paddingTop: 12 }}>
          <div className="gl-pillar-grid">
            {f.sections.map(([head, bodyCopy]: [string, string], idx: number) => (
              <Glass key={head} variant="regular" className="gl-pillar-card">
                <span className="gl-card-index">0{idx + 1}</span>
                <h2>{head}</h2>
                <p>{bodyCopy}</p>
              </Glass>
            ))}
          </div>
          <div className="gl-actions" style={{ marginTop: 32 }}>
            <Button variant="filled" size="lg" onClick={() => go(`${homeUrl}#download`)}>
              {t.download}
            </Button>
            <Button size="lg" onClick={() => go(demo)}>
              {t.openDemo} ↗
            </Button>
            <Button size="lg" onClick={() => go(featureUrl(nextSlug))}>
              {t.nextFeature}: {nextFeature.name} ›
            </Button>
          </div>
        </section>

        {f.includeModelCharts && (
          <section className="gl-shell gl-section" id="model" aria-labelledby="model-title">
            <div className="gl-section-head">
              <div>
                <p className="gl-eyebrow">MINICPM5 1B · V10</p>
                <h2 id="model-title">{t.compareHeading}</h2>
              </div>
              <p>{t.compareBody}</p>
            </div>
            <Glass variant="regular" className="gl-chart-card">
              <div className="gl-chart-header">
                <p className="gl-chip">{evidence.model}</p>
                <div data-glisse-refraction="on">
                  <SegmentedControl
                    aria-label={t.tabLabel}
                    value={chartTab}
                    onValueChange={setChartTab}
                    items={[
                      { value: "capability", label: t.compare },
                      { value: "training", label: t.training },
                    ]}
                  />
                </div>
              </div>
              <div className="gl-graph-intro">
                <h3>{chartTab === "capability" ? t.compareHeading : t.trainingHeading}</h3>
                <p>{chartTab === "capability" ? t.compareAxis : t.trainingAxis}</p>
              </div>
              <dl className="gl-bars">
                {barRows.map((row) => (
                  <div key={`${chartTab}-${row.label}`} className="gl-bar-row">
                    <dt>{row.label}</dt>
                    <dd>{row.valueText}</dd>
                    <div className="gl-bar-track">
                      <div className="gl-bar-fill" style={{ width: `${row.percent}%` }} />
                    </div>
                  </div>
                ))}
              </dl>
              <p className="gl-graph-note">
                {chartTab === "capability" ? t.compareBody : t.trainingBody}
              </p>
            </Glass>

            <div className="gl-model-bottom">
              <Glass variant="regular" className="gl-metric-card">
                <h3>{t.loadTitle}</h3>
                <p className="gl-speed-value">
                  {evidence.modelLoadSeconds.toFixed(2)} <span>{t.loadUnit}</span>
                </p>
                <p className="gl-fine">{t.loadNote}</p>
              </Glass>
              <Glass variant="regular" className="gl-metric-card">
                <p className="gl-fine">{t.limits}</p>
                <div style={{ marginTop: 14 }}>
                  <a className="gl-inline-link" href={evidence.modelRelease}>
                    {t.modelSource} ↗
                  </a>
                </div>
              </Glass>
            </div>
          </section>
        )}
      </>
    );
  };

  return (
    <div className="gl-page" data-glisse-refraction="off">
      <header className="gl-header-dock">
        <nav className="gl-nav" aria-label={t.nav}>
          <a className="gl-brand" href={homeUrl}>
            <img src={asset("icon.png")} width={22} height={22} alt="" />
            <span>Planora</span>
          </a>
          <div className="gl-nav-links">
            {navLinks.map((item) => (
              <a
                key={item.label}
                href={item.href}
                aria-current={item.active ? "page" : undefined}
              >
                {item.label}
              </a>
            ))}
          </div>
          <div className="gl-nav-end">
            <button
              type="button"
              className="gl-nav-btn gl-nav-icon"
              aria-label={language === "zh" ? "切换浅色/深色外观" : "Toggle light or dark appearance"}
              onClick={() => setDark((prev) => !prev)}
            >
              {dark ? themeIcons.light : themeIcons.dark}
            </button>
            <button
              type="button"
              className="gl-nav-btn"
              data-lang-switch={otherLang}
              onClick={() => go(otherUrl, otherLang)}
            >
              {t.langLink}
            </button>
            <a className="gl-nav-cta" href={`${homeUrl}#download`}>
              {t.download}
            </a>
          </div>
        </nav>
      </header>
      <main id="main">{isOverview ? renderOverview() : renderDetail(page)}</main>
      <footer className="gl-shell gl-footer">
        <strong>Planora</strong>
        <a className="gl-inline-link" href="https://github.com/zhangchengzezcz/planora">
          {t.source} ↗
        </a>
      </footer>
    </div>
  );
}

const el = document.getElementById("planora-bootstrap");
const root = document.getElementById("planora-root");
if (el && root) {
  const data = JSON.parse(el.textContent || "{}") as BootstrapData;
  createRoot(root).render(<PlanoraProductApp data={data} />);
}
