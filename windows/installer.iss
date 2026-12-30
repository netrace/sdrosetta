; Installer for Windows (Inno Setup): iscc /DApp=FOLDER /DVersion=X.Y installer.iss. For the current user only: no administrator needed.
[Setup]
AppId={{6B0C2C7E-5B0E-4E0B-9B53-7B2F6E0C5D11}
AppName=SDRosetta
AppVersion={#Version}
AppPublisher=IU2VTP
AppPublisherURL=https://github.com/netrace/sdrosetta
DefaultDirName={localappdata}\Programs\SDRosetta
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
OutputDir=..
OutputBaseFilename=SDRosetta-{#Version}-Windows
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
LicenseFile={#App}\Licences\SDRosetta (GPL 3).txt
SetupIconFile=SDRosetta\SDRosetta.ico
UninstallDisplayIcon={app}\SDRosetta.exe
CloseApplications=yes
[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "it"; MessagesFile: "compiler:Languages\Italian.isl"
[Tasks]
Name: "desktop"; Description: "{cm:CreateDesktopIcon}"; Flags: unchecked
[Files]
Source: "{#App}\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion
[Icons]
Name: "{autoprograms}\SDRosetta"; Filename: "{app}\SDRosetta.exe"
Name: "{autodesktop}\SDRosetta"; Filename: "{app}\SDRosetta.exe"; Tasks: desktop
[Run]
Filename: "{app}\SDRosetta.exe"; Description: "{cm:LaunchProgram,SDRosetta}"; Flags: nowait postinstall skipifsilent
