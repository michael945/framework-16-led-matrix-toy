# Framework 16 LED Matrix Controller (Rust for Windows)

**繁體中文** | [English](README.en.md)

[![Build Windows Executable](https://github.com/michael945/framework-16-led-matrix-toy/actions/workflows/build-windows.yml/badge.svg)](https://github.com/michael945/framework-16-led-matrix-toy/actions/workflows/build-windows.yml)

專為 **Framework Laptop 16 LED Matrix Input Modules** 打造的原生 **Rust Windows 控制應用程式**，提供雙面板同步控制、音訊頻譜／鏡像波形視覺化、即時硬體效能監控、暗色控制介面與低耗能系統匣常駐，並內建針對 Windows 11 **休眠／待機（Modern Standby S0ix）的自動恢復機制**。

> 本專案完整移植自原本的 Python 原型（[`led_controller_app.py`](led_controller_app.py)，仍保留於儲存庫中作為對照），編譯為**單一零相依 `.exe` 執行檔**，內嵌應用程式圖示與 Windows 版本資訊，不需安裝 Python 或任何外部 DLL，並完全相容既有的 [`matrix_config.json`](matrix_config.json) 設定檔。

---

## 目錄

- [功能亮點](#功能亮點)
- [顯示模式一覽](#顯示模式一覽)
- [休眠與待機自動恢復機制](#休眠與待機自動恢復機制)
- [系統架構與檔案結構](#系統架構與檔案結構)
- [快速開始（安裝、下載或自行建置）](#快速開始安裝下載或自行建置)
- [設定檔說明 (`matrix_config.json`)](#設定檔說明-matrix_configjson)
- [設定 Windows 開機自動啟動](#設定-windows-開機自動啟動)

---

## 功能亮點

- **單一原生執行檔（Zero Runtime Dependencies）**：
  - 使用 Rust + `eframe`/`egui` 0.37 + `tray-icon` 編譯為單一 Windows `.exe`，僅相依 Windows 內建系統 DLL；透過 `build.rs` 內嵌 [`assets/app.ico`](assets/app.ico) 與產品版本資訊，Release 版本無黑色終端機視窗。
- **雙面板獨立控制與即時模擬器**：
  - 自動偵測 Framework LED Matrix（USB VID `0x32AC` / PID `0x0020`），支援左右面板 COM 埠記憶、一鍵左右交換、單面板定位與 `L`/`R` 閃爍校正測試。
  - **一鍵左右交換**僅交換實體左右面板的 COM 埠對應並寫回設定檔，**不會**反轉預覽視窗的左右排列，方便直覺校正。
  - 未偵測到實體硬體時自動切換為雙 9×34 即時模擬器模式，支援「暫停面板預覽」以降低背景繪圖資源佔用。
- **Windows 原生 WASAPI Loopback 音訊擷取**：
  - 直接呼叫 Windows Core Audio API（不需 PortAudio／PyAudio），支援 `F32`/`I16`/`I32` 混音格式、立體聲左右聲道分離、Noise Gate 與自動增益控制（AGC）。
  - 透過 `IMMNotificationClient` 自動追蹤預設播放裝置切換（如插入耳機或切換藍牙喇叭），無須手動重新掃描。
- **低耗能原生硬體監控**：
  - 直接呼叫 `GetSystemTimes`、`GlobalMemoryStatusEx` 與 Windows PDH 英文計數器（`PdhAddEnglishCounterW`）即時取得 CPU、GPU（自動取所有 3D 引擎最大值，支援 iGPU 與 RX 7700S dGPU）、RAM 與磁碟使用率，**完全移除每 1.5 秒啟動 PowerShell 的效能開銷**。
- **單一執行個體協調與優雅關閉（IPC）**：
  - 透過 Windows 具名 Mutex 與 Event 確保同一時間只有一個執行個體控制 COM 埠；重複啟動時會自動將既有視窗帶至前景。
  - 支援 `--quit`／`--exit` 觸發優雅關閉（清空雙面板 LED、釋放 COM 埠、移除系統匣圖示），供安裝／升級與解除安裝程式使用。
- **低 CPU 系統匣常駐**：
  - 最小化主視窗時自動收至 Windows 系統匣；基於 `eframe`/`egui` 0.37 修正隱藏至系統匣時的高 CPU 佔用問題，並在結束時正確移除系統匣圖示。
  - 可從系統匣快速顯示控制面板、切換模式、調整亮度、重新掃描硬體／音訊裝置與交換左右面板。

---

## 顯示模式一覽

| 模式名稱 | 說明 | 可調參數 |
|---|---|---|
| **All On Mode** (`All On`) | 雙面板全亮（內建每 30 秒 Keep-Alive 防面板休眠） | 全域亮度 |
| **System Monitor** (`System Status`) | 左面板顯示 `C`（CPU）與 `G`（GPU），右面板顯示 `R`（RAM）與 `D`（Disk），具 30 FPS 液壓平滑動畫與防鏡像字元標頭 | 浮動峰值、全域亮度 |
| **Classic Spectrum** (`Vertical Spectrum`) | 9 頻段對數 FFT 即時頻譜分析儀，含高頻等響補償與重力落點峰值 | Noise Gate、AGC／手動增益、立體聲分離、浮動峰值、左右面板獨立水平／垂直翻轉 |
| **Mirror Wave** (`Horizontal Waveform`) | 水平對稱波形視覺化，支援由中心向外或由兩端向內延伸 | Noise Gate、AGC／手動增益、中心／邊緣鏡像對齊、立體聲分離 |
| **Stars** (`Twinkling Stars`) | 左右面板獨立演算的隨機閃爍星空動畫 | 星星密度（5% ~ 20%） |
| **All Off** (`Off`) | 熄滅雙面板（定期保活維持熄滅狀態） | — |

---

## 休眠與待機自動恢復機制

Framework Laptop 16 在 Windows 11 上預設採用 **Modern Standby (S0ix)**，傳統程式容易在待機喚醒後出現 COM 埠失效、面板停滯或音訊中斷。本專案實作**四層自動恢復防護**：

```mermaid
flowchart LR
    A["Windows 休眠 / Modern Standby"] --> B["休眠前：清空雙面板\n安全關閉 COM 埠與 WASAPI"]
    B --> C["系統喚醒\nPowerRegisterSuspendResumeNotification\n+ WM_POWERBROADCAST"]
    C --> D["等待 USB 重新列舉\n退避重試自動重連 0x32AC:0x0020"]
    D --> E["還原左右埠對應、全域亮度\n與先前運作模式"]
    E --> F["自動重建 WASAPI Loopback\n與 PDH 效能計數器"]
```

1. **休眠／待機前主動保護**：同時註冊 `PowerRegisterSuspendResumeNotification`（涵蓋 Modern Standby S0ix、S3 睡眠與 S4 休眠）與 `WM_POWERBROADCAST`，在進入休眠前主動清空雙面板並釋放 COM 埠與音訊串流，避免喚醒後留下殭屍 handle。
2. **喚醒後退避自動重連**：系統喚醒時等待 USB 集線器重新列舉，以多階段 backoff 自動重連左右面板，重連後立即重新套用埠位對應、全域亮度（`0x00`）與先前模式。
3. **USB 熱插拔與異常保底**：透過 `WM_DEVICECHANGE` 監聽 `GUID_DEVINTERFACE_COMPORT` 裝置抵達事件；若遇未通知的待機或 USB 重置，亦可由序列埠寫入失敗通報與系統時鐘跳躍（> 6 秒）自動觸發恢復。
4. **音訊與效能計數器自癒**：WASAPI 偵測到 `AUDCLNT_E_DEVICE_INVALIDATED`／預設裝置變更，或系統喚醒後，均會自動重建 Loopback 串流與 PDH 查詢。

---

## 系統架構與檔案結構

```text
.
├── Cargo.toml                            # Rust 專案與 Windows API 相依定義
├── build.rs                              # 內嵌 Windows 圖示與執行檔版本資訊
├── matrix_config.json                    # 預設設定檔（與 Python 版本 100% 相容）
├── led_controller_app.py                 # 原始 Python 實作（保留對照）
├── assets/
│   └── app.ico                           # 應用程式與安裝檔圖示
├── installer/
│   ├── framework-16-led-matrix.iss       # Inno Setup 6 安裝與完整移除腳本
│   └── build-installer.ps1               # 一鍵編譯 Release 並打包安裝檔
├── .github/workflows/build-windows.yml   # GitHub Actions 自動測試、建置與 v* Release 發佈
└── src/
    ├── main.rs                           # 程式進入點、參數解析與元件組裝
    ├── config.rs                         # AppConfig 與 matrix_config.json 序列化／路徑解析
    ├── instance.rs                       # 單一執行個體鎖定、喚起視窗與 --quit 優雅關閉 IPC
    ├── protocol.rs                       # 9x34 306-bit 封裝、0x00/0x06 指令與字元點陣
    ├── controller.rs                     # 序列埠控制、實體左右對應、閃爍測試與休眠釋放
    ├── power.rs                          # Windows 電源事件 (Modern Standby) 與 COM 熱插拔監聽
    ├── audio.rs                          # Windows 原生 WASAPI Loopback 與預設裝置追蹤
    ├── sysmon.rs                         # 原生 CPU/RAM/GPU/Disk 效能監控 (PDH)
    ├── engine.rs                         # 動畫與 DSP 引擎 (FFT/AGC) 及自動恢復協調器
    ├── gui.rs                            # 3 欄式暗色 egui 控制面板與即時模擬器
    └── tray.rs                           # Windows 系統匣圖示、選單與事件橋接
```

---

## 快速開始（安裝、下載或自行建置）

### 方式一：使用 Windows 11 / 10 安裝檔（推薦）

1. 前往本儲存庫的 **Releases** 或 **Actions** 分頁，下載 `Framework16LedMatrix-Setup-<version>-x64.exe`（Actions Artifact：`framework-16-led-matrix-installer-x64`；若需免安裝可攜版，請下載 `framework-16-led-matrix-windows-x64`）。
2. 執行安裝檔並依精靈指示安裝（支援 Windows 10 2004 / Build 19041 以上與 Windows 11 x64）：
   - 支援「為所有使用者安裝（Program Files）」或「僅為目前使用者安裝」。
   - 可勾選「Start automatically minimized in the system tray when Windows starts」（自動建立 `HKCU\...\Run` 項目並帶入 `--minimized`）。
   - **升級安裝**時會先透過 `--quit` 通知運作中的執行個體優雅關閉，再覆蓋檔案。
3. **完整移除（含自動關閉與 Registry 清理）**：
   - 前往 Windows **設定 → 應用程式 → 已安裝的應用程式**，點選 **Framework 16 LED Matrix Controller → 解除安裝**。
   - 移除程式會先以 `--quit` 通知運作中（包含隱藏於系統匣）的程式**優雅關閉**（清空雙面板 LED、釋放 COM 埠、移除系統匣圖示；若無回應則自動強制結束），接著完整刪除安裝目錄、開始功能表與桌面捷徑、`%APPDATA%\Framework 16 LED Matrix Controller`、`%LOCALAPPDATA%\Framework 16 LED Matrix Controller`、舊版啟動資料夾捷徑，以及所有相關 Registry 項目（`Uninstall`、`Run`、`StartupApproved\Run`、`App Paths`、`MuiCache`）。

### 方式二：在 Windows 上自行建置執行檔與安裝檔

環境需求：[Rust Toolchain](https://rustup.rs/)（`x86_64-pc-windows-msvc`）與 [Inno Setup 6](https://jrsoftware.org/isinfo.php)（`winget install JRSoftware.InnoSetup`）

```powershell
# 執行單元測試
cargo test

# 僅編譯 Release 單一執行檔（無黑色終端機視窗）
cargo build --release

# 一鍵編譯 Release 並打包成 Windows 安裝檔
.\installer\build-installer.ps1
```

- 執行檔輸出路徑：`target\release\framework-16-led-matrix.exe`
- 安裝檔輸出路徑：`target\installer\Framework16LedMatrix-Setup-<version>-x64.exe`

> 推送符合 `v*` 格式的 Git tag 時，GitHub Actions 會自動執行單元測試、建置 Windows Release `.exe` 與 Inno Setup 安裝檔，並發佈至 GitHub Release。

### 命令列參數

```powershell
# 正常啟動並顯示主視窗（若已有執行個體在背景執行，會直接喚起該視窗）
.\framework-16-led-matrix.exe

# 啟動時直接縮小至系統匣常駐
.\framework-16-led-matrix.exe --minimized
# 或
.\framework-16-led-matrix.exe --tray

# 優雅關閉正在運作中的執行個體（清空 LED、關閉 COM 埠、移除系統匣圖示）
.\framework-16-led-matrix.exe --quit
# 或
.\framework-16-led-matrix.exe --exit

# 除錯模式檢視詳細日誌
$env:RUST_LOG="info"
cargo run
```

### Linux 交叉編譯 Windows 版本

若已安裝 `rustup target add x86_64-pc-windows-gnu` 與 `gcc-mingw-w64-x86-64`：

```bash
cargo build --target x86_64-pc-windows-gnu --release
```

---

## 設定檔說明 (`matrix_config.json`)

程式會依以下順序自動決定設定檔路徑：

1. **可攜版／開發模式**：若當前工作目錄（cwd）或 `.exe` 同目錄已存在可寫入的 `matrix_config.json`，優先讀寫該檔案。
2. **Windows 安裝版**：自動儲存於 `%APPDATA%\Framework 16 LED Matrix Controller\matrix_config.json`（解除安裝時會一併完整清除）。
3. **其他後備位置**：退回 `.exe` 同目錄或當前工作目錄。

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

## 設定 Windows 開機自動啟動

- **使用安裝檔**：安裝時直接勾選「Start automatically minimized in the system tray when Windows starts」即可自動設定，移除程式時也會完整清除對應的 Registry 項目。
- **可攜版手動設定**：
  1. 按下 `Win + R`，輸入 `shell:startup` 並按 Enter 開啟「啟動」資料夾。
  2. 為 `framework-16-led-matrix.exe` 建立捷徑並移入該資料夾。
  3. 對捷徑按右鍵 → **內容** → 在「目標」路徑後方加上 `--minimized`：
     ```text
     "C:\Path\To\framework-16-led-matrix.exe" --minimized
     ```
  4. 下次開機時程式將自動於系統匣背景啟動，並在休眠／待機喚醒後自動恢復運作。
