; Framework 16 LED Matrix Controller - Windows 11 Installer (Inno Setup 6)
; Features:
; - Modern Windows 11 installer (supports Per-Machine or Per-User installation)
; - Optional Windows startup entry (--minimized to system tray)
; - Graceful shutdown of running instance during upgrade AND uninstall
;   (blanks LED matrices, closes COM ports, removes system tray icon)
; - Complete removal of all files, AppData config/cache, shortcuts, and Registry entries

#ifndef MyAppVersion
  #define MyAppVersion "0.1.0"
#endif

#define MyAppName "Framework 16 LED Matrix Controller"
#define MyAppPublisher "michael945"
#define MyAppURL "https://github.com/michael945/framework-16-led-matrix-toy"
#define MyAppExeName "framework-16-led-matrix.exe"
#define MyAppRunRegName "Framework16LedMatrix"
#define MyAppMutex "Local\Framework16LedMatrixController_SingleInstance"

[Setup]
AppId={{8F4C2A6E-9D31-4B7A-A5E2-3C8F1D9B4E20}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
AppUpdatesURL={#MyAppURL}/releases
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
AllowNoIcons=yes
DisableProgramGroupPage=auto
PrivilegesRequired=admin
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.19041
OutputDir=..\target\installer
OutputBaseFilename=Framework16LedMatrix-Setup-{#MyAppVersion}-x64
SetupIconFile=..\assets\app.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName}
WizardStyle=modern
Compression=lzma2/ultra64
SolidCompression=yes
CloseApplications=yes
RestartApplications=no
ChangesEnvironment=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked
Name: "autostart"; Description: "Start automatically minimized in the system tray when Windows starts"; GroupDescription: "Startup:"

[Files]
Source: "..\target\release\{#MyAppExeName}"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{group}\{cm:UninstallProgram,{#MyAppName}}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Registry]
; Optional autostart in system tray on Windows login (removed on uninstall)
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "{#MyAppRunRegName}"; ValueData: """{app}\{#MyAppExeName}"" --minimized"; Flags: uninsdeletevalue; Tasks: autostart

; Register App Paths so Windows shell / Win+R can locate the executable (removed on uninstall)
Root: HKA; Subkey: "Software\Microsoft\Windows\CurrentVersion\App Paths\{#MyAppExeName}"; ValueType: string; ValueName: ""; ValueData: "{app}\{#MyAppExeName}"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Microsoft\Windows\CurrentVersion\App Paths\{#MyAppExeName}"; ValueType: string; ValueName: "Path"; ValueData: "{app}"; Flags: uninsdeletekey

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
; Remove user configuration (matrix_config.json) and eframe persistence data
Type: filesandordirs; Name: "{userappdata}\{#MyAppName}"
Type: filesandordirs; Name: "{localappdata}\{#MyAppName}"
; Remove any legacy Startup folder shortcut
Type: files; Name: "{userstartup}\{#MyAppName}.lnk"
; Ensure the installation directory itself is completely removed
Type: filesandordirs; Name: "{app}"

[Code]
function IsAppProcessRunning(): Boolean;
var
  ResultCode: Integer;
begin
  if CheckForMutexes('{#MyAppMutex}') then
  begin
    Result := True;
    Exit;
  end;

  Result := Exec(
    ExpandConstant('{cmd}'),
    '/C tasklist /FI "IMAGENAME eq {#MyAppExeName}" /NH | find /I "{#MyAppExeName}" >NUL',
    '', SW_HIDE, ewWaitUntilTerminated, ResultCode
  ) and (ResultCode = 0);
end;

procedure StopRunningApp(const ExePath: String);
var
  ResultCode: Integer;
  Retries: Integer;
begin
  if not IsAppProcessRunning() then
    Exit;

  // 1. Trigger graceful shutdown via `--quit` so the running app blanks LEDs,
  //    closes COM ports, and removes its Windows system tray icon cleanly.
  if (ExePath <> '') and FileExists(ExePath) then
  begin
    Exec(ExePath, '--quit', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  end;

  // Wait up to ~3 seconds for the process and file handles to exit completely
  Retries := 0;
  while IsAppProcessRunning() and (Retries < 20) do
  begin
    Sleep(150);
    Retries := Retries + 1;
  end;

  // 2. Fallback force-terminate if the process is unresponsive or an older build
  if IsAppProcessRunning() then
  begin
    Exec(
      ExpandConstant('{sys}\taskkill.exe'),
      '/F /T /IM {#MyAppExeName}',
      '', SW_HIDE, ewWaitUntilTerminated, ResultCode
    );
    Sleep(500);
  end;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  InstalledExe: String;
begin
  // Gracefully stop any running instance before upgrading/reinstalling
  InstalledExe := ExpandConstant('{app}\{#MyAppExeName}');
  if not FileExists(InstalledExe) then
  begin
    if not RegQueryStringValue(
      HKA,
      'Software\Microsoft\Windows\CurrentVersion\App Paths\{#MyAppExeName}',
      '',
      InstalledExe
    ) then
      InstalledExe := '';
  end;

  StopRunningApp(InstalledExe);
  Result := '';
end;

procedure CleanupRegistryResidue(const AppExePath: String);
var
  MuiCacheKey: String;
begin
  // Remove autostart Run entry and Windows 11 StartupApproved toggle state (HKCU)
  RegDeleteValue(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Run', '{#MyAppRunRegName}');
  RegDeleteValue(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run', '{#MyAppRunRegName}');

  // Remove per-user App Paths and any app-specific keys
  RegDeleteKeyIncludingSubkeys(HKCU, 'Software\Microsoft\Windows\CurrentVersion\App Paths\{#MyAppExeName}');
  RegDeleteKeyIncludingSubkeys(HKCU, 'Software\{#MyAppRunRegName}');

  // Clean Windows Explorer MuiCache entries for this executable
  MuiCacheKey := 'Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\MuiCache';
  if AppExePath <> '' then
  begin
    RegDeleteValue(HKCU, MuiCacheKey, AppExePath + '.FriendlyAppName');
    RegDeleteValue(HKCU, MuiCacheKey, AppExePath + '.ApplicationCompany');
  end;

  // Remove machine-wide entries if running with administrative privileges
  if IsAdmin then
  begin
    RegDeleteValue(HKLM, 'Software\Microsoft\Windows\CurrentVersion\Run', '{#MyAppRunRegName}');
    RegDeleteValue(HKLM, 'Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run', '{#MyAppRunRegName}');
    RegDeleteKeyIncludingSubkeys(HKLM, 'Software\Microsoft\Windows\CurrentVersion\App Paths\{#MyAppExeName}');
    RegDeleteKeyIncludingSubkeys(HKLM, 'Software\{#MyAppRunRegName}');
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  AppExePath: String;
begin
  AppExePath := ExpandConstant('{app}\{#MyAppExeName}');

  if CurUninstallStep = usUninstall then
  begin
    // Runs after the user confirms uninstall and before any files are deleted
    StopRunningApp(AppExePath);
  end
  else if CurUninstallStep = usPostUninstall then
  begin
    // Remove all remaining registry values/keys (Run, StartupApproved, App Paths, MuiCache)
    CleanupRegistryResidue(AppExePath);
  end;
end;
