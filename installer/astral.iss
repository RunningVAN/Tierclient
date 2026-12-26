; MUV — Windows 安装包（Inno Setup 6）
; 用法：
;   ISCC installer\astral.iss /DMyAppVersion=1.0.12-tc1.0 /DOutputDir=..\release_installer
; 输出：tierclient-{MyAppVersion}-windows-x64-setup.exe
;
; 注：文件名保留上游的 astral.iss（沿用原 CI 调用路径），内容已改写为 TierClient。

#ifndef MyAppVersion
  #define MyAppVersion "0.0.0"
#endif

#ifndef OutputDir
  #define OutputDir "..\release_installer"
#endif

#define MyAppName "TierClient"
#define MyAppDirName "TierClient"
#define MyAppPublisher "TierClient"
#define MyAppExeName "tierclient.exe"
#define BuildOutput "..\build\windows\x64\runner\Release"

[Setup]
AppId={{A1C3E5F7-2B4D-4A6C-8E0F-1D3B5A7C9E2F}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\{#MyAppDirName}
UninstallDisplayIcon={app}\{#MyAppExeName}
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
DisableProgramGroupPage=yes
PrivilegesRequired=admin
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes
OutputDir={#OutputDir}
OutputBaseFilename=tierclient-{#MyAppVersion}-windows-x64-setup

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#BuildOutput}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Flags: nowait postinstall skipifsilent
