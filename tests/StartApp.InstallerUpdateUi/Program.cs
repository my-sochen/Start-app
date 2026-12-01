using System.IO;
using System.Net.Http;
using System.Security.Cryptography;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using StartApp.App;
using StartApp.Presentation;

// Separate test executable, not part of the product. Renders the REAL settings screen (SettingsView) bound to a
// REAL UpdateViewModel in the beta installer-update mode, driven through the real stager (size, sha256, MZ checks).
// Only the download transport and the "start the installer" step are replaced: nothing is downloaded, nothing is run.
internal static class Program
{
    private sealed class Source(ApprovedUpdate offer) : IApprovedUpdateSource
    { public Task<ApprovedUpdate?> ReadAsync(CancellationToken t) => Task.FromResult<ApprovedUpdate?>(offer); }
    private sealed class Transport(byte[] bytes, Func<IProgress<int>?, Task>? during = null) : IUpdatePackageTransport
    {
        public async Task DownloadAsync(ApprovedUpdate u, string to, IProgress<int>? p, CancellationToken t)
        { if (during is not null) await during(p); await File.WriteAllBytesAsync(to, bytes, t); p?.Report(100); }
    }
    private sealed class FailingTransport : IUpdatePackageTransport
    { public Task DownloadAsync(ApprovedUpdate u, string to, IProgress<int>? p, CancellationToken t) => throw new HttpRequestException("synthetic network failure"); }
    private static readonly List<object> Evidence = [];
    private static string Last = "start"; private static string ProgressPath = "ui-progress.txt";
    private static void Step(string s) { Last = s; try { File.AppendAllText(ProgressPath, s + "\n"); } catch { } }
    private static void Expect(bool ok, string what) { Evidence.Add(new { check = what, ok }); if (!ok) throw new Exception("FAILED: " + what); }

