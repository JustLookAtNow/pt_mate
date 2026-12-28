#define MyAppName "PT Mate"
#define MyAppPublisher "fly2sky"
#define MyAppURL "https://github.com/JustLookAtNow/pt_mate"
#define MyAppExeName "pt_mate.exe"

[Setup]
AppId={{com.github.justlookatnow.ptmate}}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
AppUpdatesURL={#MyAppURL}
DefaultDirName={autopf}\{#MyAppName}
DisableProgramGroupPage=yes
OutputBaseFilename=pt_mate-{#MyAppVersion}-windows-x64
Compression=lzma
SolidCompression=yes
WizardStyle=modern
ArchitecturesInstallIn64BitMode=x64compatible

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "chinesesimplified"; MessagesFile: "compiler:Languages\ChineseSimplified.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent
Filename: "{app}\{#MyAppExeName}"; Flags: nowait runasoriginaluser skipifnotsilent; Check: IsOta

[Code]
function IsOta: Boolean;
begin
  Result := ExpandConstant('{param:OTA|0}') = '1';
end;

function OpenReadyEvent(Access: Cardinal; Inherit: Boolean; Name: String): THandle;
  external 'OpenEventW@kernel32.dll stdcall';
function OpenAppProcess(Access: Cardinal; Inherit: Boolean; PID: Cardinal): THandle;
  external 'OpenProcess@kernel32.dll stdcall';
function SignalReady(Event: THandle): Boolean;
  external 'SetEvent@kernel32.dll stdcall';
function WaitForApp(Process: THandle; Timeout: Cardinal): Cardinal;
  external 'WaitForSingleObject@kernel32.dll stdcall';
function ReleaseHandle(Handle: THandle): Boolean;
  external 'CloseHandle@kernel32.dll stdcall';

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  PID: String;
  Ready, AppProcess: THandle;
begin
  Result := '';
  if not IsOta then Exit;
  PID := ExpandConstant('{param:OTAPID|0}');
  { Signal only after elevation. Wait for the old executable to be released. }
  Ready := OpenReadyEvent($0002, False, 'Local\PTMateUpdate-' + PID);
  if Ready = 0 then Exit;  { The user already closed the application. }
  AppProcess := OpenAppProcess($00100000, False, StrToIntDef(PID, 0));
  try
    if (AppProcess = 0) or not SignalReady(Ready) then
      Result := 'Could not notify PT Mate. Please close it and retry.'
    else if WaitForApp(AppProcess, 15000) <> 0 then
      Result := 'Please close PT Mate and retry.';
  finally
    if AppProcess <> 0 then ReleaseHandle(AppProcess);
    ReleaseHandle(Ready);
  end;
end;
