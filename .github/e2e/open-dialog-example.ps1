$ErrorActionPreference = 'Stop'
if (Get-Command Set-DisplayResolution -ErrorAction SilentlyContinue) {
  try { Set-DisplayResolution -Width 1920 -Height 1080 -Force -ErrorAction Stop }
  catch { Write-Warning 'Desktop resolution change was unavailable; actual capture dimensions are recorded.' }
}
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Drawing, System.Windows.Forms
# Throwaway example only: a standard Windows Open File dialog (comdlg32 via WinForms) on a fresh hosted runner. No app code, no user data.
New-Item -ItemType Directory -Force design-captures | Out-Null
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
$moved = $false
try {
  $tp = $null
  if ($dlg.TryGetCurrentPattern([System.Windows.Automation.TransformPattern]::Pattern, [ref]$tp)) { $tp.Move(700, 120); $moved = $true }
} catch { }
try { $dlg.SetFocus() } catch { }
Start-Sleep -Seconds 1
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
# UIA cannot enumerate this dialog's children on the runner, so open the type dropdown with a real mouse click on the combo arrow (position measured from the moved dialog at 700,120), falling back to keyboard Tab + Alt+Down.
$expandMethod = 'none'
$clicked = $false
try {
  Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public class MouseOps { [DllImport("user32.dll")] public static extern void mouse_event(uint dwFlags, uint dx, uint dy, uint dwData, UIntPtr dwExtraInfo); }'
  [System.Windows.Forms.Cursor]::Position = New-Object System.Drawing.Point(1632, 591)
  Start-Sleep -Milliseconds 400
  [MouseOps]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
  [MouseOps]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
  $clicked = $true
  $expandMethod = 'mouse click on type combo arrow at 1632,591'
} catch {
  [System.Windows.Forms.SendKeys]::SendWait('{TAB}')
  Start-Sleep -Milliseconds 700
  [System.Windows.Forms.SendKeys]::SendWait('%{DOWN}')
  $expandMethod = 'keyboard Tab + Alt+Down'
}
Start-Sleep -Seconds 2
Save-Shot 'open-dialog-type-filter-20261129.png'
@{
  'dialog' = 'Standard Windows Open File dialog (comdlg32 through WinForms OpenFileDialog on an STA runspace)'
  'title' = 'פתיחת קובץ'
  'filter' = 'תמונות (PNG, JPG, BMP)|*.png;*.jpg;*.jpeg;*.bmp|וידאו (MP4, MKV, AVI)|*.mp4;*.mkv;*.avi|שמע (MP3, WAV)|*.mp3;*.wav|כל הקבצים (*.*)|*.*'
  'expandMethod' = $expandMethod
  'mouseClicked' = $clicked
  'dialogMoved' = $moved
  'captures' = @('design-captures/open-dialog-before-filter-20261129.png', 'design-captures/open-dialog-type-filter-20261129.png')
  'desktop' = ($desktop.Width.ToString() + 'x' + $desktop.Height.ToString())
  'capturedAt' = (Get-Date).ToUniversalTime().ToString('o')
} | ConvertTo-Json | Set-Content (Join-Path $PWD 'design-captures/open-dialog-example-evidence.json') -Encoding UTF8
[Environment]::Exit(0)
