; Installer for Windows (Inno Setup): iscc /DApp=FOLDER /DVersion=X.Y installer.iss. The program updates itself with it (Updater.cs): /SILENT /RELAUNCH=1.
; For the current user only: no administrator needed.
[Setup]
AppId={{6B0C2C7E-5B0E-4E0B-9B53-7B2F6E0C5D11}
AppName=SDRosetta
AppVersion={#Version}
VersionInfoVersion={#Version}
VersionInfoProductTextVersion={#Version}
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
Filename: "{app}\SDRosetta.exe"; Flags: nowait; Check: Relaunch
[Code]
function Relaunch: Boolean;
begin
  Result := ExpandConstant('{param:RELAUNCH|0}') = '1';
end;
// started by the program itself: it is still closing, at most half a minute
function InitializeSetup: Boolean;
var n: Integer;
begin
  n := 0;
  while Relaunch and CheckForMutexes('SDRosetta-running') and (n < 150) do begin Sleep(200); n := n + 1; end;
  Result := True;
end;
