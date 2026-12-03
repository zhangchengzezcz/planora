export const copy = {
 zh: {
  lang:'zh-Hans', skip:'跳到正文', nav:'产品导航', overview:'概览', explore:'功能', ai:'Planora AI', download:'下载', demo:'体验网页版', langLink:'EN',
  hero:['看清这一周。','安排好下一步。'], heroSub:'为 IB 和 IGCSE 学生设计。把课程、作业、考试和写作放在一起，随时知道接下来要做什么。', heroAlt:'Planora Windows 首页，展示优先任务、学习进度和本周截止日期', heroCaption:'Planora for Windows · 今日任务',
  highlights:'下一个截止日期，到整周安排。', highlightsSub:'从首页看今天要做的事，打开课程找老师的原文。需要多想一步时，再交给 Planora AI 帮你梳理。',
  aiTitle:'认识你的课。\n帮你理清下一步。', aiSub:'带着任务和老师的要求一起问。Planora AI 能整理复习安排、从通知里提取任务草稿，也能在不引用任务时做普通对话。', aiAlt:'Planora AI 的真实 Windows 界面，以课程与复习主题生成对比表', aiCaption:'Planora AI · 示例对话，Windows 版',
  aiPoints:[['任务上下文','按需带入已保存的任务和说明，或切回不带任务的普通聊天。'],['任务草稿','把通知转换成可检查的标题、课程和截止时间。确认后才保存。'],['本机模型','Planora Mini 基于 MiniCPM5 1B。选择本机模型时，推理在设备上完成；联网检索和外部模型是可选功能。']],
  aiMore:'深入了解 Planora AI', trainMore:'查看训练过程',
  modelEyebrow:'PLANORA AI / 模型记录', modelTitle:'进步，画给你看。', modelLead:'两组数据，两件不同的事：一组看模型有没有学会识别任务类型，另一组看 v10 是怎么训练出来的。',
  compare:'能力对比', training:'训练曲线', tabLabel:'切换模型图表',
  compareHeading:'识别作业类型', compareAxis:'答对题数（共 12 题）', compareBody:'同一组九字段抽取题，从 4/12 到 12/12。v8 已达到这组题的上限，v10 保持了这一结果。',
  trainingHeading:'v10 验证损失', trainingAxis:'验证集损失 · 越低越好', trainingBody:'从基础模型的 0.7263 降至第 2 轮的 0.1456。第 3 轮回升，所以选了第 2 轮，不是最后一轮。',
  epochs:['训练前','第 1 轮','第 2 轮','第 3 轮'], trainCounts:['训练样本','验证样本','实机聊天用例通过','Swift 应用基准通过'],
  limits:'小样本专项评测，不代表通用准确率，也并非每项都变好。未见科目识别 v8 为 14/14，v10 为 13/14。',
  featureEyebrow:'深入了解', featureTitle:'大事小事，各有位置。', featureSub:'点开专题，看看它在实际学习里怎么用。',
  more:'深入了解', close:'关闭专题', source:'查看源代码', modelSource:'模型与许可', openDemo:'打开交互演示', releases:'发行说明', get:'下载 Planora', mac:'Apple 芯片 · macOS 26 或更新版本', windows:'Windows 11 · x64', dlMac:'下载 DMG', dlWindows:'下载 EXE',
  topics:{
   planning:{name:'任务与课表',title:'先看今天，再安排这一周。',blurb:'把优先事项、课程和截止日期放在同一处。',image:'home-light.webp',alt:'Planora 首页的重点与截止日期',parts:[['今天和本周','在首页看优先任务和进度，再切到今天或本周安排下一步。手动设定的优先级可以保留。'],['从任务回到课程','打开任务详情核对截止日期、课程和老师说明。不必在不同列表之间来回找。']]},
   sync:{name:'ManageBac',title:'老师的原文，跟着任务走。',blurb:'同步课程和任务，也能单独刷新一个任务的说明。',image:null,parts:[['保留老师的要求','连接学校账号后，可以把任务带回应用，并在详情查看老师的原始说明。正式记录以 ManageBac 为准。'],['在浏览器里放心试','网页演示用示例数据模拟同步，不连接学校账号。你在演示里的操作保存在当前浏览器。']]},
   ee:{name:'EE 写作过程',title:'留住论文一步步写出来的过程。',blurb:'定时记录、挑选关键画面，再导出故事板。',image:'mac-ee.webp',alt:'Planora 的 Mac 写作过程项目界面',parts:[['从一个写作项目开始','创建 EE 写作项目，设置截屏间隔，在写作时记录关键画面。'],['整理后再导出','挑选需要留下的截图，导出写作过程视频或 A4 故事板。2.5.1 的故事板可以用中文或英文导出。']]},
   assistant:{name:'Planora AI',title:'从一条通知，到一份可检查的计划。',blurb:'基于真实任务做复习安排，草稿由你确认。',image:'assistant-light.jpg',alt:'Planora AI 的示例复习对话',parts:[['从老师通知提取任务','把通知交给 AI，检查它提取的科目、要求和时间。缺少关键信息时，以老师提供的原文为准。'],['在设备上用 Planora Mini','本机模型在设备上处理推理。独立选择外部模型或启用联网搜索时，才使用对应的外部服务。']]},
   research:{name:'训练过程',title:'为什么最后选了第 2 轮？',blurb:'从基础模型出发，比较每轮表现在验证集上的变化。',image:null,parts:[['从同一个起点训练','v10 从原版 MiniCPM5 1B 做单阶段 LoRA 微调。训练集 3,029 条，验证集 182 条；在同一验证集上比较不同轮次。'],['保存验证损失最低的一轮','验证损失依次是 0.7263、0.1592、0.1456、0.1530。第 2 轮最低；第 3 轮虽更晚，分数没有继续改善。'],['回到真实 app 再验','本机评测覆盖带任务对话、老师说明是否存在、科目筛选和多轮追问。8/8 聊天用例通过；这不是对任意问题的正确率承诺。']]},
  }
 },
 en: {
  lang:'en', skip:'Skip to content', nav:'Product navigation', overview:'Overview', explore:'Features', ai:'Planora AI', download:'Download', demo:'Try the web demo', langLink:'中文',
  hero:['See your week.','Know what’s next.'], heroSub:'A planner for IB and IGCSE students. Keep classes, assignments, exams and writing projects in one place.', heroAlt:'Planora for Windows showing priorities, progress and deadlines', heroCaption:'Planora for Windows · Today',
  highlights:'From the next deadline to the whole week.', highlightsSub:'See today’s priorities, open a course to check the teacher’s instructions, and ask Planora AI to help when you need to plan a little further.',
  aiTitle:'Knows your classes.\nHelps you plan the next step.', aiSub:'Ask with the real assignment and your teacher’s instructions in view. Plan a revision session, draft tasks from a notice, or start a conversation without task context.', aiAlt:'Real Planora AI workspace on Windows with a sample revision comparison', aiCaption:'Planora AI · Sample conversation, Windows',
  aiPoints:[['Task context','Bring in saved tasks and instructions when needed, or switch to chat without task context.'],['Task drafts','Turn a notice into a title, course and deadline you can check. Nothing is saved until you confirm.'],['An on-device option','Planora Mini is based on MiniCPM5 1B. Inference stays on your device with the local model; web search and external models are optional.']],
  aiMore:'Explore Planora AI', trainMore:'See how it was trained',
  modelEyebrow:'PLANORA AI / MODEL NOTES', modelTitle:'Progress you can see.', modelLead:'Two measurements, two questions: how well did the model identify assignment types, and what changed as v10 was trained?',
  compare:'Capability', training:'Training', tabLabel:'Switch model charts',
  compareHeading:'Assignment-type recognition', compareAxis:'Correct cases out of 12', compareBody:'On the same nine-field extraction test, the model rose from 4/12 to 12/12. v8 reached the ceiling on this test; v10 retained that result.',
  trainingHeading:'v10 validation loss', trainingAxis:'Validation loss · lower is better', trainingBody:'From 0.7263 before training to 0.1456 at epoch 2. Loss rose at epoch 3, so epoch 2 was selected instead of the final checkpoint.',
  epochs:['Before training','Epoch 1','Epoch 2','Epoch 3'], trainCounts:['training examples','validation examples','app chat cases passed','Swift app cases passed'],
  limits:'These are small, targeted tests, not overall accuracy. Some results went down: unseen subject recognition was 14/14 for v8 and 13/14 for v10.',
  featureEyebrow:'TAKE A CLOSER LOOK', featureTitle:'A place for each part of school.', featureSub:'Open a topic to see how it works on an ordinary school day.',
  more:'Take a closer look', close:'Close topic', source:'Source code', modelSource:'Model and license', openDemo:'Open the interactive demo', releases:'Release notes', get:'Get Planora', mac:'Apple silicon · macOS 26 or later', windows:'Windows 11 · x64', dlMac:'Download DMG', dlWindows:'Download EXE',
  topics:{
   planning:{name:'Tasks and timetable',title:'Start with today. Then plan the week.',blurb:'Keep priorities, classes and deadlines together.',image:'home-light.webp',alt:'Priorities and deadlines on the Planora dashboard',parts:[['Today and this week','See priority work and progress on Home, then switch to today or this week to plan your next step. Manual priority choices stay in place.'],['From a task back to its class','Open task details to check the deadline, course and teacher instructions without searching separate lists.']]},
   sync:{name:'ManageBac',title:'The instructions stay with the task.',blurb:'Sync courses and tasks, then refresh a single set of instructions when needed.',image:null,parts:[['Keep the original instructions','Connect a school account to bring tasks into Planora and read the original instructions in task details. ManageBac remains the source for official records.'],['Try it without a school account','The web demo simulates sync with sample data. It never connects to a school account and keeps your changes in the current browser.']]},
   ee:{name:'EE Writing Process',title:'Keep a record of how the essay came together.',blurb:'Capture at intervals, choose key moments and export a storyboard.',image:'mac-ee.webp',alt:'The Writing Process workspace in Planora for Mac',parts:[['Start a writing project','Create an Extended Essay project and set a capture interval, then record key moments while you write.'],['Choose what to keep','Pick the frames you need and export a process video or an A4 storyboard. Version 2.5.1 supports Chinese and English storyboard exports.']]},
   assistant:{name:'Planora AI',title:'From a notice to a plan you can review.',blurb:'Work from real assignments. You confirm what gets saved.',image:'assistant-light.jpg',alt:'A sample revision conversation in Planora AI',parts:[['Extract a task from a notice','Ask for a draft, then review the course, requirements and deadline. When a detail is missing, use the original notice to verify it.'],['Use Planora Mini on your device','The local model runs inference on your device. External services are used when you separately choose an external model or opt into web search.']]},
   research:{name:'Training',title:'Why choose the second epoch?',blurb:'Start from the base model and compare each checkpoint on the same validation set.',image:null,parts:[['One starting point','v10 used a single-stage LoRA fine-tune from the original MiniCPM5 1B, with 3,029 training examples and 182 validation examples.'],['Choose the checkpoint that tested best','Validation loss was 0.7263, 0.1592, 0.1456 and 0.1530. The second epoch had the lowest value; the final epoch did not improve on it.'],['Check again inside the app','Local tests covered task context, missing or present instructions, subject filtering and follow-up questions. All eight chat tests passed; that does not measure accuracy on arbitrary questions.']]},
  }
 }
};
