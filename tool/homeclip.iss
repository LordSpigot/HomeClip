; Version is passed by CI via /DAppVersion=...; the default must match pubspec.yaml.
#ifndef AppVersion
#define AppVersion "0.13.0"
#endif
; Target architecture, passed by CI via /DAppArch=x64 or /DAppArch=arm64.
; arm64 = native build for Windows on Arm (e.g. Surface Laptop 7th Edition
; with Snapdragon X). The x64 build also runs there, but emulated.
#ifndef AppArch
#define AppArch "x64"
#endif
#define AppName "HomeClip"
#define BuildOutput "..\generated\build\windows\" + AppArch + "\runner\Release"

[Setup]
AppId={{EEB10655-4E80-435B-8A97-56963F20AB2C}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=HomeClip
VersionInfoVersion={#AppVersion}
DefaultDirName={autopf}\HomeClip
DefaultGroupName=HomeClip
UninstallDisplayIcon={app}\homeclip.exe
SetupIconFile=..\branding\platform\windows\runner\resources\app_icon.ico
OutputDir=..
#if AppArch == "arm64"
OutputBaseFilename=HomeClip-Windows-Setup-v{#AppVersion}-arm64
#else
OutputBaseFilename=HomeClip-Windows-Setup-v{#AppVersion}
#endif
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
; Default: per-user install without admin rights (as before). The dialog lets
; the user choose "for all users", which also allows the firewall rule below.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
DisableProgramGroupPage=yes
#if AppArch == "arm64"
ArchitecturesAllowed=arm64
ArchitecturesInstallIn64BitMode=arm64
#else
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
#endif
; Updating while HomeClip runs: close it first so files can be replaced.
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "german"; MessagesFile: "compiler:Languages\German.isl"

[Tasks]
Name: "desktopicon"; Description: "Desktop-Symbol erstellen"; GroupDescription: "Zusätzliche Symbole:"; Flags: unchecked
Name: "firewall"; Description: "Windows-Firewall: HomeClip im privaten Heimnetz erlauben (Sync 45873 + Webserver)"; GroupDescription: "Netzwerk:"; Check: IsAdminInstallMode

[Files]
Source: "{#BuildOutput}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\HomeClip"; Filename: "{app}\homeclip.exe"
Name: "{autodesktop}\HomeClip"; Filename: "{app}\homeclip.exe"; Tasks: desktopicon

[Registry]
; "Mit Windows starten" (set by the app itself): remove it on uninstall.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "HomeClip"; Flags: uninsdeletevalue dontcreatekey

[Run]
; Only for "all users" installs (admin): a private-profile inbound rule, so
; other devices can reach HomeClip without the first-start firewall prompt.
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall delete rule name=""HomeClip"""; Flags: runhidden; Tasks: firewall
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall add rule name=""HomeClip"" dir=in action=allow program=""{app}\homeclip.exe"" protocol=TCP profile=private enable=yes"; Flags: runhidden; Tasks: firewall
Filename: "{app}\homeclip.exe"; Description: "HomeClip starten"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall delete rule name=""HomeClip"""; Flags: runhidden; RunOnceId: "HomeClipFirewall"; Check: IsAdminInstallMode
