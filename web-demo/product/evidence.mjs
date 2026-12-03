// Public aggregates only. Source: Planora v10 final handoff, 2026-11-29.
// Each extraction count is from the same 12-case, nine-field comparison.
// Validation loss is one training run, not a user-facing accuracy benchmark.
export const evidence = {
  model: 'MiniCPM5 1B · v10',
  date: '2026-11-29',
  modelLoadSeconds: 0.33,
  modelRelease: 'https://github.com/zhangchengzezcz/planora/releases/tag/mini-minicpm5-v10-hybrid',
  extraction: { versions: ['v5','v7','v8','v10'], values: [4,11,12,12], total: 12 },
  validation: { values: [0.7263,0.1592,0.1456,0.1530], best: 2 },
  cases: { train: '3,029', validation: '182', appChat: '8/8', appBench: '17/17' }
};
