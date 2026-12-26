; Same per-user Inno Setup workflow as the RGui fork. Built by rstudio installer.
#ifndef AppVersion
  #define AppVersion "0.0.0-dev"
#endif
#ifndef NumericVersion
  #define NumericVersion "0.0.0.0"
#endif
#ifndef StageDir
  #error Pass /DStageDir=<staged portable runtime>
#endif
#ifndef OutputDir
  #define OutputDir "."
#endif
#ifndef AppIdValue
  #define AppIdValue "{{3F51F797-68EC-44F4-9366-F3D5F22B306D}"
#endif
#ifndef AppNameValue
  #define AppNameValue "R IDE Local AI"
#endif
#ifdef OfflineModelsInclude
  #define InstallerSuffix "-offline"
#else
  #define InstallerSuffix ""
#endif

[Setup]
; Stable and distinct from both upstream RStudio and RGui AI.
AppId={#AppIdValue}
AppName={#AppNameValue}
AppVersion={#AppVersion}
AppVerName={#AppNameValue} {#AppVersion}
AppPublisher=Bogat25
AppComments=Independent R IDE fork with a bundled R runtime and offline statistics assistant
VersionInfoVersion={#NumericVersion}
VersionInfoProductName={#AppNameValue}
PrivilegesRequired=lowest
DefaultDirName={autopf}\{#AppNameValue}
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.18362
OutputDir={#OutputDir}
OutputBaseFilename=R-IDE-Local-AI-{#AppVersion}{#InstallerSuffix}-setup
SetupIconFile=..\..\src\node\desktop\resources\icons\RStudio.ico
UninstallDisplayIcon={app}\RStudio\rstudio.exe
UninstallDisplayName={#AppNameValue} {#AppVersion}
LicenseFile={#StageDir}\RStudio\resources\app\COPYING
; Compress the application more tightly to leave room for both offline models.
#ifdef OfflineModelsInclude
Compression=lzma2/normal
#else
Compression=lzma2/fast
#endif
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Tasks]
Name: desktopicon; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[InstallDelete]
; Remove shortcuts under this fork's earlier names, but only if they start this
; installation. Shortcuts of an official RStudio installation are never touched.
Type: files; Name: "{autoprograms}\RStudio AI.lnk"; Check: StartsThisInstallation('{autoprograms}\RStudio AI.lnk')
Type: files; Name: "{autodesktop}\RStudio AI.lnk"; Check: StartsThisInstallation('{autodesktop}\RStudio AI.lnk')
Type: files; Name: "{autoprograms}\RStudio.lnk"; Check: StartsThisInstallation('{autoprograms}\RStudio.lnk')
Type: files; Name: "{autodesktop}\RStudio.lnk"; Check: StartsThisInstallation('{autodesktop}\RStudio.lnk')

[Files]
; User work is excluded; offline model payloads are added explicitly below.
Source: "{#StageDir}\RStudio\*"; DestDir: "{app}\RStudio"; Excludes: "\resources\app\bin\local-assistant\system_prompt.txt,\resources\app\bin\local-assistant\context\*"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#StageDir}\R\*"; DestDir: "{app}\R"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#StageDir}\Start-RStudio.cmd"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#StageDir}\RStudio\resources\app\bin\local-assistant\system_prompt.txt"; DestDir: "{app}\RStudio\resources\app\bin\local-assistant"; Flags: onlyifdoesntexist
Source: "{#StageDir}\RStudio\resources\app\bin\local-assistant\context\*"; DestDir: "{app}\RStudio\resources\app\bin\local-assistant\context"; Flags: onlyifdoesntexist recursesubdirs createallsubdirs

[Dirs]
Name: "{app}\work\data\local-assistant\models"
Name: "{app}\work\data\local-assistant\context"

[UninstallDelete]
; Remove first-run downloads and scratch files; preserve coursework and settings.
Type: files; Name: "{app}\work\data\local-assistant\models\Qwen3.5-4B-Q4_K_M.gguf"
Type: files; Name: "{app}\work\data\local-assistant\models\Qwen3.5-4B-Q4_K_M.gguf.part"
Type: files; Name: "{app}\work\data\local-assistant\models\Qwen3.5-4B-mmproj-F16.gguf"
Type: files; Name: "{app}\work\data\local-assistant\models\Qwen3.5-4B-mmproj-F16.gguf.part"
Type: filesandordirs; Name: "{app}\work\tmp"

[Icons]
Name: "{autoprograms}\{#AppNameValue}"; Filename: "{app}\Start-RStudio.cmd"; WorkingDir: "{app}"; IconFilename: "{app}\RStudio\rstudio.exe"; Flags: runminimized
Name: "{autodesktop}\{#AppNameValue}"; Filename: "{app}\Start-RStudio.cmd"; WorkingDir: "{app}"; IconFilename: "{app}\RStudio\rstudio.exe"; Flags: runminimized; Tasks: desktopicon

[Run]
Filename: "{app}\Start-RStudio.cmd"; WorkingDir: "{app}"; Description: "Start {#AppNameValue} now"; Flags: postinstall nowait skipifsilent runminimized shellexec

#ifdef OfflineModelsInclude
  #include OfflineModelsInclude
#endif

[Code]
function StartsThisInstallation(Name: String): Boolean;
var
  Shell, Shortcut: Variant;
  Path, Target: String;
begin
  Result := False;
  Path := ExpandConstant(Name);
  if not FileExists(Path) then
    Exit;
  try
    Shell := CreateOleObject('WScript.Shell');
    Shortcut := Shell.CreateShortcut(Path);
    Target := Shortcut.TargetPath;
    Result := CompareText(Target, ExpandConstant('{app}\Start-RStudio.cmd')) = 0;
  except
    Log('Could not read shortcut: ' + Path);
  end;
end;
