; CTW Launcher - beta installer (Inno Setup 6, free).
; Per-user install: no admin, no UAC prompt. Program files go to
; %LOCALAPPDATA%\Programs\StartApp; user data lives separately in
; %LOCALAPPDATA%\CTWLauncher and is never touched by install, update or uninstall.
; Wizard: desktop shortcut and launch when done default checked; Windows startup
; is a separate opt-in, default unchecked, including upgrades.

#ifndef AppVersion
  #define AppVersion "0.2.0-beta.0"
#endif
; The optional Edge extension (site names and icons). The wizard offers it only when a store page address is given at build time
; (iscc /DExtensionStoreUrl=https://...). Until the extension is published there is no address, so nothing is offered and the layout is unchanged.
#ifndef ExtensionStoreUrl
  #define ExtensionStoreUrl ""
#endif
#if ExtensionStoreUrl != ""
  #define ExtensionOffered
#endif
#ifndef SourceDir
  #define SourceDir "payload"
#endif
; The helper that lets the Edge extension talk to the app (native messaging). It is registered for the current user only, and
; only when the extension's store ID is given at build time (iscc /DExtensionId=<32 letters>). Until the extension is published
; there is no ID, so nothing is registered and nothing changes. The helper program is built into payload\bridge by tools/bridge-host/build.ps1.
#ifndef ExtensionId
  #define ExtensionId ""
#endif
#define HostName "com.startapp.sitebridge"
#if ExtensionId != ""
  #define HostRegistered
  #if Len(ExtensionId) != 32
    #error ExtensionId must be the 32-letter store ID (a-p).
  #endif
  #if !FileExists(SourceDir + "\bridge\CTWBridgeHost.exe")
    #error ExtensionId given but the helper is missing from the payload: run tools/bridge-host/build.ps1 into SourceDir\bridge first.
  #endif
#endif

; One source icon, shared with StartApp.App.csproj. Replace the source asset
; only after the owner chooses the new design, then rebuild app + installer.
#define AppIcon "..\src\StartApp.App\Assets\start-app-ufo.ico"

[Setup]
AppId={{B7E4A1C2-5F3D-4E8A-9C60-2D1F8A5B3E77}
AppName=CTW Launcher
AppVersion={#AppVersion}
AppPublisher=CTW Launcher
DefaultDirName={localappdata}\Programs\StartApp
DefaultGroupName=CTW Launcher
PrivilegesRequired=lowest
OutputDir=..\out
OutputBaseFilename=CTW-Launcher-Setup-{#AppVersion}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
DisableWelcomePage=yes
DisableReadyPage=yes
DisableFinishedPage=no
DisableDirPage=yes
DisableProgramGroupPage=yes
UsePreviousTasks=no
; An upgrade from a beta named "Start App" must not reuse that start-menu folder.
UsePreviousGroup=no
CloseApplications=yes
UninstallDisplayName=CTW Launcher
SetupIconFile={#AppIcon}
WizardSmallImageFile=wizard-small-55.bmp,wizard-small-110.bmp
UninstallDisplayIcon={app}\Assets\start-app-ufo.ico
VersionInfoVersion=0.2.0.0
MinVersion=10.0

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Options:"
Name: "launchafter"; Description: "Launch CTW Launcher when setup finishes"; GroupDescription: "Options:"
Name: "startup"; Description: "Start CTW Launcher when I sign in to Windows"; GroupDescription: "Options:"; Flags: unchecked
#ifdef ExtensionOffered
Name: "extension"; Description: "Add the Edge extension for site names and icons"; GroupDescription: "Options:"
#endif

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs; BeforeInstall: FileCopyStarting

[Icons]
Name: "{userdesktop}\CTW Launcher"; Filename: "{app}\StartApp.App.exe"; IconFilename: "{app}\Assets\start-app-ufo.ico"; Tasks: desktopicon
Name: "{group}\CTW Launcher"; Filename: "{app}\StartApp.App.exe"; IconFilename: "{app}\Assets\start-app-ufo.ico"

; Earlier betas were named "Start App": remove their shortcuts and start-up entry so an upgrade leaves only CTW Launcher.
; A build without helper registration installed over one with it must not keep the old registration file.
[InstallDelete]
Type: files; Name: "{userdesktop}\Start App.lnk"
Type: filesandordirs; Name: "{userprograms}\Start App"
Type: files; Name: "{app}\bridge\{#HostName}.json"


; In-app update (silent, started by the app with /RELAUNCH=1): start the app again as the original user.
[Run]
Filename: "{app}\StartApp.App.exe"; Flags: nowait runasoriginaluser; Check: RelaunchRequested

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "CTW Launcher"; ValueData: """{app}\StartApp.App.exe"" --autostart"; Flags: uninsdeletevalue; Tasks: startup
; Upgrade from a build that registered the Edge helper to one that does not (or the reverse) must not keep a stale key:
; delete first, then re-create below when this build registers. Order matters; [Registry] runs top to bottom.
Root: HKCU; Subkey: "Software\Microsoft\Edge\NativeMessagingHosts\{#HostName}"; Flags: deletekey
#ifdef HostRegistered
; Edge finds the native messaging host through this key (current user, no admin). Removed on uninstall.
Root: HKCU; Subkey: "Software\Microsoft\Edge\NativeMessagingHosts\{#HostName}"; ValueType: string; ValueData: "{app}\bridge\{#HostName}.json"; Flags: uninsdeletekey
#endif
; Unchecked also removes the older installer's unconditional registration on upgrade.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "CTW Launcher"; Flags: deletevalue; Tasks: not startup
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "Start App"; Flags: deletevalue

#ifdef HostRegistered
[UninstallDelete]
Type: files; Name: "{app}\bridge\{#HostName}.json"
#endif

[Code]
function RelaunchRequested: Boolean;
begin
  Result := ExpandConstant('{param:RELAUNCH|0}') = '1';
end;

var
  Heading, Subtitle, PercentLabel, CopyHint: TNewStaticText;
  DetailsButton: TNewButton;
  DetailsMemo: TNewMemo;
  ShortcutCheck, LaunchCheck, StartupCheck, ExtensionCheck: TNewCheckBox;
  ShortcutCard, LaunchCard, StartupCard, ExtensionCard, SuccessCard, ProgressTrack, ProgressFill: TPanel;
  Art: TBitmapImage;

{ Extra wizard height for the extension card; 0 when the extension is not offered, so the original layout is unchanged. }
function ExtraH: Integer;
begin
#ifdef ExtensionOffered
  Result := 60;
#else
  Result := 0;
#endif
end;

procedure DetailsClick(Sender: TObject);
begin
  DetailsMemo.Visible := not DetailsMemo.Visible;
  if DetailsMemo.Visible then DetailsButton.Caption := 'Hide details'
  else DetailsButton.Caption := 'Show details';
end;

function Card(Y: Integer; const Text: String): TPanel;
begin
  Result := TPanel.Create(WizardForm);
  Result.Parent := WizardForm;
  Result.SetBounds(ScaleX(32), ScaleY(Y), ScaleX(756), ScaleY(48));
  Result.ParentBackground := False;
  Result.BevelOuter := bvNone;
  Result.Color := $00FCF9F7;
  Result.Caption := Text;
end;

function TextLabel(X, Y, W, H, Size: Integer; const Text: String): TNewStaticText;
begin
  Result := TNewStaticText.Create(WizardForm);
  Result.Parent := WizardForm;
  Result.AutoSize := False;
  Result.SetBounds(ScaleX(X), ScaleY(Y), ScaleX(W), ScaleY(H));
  Result.Font.Size := Size;
  Result.Font.Color := $00332822;
  Result.Caption := Text;
end;

procedure InitializeWizard;
begin
  WizardForm.ClientWidth := ScaleX(820);
  WizardForm.ClientHeight := ScaleY(372 + ExtraH);
  WizardForm.Position := poScreenCenter;
  WizardForm.Caption := 'Install CTW Launcher';
  WizardForm.Color := clWhite;
  WizardForm.Font.Name := 'Segoe UI';
  WizardForm.Font.Size := 10;
  WizardForm.OuterNotebook.Visible := False;
  WizardForm.MainPanel.Visible := False;
  WizardForm.Bevel1.Visible := False;
  WizardForm.Bevel.SetBounds(0, ScaleY(314 + ExtraH), ScaleX(820), ScaleY(2));
  WizardForm.NextButton.SetBounds(ScaleX(584), ScaleY(330 + ExtraH), ScaleX(96), ScaleY(30));
  WizardForm.CancelButton.SetBounds(ScaleX(692), ScaleY(330 + ExtraH), ScaleX(96), ScaleY(30));
  Heading := TextLabel(32, 26, 650, 34, 18, 'Install CTW Launcher');
  Heading.Font.Style := [fsBold];
  Subtitle := TextLabel(32, 70, 700, 26, 10, 'Choose shortcuts, launch, and Windows startup options.');
  Subtitle.Font.Color := $00816D60;
  Art := TBitmapImage.Create(WizardForm);
  Art.Parent := WizardForm;
  Art.Bitmap.Assign(WizardForm.WizardSmallBitmapImage.Bitmap);
  Art.Stretch := True;
  Art.SetBounds(ScaleX(732), ScaleY(23), ScaleX(56), ScaleY(56));
  ShortcutCard := Card(108, '');
  LaunchCard := Card(168, '');
  StartupCard := Card(228, '');
  ShortcutCheck := TNewCheckBox.Create(WizardForm);
  ShortcutCheck.Parent := ShortcutCard;
  ShortcutCheck.SetBounds(ScaleX(16), ScaleY(10), ScaleX(720), ScaleY(28));
  ShortcutCheck.Caption := 'Create a desktop shortcut';
  ShortcutCheck.Checked := WizardIsTaskSelected('desktopicon');
  LaunchCheck := TNewCheckBox.Create(WizardForm);
  LaunchCheck.Parent := LaunchCard;
  LaunchCheck.SetBounds(ScaleX(16), ScaleY(10), ScaleX(720), ScaleY(28));
  LaunchCheck.Caption := 'Launch CTW Launcher when setup finishes';
  LaunchCheck.Checked := WizardIsTaskSelected('launchafter');
  StartupCheck := TNewCheckBox.Create(WizardForm);
  StartupCheck.Parent := StartupCard;
  StartupCheck.SetBounds(ScaleX(16), ScaleY(10), ScaleX(720), ScaleY(28));
  StartupCheck.Caption := 'Start CTW Launcher when I sign in to Windows';
  StartupCheck.Checked := WizardIsTaskSelected('startup');
#ifdef ExtensionOffered
  ExtensionCard := Card(288, '');
  ExtensionCheck := TNewCheckBox.Create(WizardForm);
  ExtensionCheck.Parent := ExtensionCard;
  ExtensionCheck.SetBounds(ScaleX(16), ScaleY(10), ScaleX(720), ScaleY(28));
  ExtensionCheck.Caption := 'Add the Edge extension for site names and icons (opens the Edge Add-ons page)';
  ExtensionCheck.Checked := WizardIsTaskSelected('extension');
#endif
  WizardForm.ProgressGauge.Parent := WizardForm;
  WizardForm.ProgressGauge.SetBounds(ScaleX(32), ScaleY(142), ScaleX(756), ScaleY(10));
  WizardForm.ProgressGauge.Visible := False;
  ProgressTrack := TPanel.Create(WizardForm);
  ProgressTrack.Parent := WizardForm;
  ProgressTrack.SetBounds(ScaleX(32), ScaleY(142), ScaleX(756), ScaleY(10));
  ProgressTrack.ParentBackground := False;
  ProgressTrack.BevelOuter := bvNone;
  ProgressTrack.Color := $00F3EAE5;
  ProgressTrack.Visible := False;
  ProgressFill := TPanel.Create(WizardForm);
  ProgressFill.Parent := ProgressTrack;
  ProgressFill.SetBounds(0, 0, 0, ProgressTrack.Height);
  ProgressFill.ParentBackground := False;
  ProgressFill.BevelOuter := bvNone;
  ProgressFill.Color := $00C55C31;
  CopyHint := TextLabel(32, 113, 660, 24, 10, 'Copying application files');
  CopyHint.Visible := False;
  PercentLabel := TextLabel(714, 113, 74, 24, 10, '0%');
  PercentLabel.Alignment := taRightJustify;
  PercentLabel.Visible := False;
  DetailsButton := TNewButton.Create(WizardForm);
  DetailsButton.Parent := WizardForm;
  DetailsButton.SetBounds(ScaleX(32), ScaleY(170), ScaleX(124), ScaleY(28));
  DetailsButton.Caption := 'Show details';
  DetailsButton.OnClick := @DetailsClick;
  DetailsButton.Visible := False;
  DetailsMemo := TNewMemo.Create(WizardForm);
  DetailsMemo.Parent := WizardForm;
  DetailsMemo.SetBounds(ScaleX(32), ScaleY(210), ScaleX(756), ScaleY(78));
  DetailsMemo.ReadOnly := True;
  DetailsMemo.ScrollBars := ssBoth;
  DetailsMemo.WordWrap := False;
  DetailsMemo.Font.Name := 'Consolas';
  DetailsMemo.Font.Size := 9;
  DetailsMemo.Visible := False;
  SuccessCard := Card(115, 'CTW Launcher was installed successfully');
  SuccessCard.Color := $00F1F7ED;
  SuccessCard.Visible := False;
end;

procedure CurPageChanged(CurPageID: Integer);
begin
  WizardForm.Bevel.SetBounds(0, ScaleY(314 + ExtraH), ScaleX(820), ScaleY(2));
  WizardForm.NextButton.SetBounds(ScaleX(584), ScaleY(330 + ExtraH), ScaleX(96), ScaleY(30));
  WizardForm.CancelButton.SetBounds(ScaleX(692), ScaleY(330 + ExtraH), ScaleX(96), ScaleY(30));
  if CurPageID = wpSelectTasks then
  begin
    ShortcutCheck.Checked := WizardIsTaskSelected('desktopicon');
    LaunchCheck.Checked := WizardIsTaskSelected('launchafter');
    StartupCheck.Checked := WizardIsTaskSelected('startup');
#ifdef ExtensionOffered
    ExtensionCheck.Checked := WizardIsTaskSelected('extension');
#endif
  end;
  WizardForm.BackButton.Visible := False;
  ShortcutCard.Visible := CurPageID = wpSelectTasks;
  LaunchCard.Visible := CurPageID = wpSelectTasks;
  StartupCard.Visible := CurPageID = wpSelectTasks;
#ifdef ExtensionOffered
  ExtensionCard.Visible := CurPageID = wpSelectTasks;
#endif
  WizardForm.ProgressGauge.Visible := False;
  ProgressTrack.Visible := CurPageID = wpInstalling;
  CopyHint.Visible := CurPageID = wpInstalling;
  PercentLabel.Visible := CurPageID = wpInstalling;
  DetailsButton.Visible := CurPageID = wpInstalling;
  if CurPageID <> wpInstalling then DetailsMemo.Visible := False;
  SuccessCard.Visible := CurPageID = wpFinished;
  if CurPageID = wpInstalling then
  begin
    Heading.Caption := 'Installing CTW Launcher';
    Subtitle.Caption := 'You can keep working while setup completes.';
  end
  else if CurPageID = wpFinished then
  begin
    Heading.Caption := 'Installation complete';
    if WizardIsTaskSelected('launchafter') then
      Subtitle.Caption := 'Click Finish to open CTW Launcher.'
    else Subtitle.Caption := 'CTW Launcher is ready to use.';
  end;
end;

procedure FileCopyStarting;
begin
  { Called by Inno for each actual destination, not a simulated file list. }
  DetailsMemo.Lines.Add(ExpandConstant(CurrentFilename));
  DetailsMemo.SelStart := Length(DetailsMemo.Text);
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  KillCode: Integer;
begin
  { A running Edge helper locks its exe and a silent update could not replace it. Stop it first;
    the extension reconnects on its own retry and the helper starts again when needed. }
  Exec('taskkill.exe', '/F /IM CTWBridgeHost.exe', '', SW_HIDE, ewWaitUntilTerminated, KillCode);
  Result := '';
end;

procedure CurInstallProgressChanged(CurProgress, MaxProgress: Integer);
begin
  if MaxProgress > 0 then
  begin
    PercentLabel.Caption := IntToStr(Round(CurProgress * 100.0 / MaxProgress)) + '%';
    ProgressFill.Width := Round(ProgressTrack.Width * (CurProgress * 1.0 / MaxProgress));
  end;
end;

function NextButtonClick(CurPageID: Integer): Boolean;
var
  ResultCode: Integer;
begin
  Result := True;
  if (CurPageID = wpSelectTasks) and (not WizardSilent) then
  begin
    if ShortcutCheck.Checked then WizardSelectTasks('desktopicon')
    else WizardSelectTasks('!desktopicon');
    if LaunchCheck.Checked then WizardSelectTasks('launchafter')
    else WizardSelectTasks('!launchafter');
    if StartupCheck.Checked then WizardSelectTasks('startup')
    else WizardSelectTasks('!startup');
#ifdef ExtensionOffered
    if ExtensionCheck.Checked then WizardSelectTasks('extension')
    else WizardSelectTasks('!extension');
#endif
  end;
  if (CurPageID = wpFinished) and (not WizardSilent) and WizardIsTaskSelected('launchafter') then
  begin
    if not Exec(ExpandConstant('{app}\StartApp.App.exe'), '', '', SW_SHOWNORMAL, ewNoWait, ResultCode) then
    begin
      MsgBox('Unable to launch CTW Launcher: ' + SysErrorMessage(ResultCode), mbError, MB_OK);
      Result := False;
    end;
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  ResultCode: Integer;
  HostExe, HostJson: String;
begin
#ifdef HostRegistered
  { Native messaging registration file: names the helper and the only extension allowed to start it. }
  if CurStep = ssPostInstall then
  begin
    HostExe := ExpandConstant('{app}\bridge\CTWBridgeHost.exe');
    StringChangeEx(HostExe, '\', '\\', True);
    HostJson := '{' + #13#10 +
      '  "name": "{#HostName}",' + #13#10 +
      '  "description": "CTW Launcher site bridge",' + #13#10 +
      '  "path": "' + HostExe + '",' + #13#10 +
      '  "type": "stdio",' + #13#10 +
      '  "allowed_origins": ["chrome-extension://{#ExtensionId}/"]' + #13#10 + '}';
    { UTF-8: Edge requires UTF-8 manifests, and the install path can hold non-ASCII characters (user name). }
    if not SaveStringsToUTF8FileWithoutBOM(ExpandConstant('{app}\bridge\{#HostName}.json'), [HostJson], False) then
      Log('Setup: failed to write the Edge helper registration file');
  end;
#endif
#ifdef ExtensionOffered
  { After the last page: open the extension page in Edge once; the user clicks Add. A failure here never blocks the install. }
  if (CurStep = ssDone) and WizardIsTaskSelected('extension') and (not WizardSilent) then
    ShellExec('open', 'microsoft-edge:{#ExtensionStoreUrl}', '', '', SW_SHOWNORMAL, ewNoWait, ResultCode);
#endif
end;
