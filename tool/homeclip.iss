; Version is passed by CI via /DAppVersion=...; the default must match pubspec.yaml.
#ifndef AppVersion
#define AppVersion "0.6.0"
#endif
#define AppName "HomeClip"
#define BuildOutput "..\generated\build\windows\x64\runner\Release"

[Setup]
AppId={{EEB10655-4E80-435B-8A97-56963F20AB2C}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=HomeClip
DefaultDirName={autopf}\HomeClip
DefaultGroupName=HomeClip
UninstallDisplayIcon={app}\homeclip.exe
SetupIconFile=..\branding\platform\windows\runner\resources\app_icon.ico
OutputDir=..
OutputBaseFilename=HomeClip-Windows-Setup-v{#AppVersion}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=lowest
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

[Files]
Source: "{#BuildOutput}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\HomeClip"; Filename: "{app}\homeclip.exe"
Name: "{autodesktop}\HomeClip"; Filename: "{app}\homeclip.exe"; Tasks: desktopicon

[Tasks]
Name: "desktopicon"; Description: "Desktop-Symbol erstellen"; GroupDescription: "Zusätzliche Symbole:"; Flags: unchecked

[Run]
Filename: "{app}\homeclip.exe"; Description: "HomeClip starten"; Flags: nowait postinstall skipifsilent