    [STAThread]
    private static int Main(string[] args)
    {
        if (!OperatingSystem.IsWindows() || args.Length != 1) return 2;
        var output = Path.GetFullPath(args[0]);
        if (Directory.Exists(output) || File.Exists(output)) return 3;
        Directory.CreateDirectory(output);
        var progressLog = Path.Combine(output, "ui-progress.txt"); ProgressPath = progressLog;
        _ = Task.Run(async () => { await Task.Delay(TimeSpan.FromSeconds(120)); File.AppendAllText(progressLog, "WATCHDOG: no finish within 120 s\n"); File.WriteAllText(Path.Combine(output, "ui-error.txt"), "Timeout: UI run did not finish in 120 s. Last step: " + Last); Environment.Exit(4); });
        var app = new Application();
        app.Resources.MergedDictionaries.Add(new ResourceDictionary { Source = new Uri("pack://application:,,,/StartApp.App;component/SharedResources.xaml") });
        var host = new Window { Width = 900, Height = 560, WindowStartupLocation = WindowStartupLocation.CenterScreen, Content = new Grid() };
        var started = false;
        host.ContentRendered += async (_, _) =>
        {
            if (started) return; started = true;
            try
            {
                Step("content rendered");
                var work = Path.Combine(output, "work");
                var good = new byte[4096]; good[0] = 0x4D; good[1] = 0x5A; new Random(7).NextBytes(good.AsSpan(2));
                var hash = Convert.ToHexStringLower(SHA256.HashData(good));
                var offer = new ApprovedUpdate("0.2.0-beta.2", new string('a', 40), hash, $"1/2/{good.Length}/3", InstallerUpdateStager.Layout);
                foreach (var width in new[] { 900, 720 })
                {
                    host.Width = width;
                    StagedInstaller? staged = null; var launched = 0;
                    var gate = new TaskCompletionSource();
                    using var vm = new UpdateViewModel(new Source(offer), "0.2.0-beta.1", _ => throw new Exception("browser must not open"),
                        packageTransport: new Transport(good, async p => { p?.Report(40); await gate.Task; }), updateWorkRoot: work);
                    vm.InstallerUpdateReady += s => { staged = s; launched++; };
                    host.Content = new SettingsView { DataContext = vm };
                    Step("check"); await vm.CheckAsync(); Step("checked");
                    Expect(vm.UpdateAvailable, "beta offer is shown");
                    Step("shot"); await Shot(host, output, $"{width}-1-offer");
                    Step("download start"); vm.DownloadCommand.Execute(null);
                    await Task.Delay(300);
                    Step("shot"); await Shot(host, output, $"{width}-2-downloading");
                    Expect(vm.Status.Contains("מוריד את הגרסה החדשה"), "downloading text shown");
                    Step("release gate"); gate.SetResult(); await vm.CurrentCheck; Step("staged");
                    Step("shot"); await Shot(host, output, $"{width}-3-verified-closing");
                    Expect(((host.Content as FrameworkElement)?.FindName("StatusLine") as System.Windows.Controls.TextBlock)?.Inlines.OfType<System.Windows.Documents.Run>().Any(r => r.Text == "0.2.0-beta.2" && r.FlowDirection == FlowDirection.LeftToRight) == true, "version in the status line is its own left-to-right piece");
                    Expect(staged is not null && launched == 1 && File.Exists(staged.InstallerPath), "verified installer handed to the launcher exactly once");
                    // Installer could not be started: the app stays open and says so.
                    Step("apply failed"); vm.NotifyApplyFailed();
                    Step("shot"); await Shot(host, output, $"{width}-4-could-not-start");
                    // Tampered download.
                    var bad = (byte[])good.Clone(); bad[100] ^= 0xFF;
                    using var vmBad = new UpdateViewModel(new Source(offer), "0.2.0-beta.1", _ => { }, packageTransport: new Transport(bad), updateWorkRoot: work);
                    var badReady = 0; vmBad.InstallerUpdateReady += _ => badReady++;
                    host.Content = new SettingsView { DataContext = vmBad };
                    await vmBad.CheckAsync(); vmBad.DownloadCommand.Execute(null); await vmBad.CurrentCheck;
                    Step("shot"); await Shot(host, output, $"{width}-5-tampered-refused");
                    Expect(badReady == 0 && vmBad.Status.Contains("לא ניתן לאמת"), "tampered installer refused with Hebrew text, installer never started");
                    // Network failure.
                    using var vmNet = new UpdateViewModel(new Source(offer), "0.2.0-beta.1", _ => { }, packageTransport: new FailingTransport(), updateWorkRoot: work);
                    vmNet.InstallerUpdateReady += _ => { };
                    host.Content = new SettingsView { DataContext = vmNet };
                    await vmNet.CheckAsync(); vmNet.DownloadCommand.Execute(null); await vmNet.CurrentCheck;
                    Step("shot"); await Shot(host, output, $"{width}-6-download-failed");
                    Expect(vmNet.Status.Contains("הורדת העדכון לא הושלמה"), "download failure text shown");
                    Evidence.Add(new { width, offer = vm.OfferedVersionDisplay, verifiedStatus = vm.Status, couldNotStart = "see state 4", tampered = vmBad.Status, networkFailure = vmNet.Status });
                }
                File.WriteAllText(Path.Combine(output, "ui-evidence.json"), JsonSerializer.Serialize(Evidence, new JsonSerializerOptions { WriteIndented = true, Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping }));
                app.Shutdown(0);
            }
            catch (Exception ex) { File.WriteAllText(Path.Combine(output, "ui-error.txt"), ex.ToString()); app.Shutdown(1); }
        };
        return app.Run(host);
    }
    private static async Task Shot(Window window, string output, string name)
    {
        await window.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.Background);
        if (window.Content is FrameworkElement fe && fe.FindName("StatusLine") is FrameworkElement line) { line.BringIntoView(); window.UpdateLayout(); await window.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.Background); }
        await Task.Delay(250);
        Step("shot: layout");
        window.UpdateLayout();
        Step("shot: render");
        var width = (int)Math.Ceiling(window.ActualWidth); var height = (int)Math.Ceiling(window.ActualHeight);
        var bitmap = new RenderTargetBitmap(width, height, 96, 96, PixelFormats.Pbgra32);
        bitmap.Render(window);
        var encoder = new PngBitmapEncoder(); encoder.Frames.Add(BitmapFrame.Create(bitmap));
        using (var stream = File.Create(Path.Combine(output, name + ".png"))) encoder.Save(stream);
        Step("shot saved " + name);
    }
}
