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
  $timer.Interval = 25000
  $timer.add_Tick({ [System.Windows.Forms.SendKeys]::SendWait('{ESC}'); $this.Stop() })
  $timer.Start()
  [void]$ofd.ShowDialog()
})
$dlgPs.Runspace = $rs
$handle = $dlgPs.BeginInvoke()
# Let the dialog fully render undisturbed (tight UIA polling starves its message pump).
Start-Sleep -Seconds 8
$a = [System.Windows.Automation.AutomationElement]
$ts = [System.Windows.Automation.TreeScope]::Descendants
$pc = [System.Windows.Automation.PropertyCondition]
$dlg = $null
$clock = [Diagnostics.Stopwatch]::StartNew()
do {
  $wins = $a::RootElement.FindAll($ts, (New-Object $pc($a::ClassNameProperty, '#32770')))
  foreach ($w in $wins) { if ($w.Current.Name -match 'פתיחת קובץ') { $dlg = $w; break } }
  if ($dlg) { break }
  Start-Sleep -Seconds 1
} while ($clock.Elapsed.TotalSeconds -lt 10)
if (-not $dlg) { throw 'Standard Open File dialog did not appear' }
try { $dlg.SetFocus() } catch { }
Start-Sleep -Milliseconds 800
$desktop = [System.Windows.Forms.SystemInformation]::VirtualScreen
function Save-Shot($name) {
  $bitmap = New-Object Drawing.Bitmap $desktop.Width, $desktop.Height
  $g = [Drawing.Graphics]::FromImage($bitmap)
  try {
    $g.CopyFromScreen($desktop.Left, $desktop.Top, 0, 0, $bitmap.Size)
    $bitmap.Save((Join-Path $PWD "design-captures/$name"))
  } finally { $g.Dispose(); $bitmap.Dispose() }
}
Save-Shot 'open-dialog-before-filter-20261129.png'
# Open the file-type dropdown: Alt+t focuses the "File type:" combo (en-US runner chrome), F4 opens it.
[System.Windows.Forms.SendKeys]::SendWait('%t')
Start-Sleep -Milliseconds 800
[System.Windows.Forms.SendKeys]::SendWait('{F4}')
Start-Sleep -Seconds 2
Save-Shot 'open-dialog-type-filter-20261129.png'
[System.Windows.Forms.SendKeys]::SendWait('{ESC}')
@{
  'dialog' = 'Standard Windows Open File dialog (comdlg32 through WinForms OpenFileDialog on an STA runspace)'
  'title' = 'פתיחת קובץ'
  'filter' = 'תמונות (PNG, JPG, BMP)|*.png;*.jpg;*.jpeg;*.bmp|וידאו (MP4, MKV, AVI)|*.mp4;*.mkv;*.avi|שמע (MP3, WAV)|*.mp3;*.wav|כל הקבצים (*.*)|*.*'
  'expansionMethod' = 'keyboard: Alt+t (File type combo accelerator) then F4 (open dropdown)'
  'captures' = @('design-captures/open-dialog-before-filter-20261129.png', 'design-captures/open-dialog-type-filter-20261129.png')
  'desktop' = ($desktop.Width.ToString() + 'x' + $desktop.Height.ToString())
  'capturedAt' = (Get-Date).ToUniversalTime().ToString('o')
} | ConvertTo-Json | Set-Content (Join-Path $PWD 'design-captures/open-dialog-example-evidence.json') -Encoding UTF8
[Environment]::Exit(0)
