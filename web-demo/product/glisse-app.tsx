import "glisse/styles.css";
import "./glisse-site.css";

import { useEffect, useRef, useState } from "react";
import { createRoot } from "react-dom/client";
import { Button, Glass, SegmentedControl, TabBar, Toolbar } from "glisse";
import { copy, featureOrder } from "./content.mjs";
import { evidence } from "./evidence.mjs";

type Language = "zh" | "en";

interface ReleaseAsset {
  version: string;
  filename: string;
  url: string;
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

const navIcons = {
  overview: (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M4 11 12 4l8 7v8a1 1 0 0 1-1 1h-5v-6h-4v6H5a1 1 0 0 1-1-1z" />
    </svg>
  ),
  ai: (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M12 3c0 5-4 9-9 9 5 0 9 4 9 9 0-5 4-9 9-9-5 0-9-4-9-9Z" />
    </svg>
  ),
  writing: (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <rect x="3" y="5" width="18" height="14" rx="3" />
      <path d="m10 9 5 3-5 3z" />
    </svg>
  ),
  download: (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M12 4v11m0 0-4-4m4 4 4-4M5 19h14" />
    </svg>
  ),
  themeDark: (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M20 15.5A8.5 8.5 0 0 1 8.5 4 8.5 8.5 0 1 0 20 15.5Z" />
    </svg>
  ),
  themeLight: (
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

function AmbientBackdrop({ dark }: { dark: boolean }) {
  const canvasRef = useRef<HTMLCanvasElement>(null);

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    const draw = () => {
      const dpr = Math.min(window.devicePixelRatio || 1, 2);
      const w = Math.max(320, window.innerWidth);
      const h = Math.max(480, window.innerHeight);
      canvas.width = Math.round(w * dpr);
      canvas.height = Math.round(h * dpr);
      const ctx = canvas.getContext("2d");
      if (!ctx) return;
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

      // Rich macOS Tahoe / iOS 26 multi-tone aurora base so Glisse glass visibly bends & splits light.
      const base = ctx.createLinearGradient(0, 0, w, h);
      if (dark) {
        base.addColorStop(0, "#081412");
        base.addColorStop(0.45, "#0d1f26");
        base.addColorStop(1, "#121528");
      } else {
        base.addColorStop(0, "#edf6f1");
        base.addColorStop(0.5, "#eef4fb");
        base.addColorStop(1, "#f7f2fb");
      }
      ctx.fillStyle = base;
      ctx.fillRect(0, 0, w, h);

      const blobs = dark
        ? [
            { x: w * 0.16, y: h * 0.14, r: Math.max(w, h) * 0.44, c0: "rgba(32, 168, 122, 0.44)", c1: "rgba(32, 168, 122, 0)" },
            { x: w * 0.84, y: h * 0.2, r: Math.max(w, h) * 0.42, c0: "rgba(56, 139, 253, 0.36)", c1: "rgba(56, 139, 253, 0)" },
            { x: w * 0.46, y: h * 0.62, r: Math.max(w, h) * 0.48, c0: "rgba(138, 108, 245, 0.28)", c1: "rgba(138, 108, 245, 0)" },
            { x: w * 0.82, y: h * 0.88, r: Math.max(w, h) * 0.38, c0: "rgba(45, 212, 191, 0.24)", c1: "rgba(45, 212, 191, 0)" },
          ]
        : [
            { x: w * 0.14, y: h * 0.12, r: Math.max(w, h) * 0.46, c0: "rgba(128, 218, 180, 0.42)", c1: "rgba(128, 218, 180, 0)" },
            { x: w * 0.86, y: h * 0.18, r: Math.max(w, h) * 0.44, c0: "rgba(130, 188, 255, 0.38)", c1: "rgba(130, 188, 255, 0)" },
            { x: w * 0.48, y: h * 0.58, r: Math.max(w, h) * 0.5, c0: "rgba(210, 186, 255, 0.3)", c1: "rgba(210, 186, 255, 0)" },
            { x: w * 0.84, y: h * 0.88, r: Math.max(w, h) * 0.4, c0: "rgba(162, 232, 200, 0.36)", c1: "rgba(162, 232, 200, 0)" },
          ];

      for (const b of blobs) {
        const g = ctx.createRadialGradient(b.x, b.y, 0, b.x, b.y, b.r);
        g.addColorStop(0, b.c0);
        g.addColorStop(1, b.c1);
        ctx.fillStyle = g;
        ctx.fillRect(0, 0, w, h);
      }

      // Subtle architectural grid lines to accentuate lens edge refraction behind sticky Toolbars/TabBars.
      ctx.strokeStyle = dark ? "rgba(255,255,255,0.035)" : "rgba(18, 46, 34, 0.035)";
      ctx.lineWidth = 1;
      for (let y = 72; y < h; y += 72) {
        ctx.beginPath();
        ctx.moveTo(0, y);
        ctx.lineTo(w, y);
        ctx.stroke();
      }
    };

    draw();
    window.addEventListener("resize", draw, { passive: true });
    return () => window.removeEventListener("resize", draw);
  }, [dark]);

  return <canvas ref={canvasRef} data-glisse-backdrop="" className="gl-backdrop-canvas" aria-hidden="true" />;
}

function PlanoraProductApp({ data }: { data: BootstrapData }) {
  const { language, page, releases, assets, demo } = data;
  const t = copy[language];
  const isOverview = page === "overview";

  const [dark, setDark] = useState<boolean>(() => {
    try {
      const saved = localStorage.getItem("planora_theme");
      if (saved === "dark") return true;
      if (saved === "light") return false;
    } catch {}
    return typeof window !== "undefined" && window.matchMedia?.("(prefers-color-scheme: dark)").matches;
  });

  const [chartTab, setChartTab] = useState<string>("capability");

  useEffect(() => {
    document.documentElement.dataset.theme = dark ? "dark" : "light";
    try {
      localStorage.setItem("planora_theme", dark ? "dark" : "light");
    } catch {}
  }, [dark]);

  const asset = (name: string) => `${assets}/media/${name}`;
  const homeUrl = `${assets}${language === "en" ? "/en/" : "/"}`;
  const otherLang: Language = language === "en" ? "zh" : "en";
  const otherUrl = isOverview
    ? `${assets}${language === "en" ? "/" : "/en/"}`
    : `${assets}${language === "en" ? "/features/" + page + "/" : "/en/features/" + page + "/"}`;
  const featureUrl = (slug: string) => `${assets}${language === "en" ? "/en/features/" : "/features/"}${slug}/`;

  const toolbarItems: any[] = [
    <Glass key="brand" style={{ borderRadius: 999, padding: "4px 12px" }}>
      <a className="gl-brand" href={homeUrl}>
        <img src={asset("icon.png")} width={22} height={22} alt="" />
        <span>Planora</span>
      </a>
    </Glass>,
    [
      { label: t.overview, href: homeUrl, pressed: isOverview },
      { label: t.explore, href: `${homeUrl}#features` },
      { label: t.aiNav, href: featureUrl("ai"), pressed: page === "ai" },
      { label: t.download, href: `${homeUrl}#download` },
    ].map((item) => ({ ...item })),
    "spacer",
    <div key="actions" style={{ display: "inline-flex", alignItems: "center", gap: 6 }}>
      <Button
        size="sm"
        icon={dark ? navIcons.themeLight : navIcons.themeDark}
        aria-label={language === "zh" ? "切换浅色/深色外观" : "Toggle light or dark appearance"}
        onClick={() => setDark((prev) => !prev)}
      />
      <Button
        size="sm"
        data-lang-switch={otherLang}
        onClick={() => go(otherUrl, otherLang)}
      >
        {t.langLink}
      </Button>
      <Button
        size="sm"
        variant="filled"
        onClick={() => go(`${homeUrl}#download`)}
      >
        {t.download}
      </Button>
    </div>,
  ];

  const mobileTabValue =
    page === "ai" ? "ai" : page === "writing-process" ? "writing" : "overview";

  const tabBarItems = [
    { value: "overview", label: t.overview, icon: navIcons.overview, href: homeUrl },
    { value: "ai", label: "AI", icon: navIcons.ai, href: featureUrl("ai") },
    { value: "writing", label: language === "zh" ? "写作" : "Writing", icon: navIcons.writing, href: featureUrl("writing-process") },
    { value: "download", label: t.download, icon: navIcons.download, href: `${homeUrl}#download` },
  ];

  const renderOverview = () => (
    <>
      <section className="gl-hero gl-shell" aria-labelledby="hero-title">
        <p className="gl-eyebrow">{t.heroEyebrow}</p>
        <h1 id="hero-title" dangerouslySetInnerHTML={{ __html: t.heroTitle }} />
        <p className="gl-lead">{t.heroSub}</p>
        <div className="gl-actions">
          <Button variant="filled" size="lg" onClick={() => go("#download")}>
            {t.download}
          </Button>
          <Button size="lg" onClick={() => go(demo)}>
            {t.demo} ↗
          </Button>
        </div>
        <figure className="gl-media-figure">
          <div className="gl-media-stage">
            <img
              data-glisse-backdrop=""
              src={asset("home-light.webp")}
              width={1120}
              height={747}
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
              <div className="gl-media-stage">
                <img
                  data-glisse-backdrop=""
                  src={asset("assistant-light.webp")}
                  width={1120}
                  height={747}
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
              <div className="gl-media-stage">
                <img
                  data-glisse-backdrop=""
                  src={asset("mac-ee.webp")}
                  width={1280}
                  height={859}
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
        <div className="gl-platforms">
          {(
            [
              ["mac", "macOS", t.mac, t.dlMac, "DMG"],
              ["windows", "Windows", t.windows, t.dlWindows, "EXE"],
              ["android", "Android", t.android, t.dlAndroid, "APK"],
            ] as const
          ).map(([key, title, req, label, fmt]) => {
            const rel = releases[key];
            return (
              <Glass key={key} variant="regular" className="gl-platform-card">
                <div>
                  <h3>{title}</h3>
                  <p>{req}</p>
                </div>
                {rel ? (
                  <>
                    <Button variant="filled" onClick={() => go(rel.url)}>
                      {label}
                    </Button>
                    <div className="gl-release-row">
                      <span>
                        {rel.version} · {fmt} · {(rel.bytes / 1e6).toFixed(1)} MB
                      </span>
                      <a className="gl-inline-link" href={rel.notes}>
                        {t.releases} ↗
                      </a>
                    </div>
                  </>
                ) : (
                  <Button disabled>{t.comingSoon}</Button>
                )}
              </Glass>
            );
          })}
          {(
            [
              ["iOS", t.ios, t.dlIos],
              ["iPadOS", t.ipados, t.dlIpados],
            ] as const
          ).map(([title, req, label]) => (
            <Glass key={title} variant="regular" className="gl-platform-card">
              <div>
                <h3>{title}</h3>
                <p>{req}</p>
              </div>
              <Button onClick={() => go(demo)}>{label}</Button>
              <div className="gl-release-row">
                <span>{t.appleNote}</span>
                <a className="gl-inline-link" href="https://github.com/zhangchengzezcz/planora">
                  {t.source} ↗
                </a>
              </div>
            </Glass>
          ))}
        </div>
      </section>
    </>
  );

  const renderDetail = (slug: string) => {
    const f = (t.features as Record<string, any>)[slug];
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
          {(f.video || f.image) && (
            <figure className="gl-media-figure">
              <div className="gl-media-stage">
                {f.video ? (
                  <video
                    data-glisse-backdrop=""
                    controls
                    playsInline
                    preload="metadata"
                    width={1280}
                    height={859}
                    poster={asset(f.poster)}
                    src={asset(f.video)}
                    aria-label={f.alt}
                  />
                ) : (
                  <img
                    data-glisse-backdrop=""
                    src={asset(f.image)}
                    width={1120}
                    height={747}
                    alt={f.alt}
                  />
                )}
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
    <>
      <AmbientBackdrop dark={dark} />
      <div className="gl-page">
        <div className="gl-top-bar gl-desktop-only">
          <Toolbar aria-label={t.nav} items={toolbarItems} />
        </div>
        <div className="gl-top-bar gl-mobile-only">
          <Toolbar
            aria-label={t.nav}
            items={[
              <Glass key="m-brand" style={{ borderRadius: 999, padding: "4px 12px" }}>
                <a className="gl-brand" href={homeUrl}>
                  <img src={asset("icon.png")} width={20} height={20} alt="" />
                  <span>Planora</span>
                </a>
              </Glass>,
              "spacer",
              <div key="m-actions" style={{ display: "inline-flex", alignItems: "center", gap: 6 }}>
                <Button
                  size="sm"
                  icon={dark ? navIcons.themeLight : navIcons.themeDark}
                  aria-label={language === "zh" ? "切换外观" : "Toggle theme"}
                  onClick={() => setDark((prev) => !prev)}
                />
                <Button size="sm" data-lang-switch={otherLang} onClick={() => go(otherUrl, otherLang)}>
                  {t.langLink}
                </Button>
              </div>,
            ]}
          />
        </div>
        <main id="main">{isOverview ? renderOverview() : renderDetail(page)}</main>
        <footer className="gl-shell gl-footer">
          <strong>Planora</strong>
          <div style={{ display: "flex", alignItems: "center", gap: 14 }}>
            <Button size="sm" data-lang-switch={otherLang} onClick={() => go(otherUrl, otherLang)}>
              {t.langLink}
            </Button>
            <Button
              size="sm"
              icon={dark ? navIcons.themeLight : navIcons.themeDark}
              aria-label={language === "zh" ? "切换外观" : "Toggle theme"}
              onClick={() => setDark((prev) => !prev)}
            />
            <a className="gl-inline-link" href="https://github.com/zhangchengzezcz/planora">
              {t.source} ↗
            </a>
          </div>
        </footer>
        <div className="gl-mobile-tabbar">
          <TabBar
            aria-label={t.nav}
            value={mobileTabValue}
            onValueChange={(next) => {
              const target = tabBarItems.find((i) => i.value === next);
              if (target) go(target.href);
            }}
            items={tabBarItems}
          />
        </div>
      </div>
    </>
  );
}

const el = document.getElementById("planora-bootstrap");
const root = document.getElementById("planora-root");
if (el && root) {
  const data = JSON.parse(el.textContent || "{}") as BootstrapData;
  createRoot(root).render(<PlanoraProductApp data={data} />);
}
