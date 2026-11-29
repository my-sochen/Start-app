$ErrorActionPreference = 'Stop'
if (Get-Command Set-DisplayResolution -ErrorAction SilentlyContinue) {
  try { Set-DisplayResolution -Width 1920 -Height 1080 -Force -ErrorAction Stop }
  catch { Write-Warning 'Desktop resolution change was unavailable; actual capture dimensions are recorded.' }
}
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Drawing, System.Windows.Forms
Add-Type -ReferencedAssemblies 'System.Windows.Forms','System.Threading.Thread' @'
using System;
using System.Threading;
using System.Windows.Forms;
public static class OpenDialogHost {
    public static void ShowOnBackgroundThread() {
        var t = new Thread(() => {
            try {
                var ofd = new OpenFileDialog();
                ofd.Title = "\u05E4\u05EA\u05D9\u05D7\u05EA \u05E7\u05D5\u05D1\u05E5";
                ofd.Filter = "\u05EA\u05DE\u05D5\u05E0\u05D5\u05EA (PNG, JPG, BMP)|*.png;*.jpg;*.jpeg;*.bmp|\u05D5\u05D9\u05D3\u05D0\u05D5 (MP4, MKV, AVI)|*.mp4;*.mkv;*.avi|\u05E9\u05DE\u05E2 (MP3, WAV)|*.mp3;*.wav|\u05DB\u05DC \u05D4\u05E7\u05D1\u05E6\u05D9\u05DD (*.*)|*.*";
                ofd.FilterIndex = 1;
                ofd.ShowDialog();
            } catch {}
        });
        t.SetApartmentState(ApartmentState.STA);
        t.IsBackground = true;
        t.Start();
    }
}
'@
# Throwaway example only: a standard Windows Open File dialog (comdlg32 via WinForms) on a fresh hosted runner. No app code, no user data.
New-Item -ItemType Directory -Force design-captures | Out-Null
[OpenDialogHost]::ShowOnBackgroundThread()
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
  'dialog' = 'Standard Windows Open File dialog (comdlg32 through WinForms OpenFileDialog)'
  'title' = 'פתיחת קובץ'
  'filter' = 'תמונות (PNG, JPG, BMP)|*.png;*.jpg;*.jpeg;*.bmp|וידאו (MP4, MKV, AVI)|*.mp4;*.mkv;*.avi|שמע (MP3, WAV)|*.mp3;*.wav|כל הקבצים (*.*)|*.*'
  'expandedCombo' = $typeCombo.Current.Name
  'capture' = 'Actual desktop pixels via CopyFromScreen on windows-latest; example for filter-location option A (standard file-type dropdown inside the dialog)'
} | ConvertTo-Json -Depth 5 | Set-Content design-captures/evidence.json -Encoding utf8
