# Planora AI for macOS

The **Planora AI** sidebar item opens study planning, the local study assistant,
and notice-to-task extraction. Task proposals and study-plan changes still
require review and confirmation. There is no cloud inference or Qwen fallback.

In **Settings > Planora AI**, priority mode defaults to Automatic. Planora checks
existing and new unfinished tasks while the main workspace is open. It applies
deadline, task type, effort and progress rules first, then assesses explicit
importance cues with the on-device model. Previously recorded manual overrides
are preserved, as are completed, archived and deleted tasks. In task details,
the **AI & Local Assessment** disclosure shows both inputs. Without the model
or verifiable evidence, only the local rules affect priority.

Planora 2.2 installs MiniCPM5 1B v7 hybrid. Planora 2.1 (build 48) still uses v5.
Choose v7 or v5, then download it or use **Import Folder** for offline
installation. The other version stays selectable. The current model remains
usable until the replacement passes every file check. Only one version is
kept installed.

Use the Planora menu bar item and choose **Ask AI** for a separate chat window.
Model downloads show live throughput and active range requests, with a
two-minute graph available from the chart button. The request count is not a
count of physical TCP connections.

Set the model download
connection limit in **Settings > Software Update > Downloads**. The default is
64 concurrent byte-range requests, with single-connection mode available. This
setting applies to the AI model and supported Planora software update packages.
Sparkle still verifies the signed feed and the original package before extraction.
A changed limit takes
effect when the next transfer starts or resumes; actual concurrency and speed
also depend on the network, the OS and the server.

Completed ranges survive pause, network errors and quitting. Downloads retry
temporary network failures, lowering concurrency if the connection repeatedly
resets. Downloads resume when the app reopens unless explicitly
paused or cancelled. Resume retains already downloaded ranges with any new
connection limit. Confirming cancellation discards the partial files for that
transfer without removing an installed model or app. Only a model whose files match the pinned sizes and SHA-256
hashes is installed. The model folder can still be imported offline.

Weights: [MiniCPM5 v7 hybrid model assets](https://github.com/zhangchengzezcz/planora/releases/tag/mini-minicpm5-v7-hybrid).
GitHub hosts the weights in numbered parts. Planora writes the parts to the
original byte offsets and verifies the unchanged full-file digest.
Model provenance and the Apache 2.0 license are published alongside the assets.

The v7 artifact still uses mlx-swift-lm 2.30.6, with a 6-bit transformer body
and 4-bit embeddings and output head. No training or quantization was performed
for the app integration. The app preserves explicit task review, resolves
relative deadlines from literal source text, and keeps chat history on device.
