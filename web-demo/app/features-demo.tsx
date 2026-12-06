"use client";

import {
  Activity,
  AppWindow,
  BookOpen,
  Camera,
  Check,
  CheckCircle2,
  Clock3,
  FileSpreadsheet,
  Keyboard,
  MousePointerClick,
  Pause,
  Play,
  Plus,
  Send,
  ShieldCheck,
  Sparkles,
  Table2,
  X,
} from "lucide-react";
import { useEffect, useRef, useState } from "react";
import type { DemoLocale } from "./planora-copy";

export interface DemoDraftTask {
  title: string;
  subject: string;
  deadlineOffset: number;
  notes: string;
}

interface ChatEntry {
  id: string;
  role: "user" | "assistant";
  text: string;
  table?: { headers: string[]; rows: string[][] };
  draft?: DemoDraftTask;
  added?: boolean;
}

function ltext(locale: DemoLocale, zh: string, en: string, ja: string) {
  if (locale === "en") return en;
  if (locale === "ja") return ja;
  return zh;
}

export function AiAssistantScreen({
  locale,
  taskCount,
  onAddDraftTask,
}: {
  locale: DemoLocale;
  taskCount: number;
  onAddDraftTask: (draft: DemoDraftTask) => void;
}) {
  const [model, setModel] = useState<"mini-v10" | "deepseek" | "gpt">("mini-v10");
  const [thinking, setThinking] = useState<"off" | "low" | "high">("low");
  const [input, setInput] = useState("");
  const msgCounterRef = useRef(1);
  const [messages, setMessages] = useState<ChatEntry[]>(() => [
    {
      id: "m-init-1",
      role: "user",
      text: ltext(
        locale,
        "帮我生成本周 IB/IGCSE 重点复习时间表，并优先安排即将截止的任务。",
        "Build a priority study table for my upcoming IB/IGCSE deadlines this week.",
        "今週の IB/IGCSE 優先復習テーブルを作成してください。",
      ),
    },
    {
      id: "m-init-2",
      role: "assistant",
      text: ltext(
        locale,
        "已结合当前任务紧急度与 ManageBac 截止时间生成结构化周计划，并整理了一条可直接确认添加的冲刺任务草案：",
        "Here is a structured weekly table ranked by urgency and ManageBac deadlines, plus a task draft ready to add:",
        "締切と緊急度に基づく今週の学習計画表と、追加可能なタスク案を作成しました：",
      ),
      table: {
        headers: [
          ltext(locale, "时段", "Day", "日程"),
          ltext(locale, "科目与任务", "Task", "タスク"),
          ltext(locale, "目标", "Focus", "目標"),
          ltext(locale, "时长", "Time", "時間"),
        ],
        rows: [
          [
            ltext(locale, "周二", "Tue", "火"),
            "Mathematics · Algebra Problem Set",
            ltext(locale, "二次函数压轴题", "Quadratics Q1–Q6", "二次関数演習"),
            "45m",
          ],
          [
            ltext(locale, "周三", "Wed", "水"),
            "English · Coursework Draft",
            ltext(locale, "论点段与引用核对", "Citations & Body §2", "本文・引用確認"),
            "50m",
          ],
          [
            ltext(locale, "周五", "Fri", "金"),
            "Physics · Lab & Data",
            ltext(locale, "误差棒与结论", "Error bars & Eval", "誤差分析"),
            "40m",
          ],
        ],
      },
      draft: {
        title: ltext(
          locale,
          "Physics 数据复核与误差棒定稿",
          "Physics Error-Bar & Data Final Check",
          "Physics 誤差分析・データ最終確認",
        ),
        subject: "Physics",
        deadlineOffset: 2,
        notes: ltext(
          locale,
          "按 Planora AI 周计划确认：补齐 3 组重复测量并导出 PDF。",
          "Created from Planora AI table: verify 3 repeat trials and export PDF.",
          "Planora AI 計画から追加：3回の再測定を確認してPDF化。",
        ),
      },
      added: false,
    },
  ]);

  function sendPrompt(raw?: string) {
    const prompt = (raw ?? input).trim();
    if (!prompt) return;
    if (!raw) setInput("");

    const modelName =
      model === "mini-v10"
        ? "Planora Mini v10"
        : model === "deepseek"
          ? "DeepSeek V4.1"
          : "GPT-4.1";

    const replyId = msgCounterRef.current++;
    const userId = msgCounterRef.current++;
    const reply: ChatEntry = {
      id: `a-${replyId}`,
      role: "assistant",
      text: ltext(
        locale,
        `[${modelName} · 思考 ${thinking.toUpperCase()}] 已扫描当前 ${taskCount} 项任务，为你拆解下一步可执行清单：`,
        `[${modelName} · Thinking ${thinking.toUpperCase()}] Scanned ${taskCount} active tasks — here is your actionable breakdown:`,
        `[${modelName} · 思考 ${thinking.toUpperCase()}] ${taskCount}件のタスクを分析し、次のステップを整理しました：`,
      ),
      table: {
        headers: [
          ltext(locale, "优先级", "Priority", "優先度"),
          ltext(locale, "行动项", "Action", "アクション"),
          ltext(locale, "预计", "Est.", "目安"),
        ],
        rows: [
          [
            ltext(locale, "高", "High", "高"),
            ltext(locale, "先完成明日前截止的计算练习", "Finish tomorrow's problem set first", "明日締切の問題集を完了"),
            "35m",
          ],
          [
            ltext(locale, "中", "Med", "中"),
            ltext(locale, "核对 ManageBac 老师原话中的引用要求", "Check literal citation rule in instructions", "先生の指示の引用形式を確認"),
            "20m",
          ],
        ],
      },
      draft: {
        title: prompt.slice(0, 36),
        subject: "Extended Essay",
        deadlineOffset: 4,
        notes: ltext(
          locale,
          `由 ${modelName} 助手生成：${prompt}`,
          `Drafted by ${modelName}: ${prompt}`,
          `${modelName} で生成：${prompt}`,
        ),
      },
      added: false,
    };

    setMessages((prev) => [
      ...prev,
      { id: `u-${userId}`, role: "user", text: prompt },
      reply,
    ]);
  }

  return (
    <div className="screen scroll-screen feature-demo-screen">
      <header className="feature-top-banner">
        <div className="feature-heading-copy">
          <span className="feature-eyebrow">
            <Sparkles size={14} /> Planora AI · v2.5.5
          </span>
          <h2>{ltext(locale, "智能学习助手", "Planora AI Assistant", "Planora AI アシスタント")}</h2>
          <p>
            {ltext(
              locale,
              "支持 Planora Mini v10 离线微调模型、单 API 切模型与结构化 Markdown 表格。",
              "Supports Planora Mini v10 offline checkpoint, multi-provider switching & Markdown tables.",
              "Planora Mini v10 ローカルモデルと Markdown 表の生成に対応。",
            )}
          </p>
        </div>
        <div className="ai-controls-bar">
          <div className="pill-row" role="group" aria-label="Model">
            {(
              [
                ["mini-v10", "Planora Mini v10"],
                ["deepseek", "DeepSeek V4.1"],
                ["gpt", "GPT-4.1"],
              ] as const
            ).map(([id, label]) => (
              <button
                key={id}
                type="button"
                className={model === id ? "selected" : ""}
                onClick={() => setModel(id)}
              >
                {label}
              </button>
            ))}
          </div>
          <div className="pill-row compact" role="group" aria-label="Thinking">
            {(["off", "low", "high"] as const).map((tier) => (
              <button
                key={tier}
                type="button"
                className={thinking === tier ? "selected" : ""}
                onClick={() => setThinking(tier)}
              >
                {ltext(locale, "思考", "Think", "思考")}: {tier.toUpperCase()}
              </button>
            ))}
          </div>
        </div>
      </header>

      <div className="ai-chat-feed">
        {messages.map((msg) => (
          <div key={msg.id} className={`ai-bubble ${msg.role}`}>
            <p>{msg.text}</p>
            {msg.table && (
              <div className="ai-table-wrap">
                <div className="ai-table-badge">
                  <Table2 size={13} />
                  <span>Markdown Table</span>
                </div>
                <table className="ai-markdown-table">
                  <thead>
                    <tr>
                      {msg.table.headers.map((h) => (
                        <th key={h}>{h}</th>
                      ))}
                    </tr>
                  </thead>
                  <tbody>
                    {msg.table.rows.map((row, idx) => (
                      <tr key={idx}>
                        {row.map((cell, ci) => (
                          <td key={ci}>{cell}</td>
                        ))}
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
            {msg.draft && (
              <div className="ai-draft-card">
                <div>
                  <strong>{msg.draft.title}</strong>
                  <small>
                    {msg.draft.subject} · +{msg.draft.deadlineOffset}d
                  </small>
                </div>
                <button
                  type="button"
                  disabled={msg.added}
                  onClick={() => {
                    onAddDraftTask(msg.draft!);
                    setMessages((prev) =>
                      prev.map((m) =>
                        m.id === msg.id ? { ...m, added: true } : m,
                      ),
                    );
                  }}
                >
                  {msg.added ? <Check size={14} /> : <Plus size={14} />}
                  {msg.added
                    ? ltext(locale, "已加入任务列表", "Added to Tasks", "追加済み")
                    : ltext(locale, "确认添加到任务", "Add to Tasks", "タスクに追加")}
                </button>
              </div>
            )}
          </div>
        ))}
      </div>

      <div className="ai-quick-chips">
        {[
          ltext(locale, "提取老师的引用要求", "Extract citation requirements", "先生の引用条件を抽出"),
          ltext(locale, "评估本周过载风险", "Check weekly overload risk", "今週の負荷をチェック"),
        ].map((chip) => (
          <button key={chip} type="button" onClick={() => sendPrompt(chip)}>
            {chip}
          </button>
        ))}
      </div>

      <form
        className="ai-composer-bar"
        onSubmit={(e) => {
          e.preventDefault();
          sendPrompt();
        }}
      >
        <input
          value={input}
          onChange={(e) => setInput(e.target.value)}
          placeholder={ltext(
            locale,
            "向 Planora AI 提问（支持日程表格与任务提取）…",
            "Ask Planora AI for study tables or task extraction…",
            "Planora AI に計画表やタスク抽出を依頼…",
          )}
        />
        <button type="submit" aria-label={ltext(locale, "发送", "Send", "送信")}>
          <Send size={16} />
        </button>
      </form>
    </div>
  );
}

const sampleAppUsage = [
  { name: "Microsoft Word", category: "Drafting", mins: 42, pct: 54, color: "#2e6ded" },
  { name: "Safari · Scholar", category: "Research", mins: 21, pct: 27, color: "#19a384" },
  { name: "Preview · PDF", category: "Literature", mins: 11, pct: 14, color: "#eb8c29" },
  { name: "Planora", category: "Milestones", mins: 4, pct: 5, color: "#8758d7" },
];

export function WritingProcessScreen({ locale }: { locale: DemoLocale }) {
  const [consented, setConsented] = useState(false);
  const [confirmOpen, setConfirmOpen] = useState(false);
  const [recording, setRecording] = useState(false);
  const [elapsedSec, setElapsedSec] = useState(4680);
  const [storyboardOpen, setStoryboardOpen] = useState(false);

  useEffect(() => {
    if (!recording) return;
    const timer = window.setInterval(() => setElapsedSec((s) => s + 1), 1000);
    return () => window.clearInterval(timer);
  }, [recording]);

  const hours = Math.floor(elapsedSec / 3600);
  const mins = Math.floor((elapsedSec % 3600) / 60);
  const secs = elapsedSec % 60;

  return (
    <div className="screen scroll-screen feature-demo-screen">
      <header className="feature-top-banner">
        <div className="feature-heading-copy">
          <span className="feature-eyebrow">
            <Camera size={14} /> EE Writing Process · 2.5.5
          </span>
          <h2>
            {ltext(
              locale,
              "EE 写作过程与故事板",
              "EE Writing Process & Storyboard",
              "EE 執筆プロセス & ストーリーボード",
            )}
          </h2>
          <p>
            {ltext(
              locale,
              "经授权开启后，自动记录前台应用使用时长、定时定格截图、键鼠统计并生成证明 PDF 故事板。",
              "With explicit consent, tracks foreground app usage time, periodic frames, and exports an authentic PDF storyboard.",
              "許可の上、アプリ使用時間・定期キャプチャを記録し証明用 PDF ストーリーボードを書き出します。",
            )}
          </p>
        </div>

        <div className="wp-header-actions">
          <button
            type="button"
            className={`glass-action ${recording ? "is-recording" : ""}`}
            onClick={() => {
              if (recording) {
                setRecording(false);
              } else if (!consented) {
                setConfirmOpen(true);
              } else {
                setRecording(true);
              }
            }}
          >
            {recording ? <Pause size={15} /> : <Play size={15} />}
            {recording
              ? ltext(locale, "暂停采集", "Pause Capture", "記録を一時停止")
              : ltext(locale, "开始 EE 采集", "Start Capture", "記録を開始")}
          </button>
          <button
            type="button"
            className="glass-action"
            onClick={() => setStoryboardOpen(true)}
          >
            <FileSpreadsheet size={15} />
            {ltext(locale, "预览故事板 PDF", "Preview Storyboard", "PDF プレビュー")}
          </button>
        </div>
      </header>

      {confirmOpen && (
        <section className="consent-prompt-card" role="dialog" aria-label="Consent">
          <div className="consent-icon">
            <ShieldCheck size={20} />
          </div>
          <div className="consent-copy">
            <strong>
              {ltext(
                locale,
                "授权开启「前台应用与时长读取」",
                "Allow Foreground App Usage & Active Time",
                "アプリ使用状況と作業時間の記録を許可",
              )}
            </strong>
            <p>
              {ltext(
                locale,
                "仅在本机统计 Word、浏览器、PDF 阅读器等学术应用使用时长及定时写作截图，绝不上传云端。是否确认开启？",
                "Records active foreground app durations (Word, browser, PDF reader) and writing frames locally only. Confirm to enable?",
                "Word やブラウザなどの作業時間をローカルのみで集計します。有効にしますか？",
              )}
            </p>
            <div className="consent-actions">
              <button
                type="button"
                className="primary-button"
                onClick={() => {
                  setConsented(true);
                  setConfirmOpen(false);
                  setRecording(true);
                }}
              >
                <CheckCircle2 size={15} />
                {ltext(locale, "确认授权并开始采集", "Approve & Start", "同意して開始")}
              </button>
              <button
                type="button"
                className="glass-action"
                onClick={() => setConfirmOpen(false)}
              >
                {ltext(locale, "暂不开启", "Not Now", "今はしない")}
              </button>
            </div>
          </div>
        </section>
      )}

      <div className="wp-metrics-grid">
        <article className="wp-metric-card">
          <Clock3 size={18} />
          <strong>
            {hours}h {String(mins).padStart(2, "0")}m
            {recording ? `:${String(secs).padStart(2, "0")}` : ""}
          </strong>
          <span>
            {ltext(locale, "活跃写作总时长", "Total Active Time", "合計作業時間")}
          </span>
        </article>
        <article className="wp-metric-card">
          <AppWindow size={18} />
          <strong>
            {consented || recording
              ? ltext(locale, "已授权读取 (4 应用)", "Authorized (4 Apps)", "許可済み (4アプリ)")
              : ltext(locale, "样本展示 · 待授权", "Sample · Opt-in", "サンプル・未許可")}
          </strong>
          <span>
            {ltext(locale, "前台应用使用", "Foreground App Usage", "アプリ使用記録")}
          </span>
        </article>
        <article className="wp-metric-card">
          <Keyboard size={18} />
          <strong>4,820</strong>
          <span>
            {ltext(locale, "键盘输入次数", "Keystrokes", "キー入力数")}
          </span>
        </article>
        <article className="wp-metric-card">
          <MousePointerClick size={18} />
          <strong>1,194</strong>
          <span>
            {ltext(locale, "鼠标操作次数", "Mouse Actions", "マウス操作数")}
          </span>
        </article>
      </div>

      <section className="wp-section-card">
        <div className="wp-section-head">
          <h3>
            <Activity size={17} />
            {ltext(
              locale,
              "前台应用使用与时间分布（故事板第 1 页摘要）",
              "App Usage & Active Time Breakdown (Storyboard Page 1)",
              "アプリ別使用時間（ストーリーボード 1ページ目）",
            )}
          </h3>
          <span className="wp-badge">
            <BookOpen size={13} /> Extended Essay · Urban Microgrids
          </span>
        </div>

        <div className="app-usage-list">
          {sampleAppUsage.map((app) => (
            <div className="app-usage-row" key={app.name}>
              <div className="app-usage-labels">
                <strong>{app.name}</strong>
                <span>
                  {app.mins} {ltext(locale, "分钟", "min", "分")} · {app.pct}%
                </span>
              </div>
              <div className="app-usage-track">
                <span
                  style={{
                    width: `${app.pct}%`,
                    background: app.color,
                  }}
                />
              </div>
            </div>
          ))}
        </div>
      </section>

      <section className="wp-section-card">
        <div className="wp-section-head">
          <h3>
            <Camera size={17} />
            {ltext(
              locale,
              "时间线定格画面 (已选 4 帧)",
              "Captured Timeline Frames (4 Selected)",
              "タイムラインフレーム (4枚選択)",
            )}
          </h3>
        </div>
        <div className="frame-strip">
          {[
            { time: "14:10", label: "Safari · Google Scholar" },
            { time: "14:28", label: "Preview · IEEE Microgrid PDF" },
            { time: "14:52", label: "Word · Literature Review §2" },
            { time: "15:16", label: "Word · Data Table & Citations" },
          ].map((frame) => (
            <div className="frame-thumb" key={frame.time}>
              <div className="frame-canvas">
                <span className="frame-time">{frame.time}</span>
                <div className="frame-wireframe" />
                <div className="frame-wireframe short" />
              </div>
              <small>{frame.label}</small>
            </div>
          ))}
        </div>
      </section>

      {storyboardOpen && (
        <div className="demo-notice-layer" role="dialog" aria-modal="true">
          <section className="storyboard-modal">
            <header>
              <strong>
                {ltext(
                  locale,
                  "EE 写作过程故事板 · 第 1 页预览",
                  "EE Storyboard PDF · Page 1 Preview",
                  "EE ストーリーボード PDF · 1ページ目",
                )}
              </strong>
              <button
                type="button"
                className="icon-button"
                onClick={() => setStoryboardOpen(false)}
                aria-label="Close"
              >
                <X size={16} />
              </button>
            </header>
            <div className="storyboard-sheet">
              <p className="storyboard-title">
                Extended Essay — Physics / Urban Microgrids
              </p>
              <p className="storyboard-meta">
                {ltext(
                  locale,
                  `总写作时长 ${hours}h ${mins}m · 键入 4,820 次 · 前台学术应用占比 95%`,
                  `Active Time ${hours}h ${mins}m · 4,820 Keystrokes · 95% Academic Apps`,
                  `作業時間 ${hours}h ${mins}m · キー入力 4,820 · 学術アプリ 95%`,
                )}
              </p>
              <div className="storyboard-bars">
                {sampleAppUsage.map((app) => (
                  <div key={app.name}>
                    <span>{app.name}</span>
                    <b>{app.mins}m ({app.pct}%)</b>
                  </div>
                ))}
              </div>
            </div>
          </section>
        </div>
      )}
    </div>
  );
}
