# Framework 16 LED Matrix Controller (Rust for Windows)

[繁體中文](README.md) | **English**

[![Build Windows Executable](https://github.com/michael945/framework-16-led-matrix-toy/actions/workflows/build-windows.yml/badge.svg)](https://github.com/michael945/framework-16-led-matrix-toy/actions/workflows/build-windows.yml)

A native **Rust Windows controller** built specifically for the **Framework Laptop 16 LED Matrix Input Modules**. It provides synchronized dual-panel control, audio spectrum / mirror waveform visualization, real-time hardware performance monitoring, a dark-mode control panel, low-CPU system tray residency, and built-in **auto-recovery for Windows 11 Sleep / Modern Standby (S0ix)**.

> This project is a complete Rust port of the original Python prototype ([`led_controller_app.py`](led_controller_app.py), still kept in the repository for reference). It compiles into a **single zero-dependency `.exe`** with an embedded application icon and Windows version metadata—no Python installation or external DLLs required—and stays 100% compatible with the existing [`matrix_config.json`](matrix_config.json) schema.

---

## Table of Contents

- [Highlights](#highlights)
- [Display Modes](#display-modes)
- [Sleep & Standby Auto-Recovery](#sleep--standby-auto-recovery)
- [Architecture & Project Structure](#architecture--project-structure)
- [Quick Start (Install, Download, or Build)](#quick-start-install-download-or-build)
- [Configuration (`matrix_config.json`)](#configuration-matrix_configjson)
- [Launch on Windows Startup](#launch-on-windows-startup)

---

## Highlights

- **Single Native Executable (Zero Runtime Dependencies)**:
  - Built with Rust, `eframe`/`egui` 0.37, and `tray-icon` into a single Windows `.exe` linking only to built-in Windows system DLLs. [`build.rs`](build.rs) embeds [`assets/app.ico`](assets/app.ico) and product metadata, and Release builds launch without a console window.
- **Dual-Panel Control & Live Simulator**:
  - Automatically detects Framework LED Matrix modules (USB VID `0x32AC` / PID `0x0020`), remembers left/right COM port assignments, supports one-click panel swapping, single-panel identification, and `L`/`R` blink calibration.
  - **Swap Left/Right Panels** swaps only the physical left/right COM port mapping and persists it to disk **without** flipping the preview layout, keeping on-screen calibration intuitive.
  - Automatically falls back to a dual 9×34 live simulator when no hardware is attached, with a **Pause Preview** toggle to reduce background rendering overhead.
- **Native Windows WASAPI Loopback Audio Capture**:
  - Calls Windows Core Audio APIs directly (no PortAudio/PyAudio required), supporting `F32`/`I16`/`I32` mix formats, stereo L/R separation, noise gate, and automatic gain control (AGC).
  - Tracks default playback device changes automatically via `IMMNotificationClient` (e.g., plugging in headphones or switching to Bluetooth speakers) with no manual rescan needed.
- **Low-Overhead Native System Monitoring**:
  - Queries `GetSystemTimes`, `GlobalMemoryStatusEx`, and Windows PDH English counters (`PdhAddEnglishCounterW`) directly for real-time CPU, GPU (automatically taking the max across all 3D engines, supporting both iGPU and RX 7700S dGPU), RAM, and disk utilization—**completely eliminating the overhead of spawning PowerShell every 1.5 seconds**.
- **Single-Instance Coordination & Graceful Shutdown IPC**:
  - Uses named Windows mutexes and events so only one instance manages the COM ports at a time; launching a second instance brings the existing window to the foreground.
  - Supports `--quit` / `--exit` to gracefully shut down a running instance (blanks both LED panels, releases COM ports, and removes the tray icon) for upgrades and uninstalls.
- **Low-CPU System Tray Residency**:
  - Minimizing the main window hides it to the Windows system tray. Upgraded to `eframe`/`egui` 0.37 to eliminate high CPU usage while hidden in the tray, and cleanly removes the tray icon on exit.
  - Quickly show the control panel, switch modes, adjust brightness, rescan hardware/audio devices, or swap left/right panels directly from the tray menu.

---

## Display Modes

| Mode | Description | Configurable Parameters |
|---|---|---|
| **All On Mode** (`All On`) | Turns both panels fully on (with a 30s keep-alive to prevent panel sleep) | Global brightness |
| **System Monitor** (`System Status`) | Left panel shows `C` (CPU) and `G` (GPU); right panel shows `R` (RAM) and `D` (Disk) with 30 FPS smooth animation and non-mirrored glyph headers | Floating peaks, global brightness |
| **Classic Spectrum** (`Vertical Spectrum`) | 9-band logarithmic FFT real-time spectrum analyzer with high-frequency loudness compensation and falling peak indicators | Noise gate, AGC / manual gain, stereo separation, floating peaks, independent L/R horizontal & vertical flips |
| **Mirror Wave** (`Horizontal Waveform`) | Horizontally mirrored waveform visualization expanding from center or from edges | Noise gate, AGC / manual gain, center/edges mirror alignment, stereo separation |
| **Stars** (`Twinkling Stars`) | Independent random twinkling starfield animation on each panel | Star density (5% ~ 20%) |
| **All Off** (`Off`) | Turns both panels off (periodic keep-alive maintains the off state) | — |

---

## Sleep & Standby Auto-Recovery

Framework Laptop 16 uses **Modern Standby (S0ix)** by default on Windows 11, which often leaves traditional serial apps with dead COM handles, frozen panels, or broken audio after resume. This project implements a **four-layer auto-recovery pipeline**:

```mermaid
flowchart LR
    A["Windows Sleep / Modern Standby"] --> B["Pre-Sleep: Blank Both Panels\nSafely Close COM Ports & WASAPI"]
    B --> C["System Resume\nPowerRegisterSuspendResumeNotification\n+ WM_POWERBROADCAST"]
    C --> D["Wait for USB Re-enumeration\nBackoff Reconnect 0x32AC:0x0020"]
    D --> E["Restore L/R Port Mapping,\nGlobal Brightness & Previous Mode"]
    E --> F["Rebuild WASAPI Loopback\n& PDH Performance Counters"]
```

1. **Pre-Sleep Protection**: Registers both `PowerRegisterSuspendResumeNotification` (covering Modern Standby S0ix, S3 sleep, and S4 hibernate) and `WM_POWERBROADCAST` to actively blank both panels and release COM ports and audio streams before sleep, preventing stale handles on resume.
2. **Backoff Auto-Reconnect on Resume**: Waits for USB hub re-enumeration after wake and reconnects both panels using staged backoff, immediately restoring L/R port mapping, global brightness (`0x00`), and the previous operating mode.
3. **USB Hot-Plug & Fallback Triggers**: Listens for `WM_DEVICECHANGE` (`GUID_DEVINTERFACE_COMPORT`) arrival events. Even if a standby transition or USB reset is missed, serial write failure alerts and system clock jumps (> 6 seconds) automatically trigger recovery.
4. **Audio & PDH Self-Healing**: Automatically rebuilds the WASAPI Loopback stream and PDH queries upon `AUDCLNT_E_DEVICE_INVALIDATED`, default device changes, or system resume.

---

## Architecture & Project Structure

```text
.
├── Cargo.toml                            # Rust project and Windows API dependencies
├── build.rs                              # Embeds Windows icon and executable metadata
├── matrix_config.json                    # Default config (100% compatible with Python prototype)
├── led_controller_app.py                 # Original Python prototype (kept for reference)
├── assets/
│   └── app.ico                           # Application and installer icon
├── installer/
│   ├── framework-16-led-matrix.iss       # Inno Setup 6 installer and clean uninstall script
│   └── build-installer.ps1               # One-step Release build and installer packager
├── .github/workflows/build-windows.yml   # GitHub Actions CI: tests, builds & v* Releases
└── src/
    ├── main.rs                           # Entry point, CLI flags & component wiring
    ├── config.rs                         # AppConfig & matrix_config.json path/serialization
    ├── instance.rs                       # Single-instance mutex, window raise & --quit IPC
    ├── protocol.rs                       # 9x34 306-bit framing, 0x00/0x06 commands & glyphs
    ├── controller.rs                     # Serial control, physical L/R mapping & blink test
    ├── power.rs                          # Windows power events (Modern Standby) & COM hot-plug
    ├── audio.rs                          # Native WASAPI Loopback & default device tracking
    ├── sysmon.rs                         # Native CPU/RAM/GPU/Disk monitoring (PDH)
    ├── engine.rs                         # Animation/DSP engine (FFT/AGC) & recovery coordinator
    ├── gui.rs                            # 3-column dark egui control panel & live simulator
    └── tray.rs                           # Windows system tray icon, menu & event bridge
```

---

## Quick Start (Install, Download, or Build)

### Option 1: Windows 11 / 10 Installer (Recommended)

1. Open the repository's **Releases** or **Actions** tab and download `Framework16LedMatrix-Setup-<version>-x64.exe` (Actions artifact: `framework-16-led-matrix-installer-x64`; for the portable binary, download `framework-16-led-matrix-windows-x64`).
2. Run the installer and follow the wizard (supports Windows 10 2004 / Build 19041+ and Windows 11 x64):
   - Supports both per-machine (`Program Files`) and per-user installation.
   - Optional checkbox to **Start automatically minimized in the system tray when Windows starts** (adds an `HKCU\...\Run` entry with `--minimized`).
   - **Upgrades** automatically signal any running instance via `--quit` to shut down gracefully before replacing files.
3. **Clean Uninstall (Graceful Shutdown + Full Registry Cleanup)**:
   - Open Windows **Settings → Apps → Installed apps**, find **Framework 16 LED Matrix Controller**, and click **Uninstall**.
   - The uninstaller first invokes `--quit` so a running (or tray-hidden) instance **shuts down gracefully** (blanks both LED panels, closes COM ports, and removes the tray icon; force-kills only if unresponsive). It then removes the installation directory, Start Menu and desktop shortcuts, `%APPDATA%\Framework 16 LED Matrix Controller`, `%LOCALAPPDATA%\Framework 16 LED Matrix Controller`, any legacy Startup folder shortcut, and related Registry entries (`Uninstall`, `Run`, `StartupApproved\Run`, `App Paths`, `MuiCache`).

### Option 2: Build from Source on Windows

Requirements: [Rust Toolchain](https://rustup.rs/) (`x86_64-pc-windows-msvc`) and [Inno Setup 6](https://jrsoftware.org/isinfo.php) (`winget install JRSoftware.InnoSetup`)

```powershell
# Run unit tests
cargo test

# Build Release single executable (no console window)
cargo build --release

# Build Release binary and package the Windows installer
.\installer\build-installer.ps1
```

- Executable output: `target\release\framework-16-led-matrix.exe`
- Installer output: `target\installer\Framework16LedMatrix-Setup-<version>-x64.exe`

> Pushing a `v*` Git tag triggers GitHub Actions to run tests, build the Windows Release `.exe` and Inno Setup installer, and automatically publish a GitHub Release.

### Command-Line Flags

```powershell
# Normal launch (if already running in the background, brings the existing window forward)
.\framework-16-led-matrix.exe

# Start minimized directly to the system tray
.\framework-16-led-matrix.exe --minimized
# or
.\framework-16-led-matrix.exe --tray

# Gracefully shut down a running instance (blanks LEDs, closes COM ports, removes tray icon)
.\framework-16-led-matrix.exe --quit
# or
.\framework-16-led-matrix.exe --exit

# Run with verbose logging
$env:RUST_LOG="info"
cargo run
```

### Cross-Compiling from Linux

With `rustup target add x86_64-pc-windows-gnu` and `gcc-mingw-w64-x86-64` installed:

```bash
cargo build --target x86_64-pc-windows-gnu --release
```

---

## Configuration (`matrix_config.json`)

The configuration file path is resolved in the following order:

1. **Portable / Dev Mode**: If a writable `matrix_config.json` already exists in the current working directory (`cwd`) or beside the `.exe`, it is used directly.
2. **Windows Installed Mode**: Saved under `%APPDATA%\Framework 16 LED Matrix Controller\matrix_config.json` (automatically removed during uninstall).
3. **Fallback**: Beside the executable or in `cwd`.

```json
{
    "left_port": "COM5",
    "right_port": "COM3",
    "mode": "Vertical Spectrum",
    "brightness": 127,
    "star_density": 0.1,
    "noise_gate": 0.05,
    "manual_waveform_gain": 1.0,
    "auto_gain_enabled": true,
    "waveform_mirror_type": "Center",
    "left_flip_v": false,
    "left_flip_h": true,
    "right_flip_v": false,
    "right_flip_h": false,
    "stereo_separation": true,
    "show_spectrum_peaks": false,
    "preview_paused": true
}
```

---

## Launch on Windows Startup

- **Using the Installer**: Check **Start automatically minimized in the system tray when Windows starts** during setup. The corresponding Registry entry is cleanly removed on uninstall.
- **Manual Setup (Portable Binary)**:
  1. Press `Win + R`, enter `shell:startup`, and press Enter to open the Startup folder.
  2. Create a shortcut to `framework-16-led-matrix.exe` inside that folder.
  3. Right-click the shortcut → **Properties** → append `--minimized` to the **Target** field:
     ```text
     "C:\Path\To\framework-16-led-matrix.exe" --minimized
     ```
  4. On next sign-in, the app will start hidden in the system tray and automatically recover after sleep/standby.
