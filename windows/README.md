# Planora for Windows (2.4.8)

The Windows 11 desktop app is built with **Flutter** and a native **Win32 runner**, delivering 1:1 UI, Liquid Glass visual effects, and functional parity with Planora for macOS.

## Install

Run [Planora-2.4.8-Windows-x64-Setup.exe](release/Planora-2.4.8-Windows-x64-Setup.exe).

- Per-user Inno Setup installer (`x64`), supporting `/VERYSILENT` unattended installation and clean uninstall while preserving `%LOCALAPPDATA%\Planora\Data`.
- System tray integration (`closeBehavior`: Ask / Minimize to Tray / Quit) and Windows Task Scheduler background reminders (with in-app fallback).

## Directory Layout

- `flutter_app/` — Flutter 3.50.1 desktop source (`lib/`), custom Liquid Glass GLSL shader (`shaders/liquid_glass.frag`), Win32 runner (`windows/runner/`), Inno Setup packaging (`packaging/`), and unit/widget tests (`test/`).
- `release/Planora-2.4.8-Windows-x64-Setup.exe` — Latest signed-layout release installer (`2.4.8+61`).
- `release/models/` — Dedicated Windows local AI quantized weights (`Planora-Mini-Win-v10-Q6_K.gguf` and `Planora-Mini-Win-v10-Q4_K_M.gguf` + `manifest.json`).
- `release/screenshots/` — Latest verified dark & light Windows 11 desktop screenshots.

## Features & Parity

- **macOS Interface Parity**: Slim custom title bar, far-left `[sidebar | +]` glass capsule, Liquid Glass floating toolbars & pills (`shaders/liquid_glass.frag`), Obsidian dark AI workspace, floating Account/Help popovers, Profile workspace, and the 8-tab macOS-style Settings dialog (`Ctrl+,`).
- **Windows 3-Vendor GPU Local AI**: Supports offline `llama-server.exe` inference with automatic GPU detection across **NVIDIA CUDA**, **AMD Vulkan/ROCm**, **Intel Vulkan/SYCL**, and **CPU** fallback, plus external OpenAI-compatible APIs (DeepSeek, GPT, etc.) encrypted via Windows DPAPI and 3-mode Web Search.
- **ManageBac Integration**: In-app sign-in and task sync powered by **Microsoft Edge WebView2 Runtime**, alongside full Planora JSON v9 backup import/export with automatic recovery snapshots.

## Build & Test

From a short Windows path (e.g. `C:\Pwv`) in PowerShell:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\flutter_app\packaging\build-windows.ps1 -InnoSetup "C:\path\to\ISCC.exe"
powershell -NoProfile -ExecutionPolicy Bypass -File .\flutter_app\packaging\smoke-windows.ps1 -Installer .\release\Planora-2.4.8-Windows-x64-Setup.exe
```
