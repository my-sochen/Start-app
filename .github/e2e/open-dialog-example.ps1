$ErrorActionPreference = 'Stop'
if (Get-Command Set-DisplayResolution -ErrorAction SilentlyContinue) {
  try { Set-DisplayResolution -Width 1920 -Height 1080 -Force -ErrorAction Stop }
  catch { Write-Warning 'Desktop resolution change was unavailable; actual capture dimensions are recorded.' }
}
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Drawing, System.Windows.Forms
# Throwaway example only: a standard Windows Open File dialog (comdlg32 via WinForms) on a fresh hosted runner. No app code, no user data.
New-Item -ItemType Directory -Force design-captures | Out-Null
# Show the dialog on an STA runspace (WinForms dialogs require STA); no C# compilation needed.
$rs = [runspacefactory]::CreateRunspace()
$rs.ApartmentState = 'STA'
$rs.ThreadOptions = 'ReuseThread'
$rs.Open()
$dlgPs = [powershell]::Create().AddScript({
  Add-Type -AssemblyName System.Windows.Forms
  $ofd = New-Object System.Windows.Forms.OpenFileDialog
  $ofd.Title = 'פתיחת קובץ'
  $ofd.Filter = 'תמונות (PNG, JPG, BMP)|*.png;*.jpg;*.jpeg;*.bmp|וידאו (MP4, MKV, AVI)|*.mp4;*.mkv;*.avi|שמע (MP3, WAV)|*.mp3;*.wav|כל הקבצים (*.*)|*.*'
  $ofd.FilterIndex = 1
  $timer = New-Object System.Windows.Forms.Timer
  $timer.Interval = 15000
  $timer.add_Tick({ [System.Windows.Forms.SendKeys]::SendWait('{ESC}'); $this.Stop() })
  $timer.Start()
  [void]$ofd.ShowDialog()
})
$dlgPs.Runspace = $rs
$handle = $dlgPs.BeginInvoke()
$a = [System.Windows.Automation.AutomationElement]
$ts = [System.Windows.Automation.TreeScope]::Descendants
$pc = [System.Windows.Automation.PropertyCondition]
$clock = [Diagnostics.Stopwatch]::StartNew()
$dlg = $null
do {
  $dlg = $a::RootElement.FindFirst($ts, (New-Object $pc($a::ClassNameProperty, '#32770')))
  if ($dlg) { break }
  Start-Sleep -Milliseconds 300
} while ($clock.Elapsed.TotalSeconds -lt 30)
if (-not $dlg) { throw 'Standard Open File dialog did not appear' }
Start-Sleep -Seconds 2
$combos = $dlg.FindAll($ts, (New-Object $pc($a::ControlTypeProperty, [System.Windows.Automation.ControlType]::ComboBox)))
if ($combos.Count -eq 0) { throw 'No combo boxes found in the dialog' }
$typeCombo = $null
foreach ($c in $combos) { if ($c.Current.Name -match 'type') { $typeCombo = $c; break } }
if (-not $typeCombo) { $typeCombo = $combos[$combos.Count - 1] }
$pattern = $null
if (-not $typeCombo.TryGetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern, [ref]$pattern)) { throw 'File type combo has no expand pattern' }
$pattern.Expand()
Start-Sleep -Seconds 2
$desktop = [System.Windows.Forms.SystemInformation]::VirtualScreen
$bitmap = New-Object Drawing.Bitmap $desktop.Width, $desktop.Height
$g = [Drawing.Graphics]::FromImage($bitmap)
try {
  $g.CopyFromScreen($desktop.Left, $desktop.Top, 0, 0, $bitmap.Size)
  $bitmap.Save((Join-Path $PWD 'design-captures/open-dialog-type-filter-20261129.png'))
} finally { $g.Dispose(); $bitmap.Dispose() }
@{
  'dialog' = 'Standard Windows Open File dialog (comdlg32 through WinForms OpenFileDialog on an STA runspace)'
  'title' = 'פתיחת קובץ'
  'filter' = 'תמונות (PNG, JPG, BMP)|*.png;*.jpg;*.jpeg;*.bmp|וידאו (MP4, MKV, AVI)|*.mp4;*.mkv;*.avi|שמע (MP3, WAV)|*.mp3;*.wav|כל הקבצים (*.*)|*.*'
  'expandedCombo' = $typeCombo.Current.Name
  'capture' = 'Actual desktop pixels via CopyFromScreen on windows-latest; example for filter-location option A (standard file-type dropdown inside the dialog)'
} | ConvertTo-Json -Depth 5 | Set-Content design-captures/evidence.json -Encoding utf8
try { $dlgPs.Stop() } catch {}
try { $rs.Close() } catch {}
# Force exit so a lingering dialog thread can never hang the CI step after the captures are written.
[Environment]::Exit(0)
