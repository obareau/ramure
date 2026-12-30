; Lancé par fabrique.py, qui donne Version. S'installe pour l'utilisateur seul : aucun droit d'administrateur.
; Les cartes, les modèles et les brouillons ne sont jamais touchés, même à la désinstallation.
#ifndef Version
  #error Passe par fabrique.py
#endif

[Setup]
AppId=io.github.obareau.ramure
AppName=Ramure
AppVersion={#Version}
AppVerName=Ramure {#Version}
AppPublisher=Olivier Bareau
AppPublisherURL=https://github.com/obareau/ramure
VersionInfoVersion={#Version}
DefaultDirName={localappdata}\Programs\Ramure
DisableProgramGroupPage=yes
DisableDirPage=auto
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
; Ramure ouverte : on demande de la fermer, plutôt que de la couper en pleine carte.
AppMutex=Ramure-ouverte
CloseApplications=no
ChangesAssociations=yes
LicenseFile=..\..\LICENSE
SetupIconFile=..\build\ramure.ico
UninstallDisplayIcon={app}\Ramure.exe
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes
OutputDir=..\build
OutputBaseFilename=Ramure-{#Version}-installateur

[Languages]
Name: "fr"; MessagesFile: "compiler:Languages\French.isl"

[Tasks]
Name: "bureau"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[InstallDelete]
Type: filesandordirs; Name: "{app}\_internal"

[Files]
Source: "..\build\dist\Ramure\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Ramure"; Filename: "{app}\Ramure.exe"; AppUserModelID: "io.github.obareau.ramure"; Comment: "Des cartes mentales qui donnent envie d'écrire"
Name: "{autodesktop}\Ramure"; Filename: "{app}\Ramure.exe"; AppUserModelID: "io.github.obareau.ramure"; Tasks: bureau

[Registry]
Root: HKCU; Subkey: "Software\Classes\.ramure"; ValueType: string; ValueData: "Ramure.Carte"; Flags: uninsdeletevalue uninsdeletekeyifempty
Root: HKCU; Subkey: "Software\Classes\.ramure\OpenWithProgids"; ValueType: string; ValueName: "Ramure.Carte"; ValueData: ""; Flags: uninsdeletevalue uninsdeletekeyifempty
Root: HKCU; Subkey: "Software\Classes\Ramure.Carte"; ValueType: string; ValueData: "Carte Ramure"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\Ramure.Carte\DefaultIcon"; ValueType: string; ValueData: "{app}\Ramure.exe,0"
Root: HKCU; Subkey: "Software\Classes\Ramure.Carte\shell\open\command"; ValueType: string; ValueData: """{app}\Ramure.exe"" ""%1"""

[Run]
; Si un raccourci de saisie éclair était choisi, son guetteur repart avec la nouvelle version.
Filename: "{app}\Ramure.exe"; Parameters: "--veille reprise"; Flags: runhidden
Filename: "{app}\Ramure.exe"; Description: "{cm:LaunchProgram,Ramure}"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "{app}\Ramure.exe"; Parameters: "--veille"; Flags: runhidden; RunOnceId: "guetteur"

[Code]
const
  RunKey = 'Software\Microsoft\Windows\CurrentVersion\Run';
  RunName = 'Ramure saisie éclair';

{ Le guetteur tient Ramure.exe ouvert : il s'en va avant le remplacement des fichiers. }
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  Code: Integer;
begin
  if FileExists(ExpandConstant('{app}\Ramure.exe')) then
    Exec(ExpandConstant('{app}\Ramure.exe'), '--veille', '', SW_HIDE, ewWaitUntilTerminated, Code);
  Result := '';
end;

{ La clé de démarrage ne part que si elle désigne cette installation. }
procedure CurUninstallStepChanged(Step: TUninstallStep);
var
  S: String;
begin
  if (Step = usPostUninstall) and RegQueryStringValue(HKCU, RunKey, RunName, S) and (Pos(Lowercase(ExpandConstant('{app}\')), Lowercase(S)) > 0) then
    RegDeleteValue(HKCU, RunKey, RunName);
end;
