; Built by .github/workflows/release.yml with /DAppVersion=1.0.N
[Setup]
AppId={{6F1B7C52-3E0A-4C8B-9C55-2B9C6D2E7A11}
AppName=Flawless
AppVersion={#AppVersion}
AppPublisher=appdam
DefaultDirName={localappdata}\Programs\Flawless
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\build\installer
OutputBaseFilename=Flawless-Setup
SetupIconFile=runner\resources\app_icon.ico
UninstallDisplayIcon={app}\flawless.exe
CloseApplications=yes
Compression=lzma2
SolidCompression=yes

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{autoprograms}\Flawless"; Filename: "{app}\flawless.exe"
Name: "{autodesktop}\Flawless"; Filename: "{app}\flawless.exe"

[Run]
Filename: "{app}\flawless.exe"; Flags: nowait postinstall
