using System.Diagnostics;
using System.Security.Cryptography;
using System.Text.Json;
using Microsoft.Win32;
using StartApp.Presentation;

// Real Windows test of the in-app beta installer update. Installs beta.1 with the real installer, keeps the app
// RUNNING, then drives the product update code (stager + launcher) with the real beta.2 installer. Nothing is
// published; the "download" copies the local installer so no network or release is involved.
class CopyTransport(string path) : IUpdatePackageTransport
{
    public Task DownloadAsync(ApprovedUpdate u, string to, IProgress<int>? p, CancellationToken t) { File.Copy(path, to); p?.Report(100); return Task.CompletedTask; }
}

class Program
{
    static readonly List<object> Checks = [];
    static void Check(string name, bool ok) { Checks.Add(new { name, ok }); if (!ok) throw new Exception("FAILED: " + name); }
    static string Hash(string p) => Convert.ToHexStringLower(SHA256.HashData(File.ReadAllBytes(p)));
    const string Key = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\{B7E4A1C2-5F3D-4E8A-9C60-2D1F8A5B3E77}_is1";
    const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";

    static async Task<int> Main(string[] args)
    {
        var outDir = Path.GetFullPath(args[0]); var ev = Path.GetFullPath(args[1]); Directory.CreateDirectory(ev);
        if (args.Length > 4 && args[2] == "failure") return await Failure.Run(outDir, ev, Path.GetFullPath(args[3]), Path.GetFullPath(args[4]));
        var local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        var install = Path.Combine(local, "Programs", "StartApp");
        var data = Path.Combine(local, "CTWLauncher");
        var desktopLink = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), "CTW Launcher.lnk");
        try
        {
            var one = Directory.GetFiles(outDir, "CTW-Launcher-Setup-0.2.0-beta.1.exe").Single();
            var two = Directory.GetFiles(outDir, "CTW-Launcher-Setup-0.2.0-beta.2.exe").Single();
            var p = Process.Start(new ProcessStartInfo(one, "/VERYSILENT /NORESTART /TASKS=\"desktopicon,startup,!launchafter\"") { UseShellExecute = false })!;
            await p.WaitForExitAsync(); Check("beta.1 installs", p.ExitCode == 0);
            Directory.CreateDirectory(data);
            File.WriteAllText(Path.Combine(data, "keep.txt"), "keep-me");
            File.WriteAllText(Path.Combine(data, "store.json"), "{\"schemaVersion\":6,\"items\":{},\"workspaces\":[]}");
            var storeHash = Hash(Path.Combine(data, "store.json"));
            Check("beta.1 is the installed version", FileVersionInfo.GetVersionInfo(Path.Combine(install, "StartApp.App.dll")).ProductVersion!.StartsWith("0.2.0-beta.1+sha."));
            Check("desktop shortcut present before update", File.Exists(desktopLink));
            using (var k = Registry.CurrentUser.OpenSubKey(RunKey)) Check("start-up entry present before update", k?.GetValue("CTW Launcher") is string);

            var running = Process.Start(new ProcessStartInfo(Path.Combine(install, "StartApp.App.exe")) { UseShellExecute = false })!;
            await Task.Delay(4000); Check("beta.1 app is running", !running.HasExited);

            // Product update path: verify the approved installer bytes, then run it silently over the running app.
            var offer = new ApprovedUpdate("0.2.0-beta.2", new string('a', 40), Hash(two), $"1/2/{new FileInfo(two).Length}/3", InstallerUpdateStager.Layout);
            var work = Path.Combine(local, "CTWLauncher", "updates");
            var staged = await InstallerUpdateStager.StageAsync(offer, new CopyTransport(two), work, null, CancellationToken.None);
            Check("installer verified and staged", File.Exists(staged.InstallerPath));
            // The app downloads with its own client, so the file carries no browser "downloaded from the internet" mark.
            Checks.Add(new { name = "OBSERVED: staged installer has Zone.Identifier (browser download mark)", ok = File.Exists(staged.InstallerPath + ":Zone.Identifier") });
            // A tampered download must be refused before anything runs.
            try { await InstallerUpdateStager.StageAsync(offer with { Sha256 = new string('0', 64) }, new CopyTransport(two), work, null, CancellationToken.None); Check("tampered installer refused", false); }
            catch (UpdatePackageVerificationException) { Check("tampered installer refused", true); }
            Check("still beta.1 before the installer runs", FileVersionInfo.GetVersionInfo(Path.Combine(install, "StartApp.App.dll")).ProductVersion!.StartsWith("0.2.0-beta.1+sha."));

            InstallerUpdateLauncher.Launch(staged, InstallerUpdateLauncher.CurrentDesktopShortcut(), InstallerUpdateLauncher.CurrentStartup(Path.Combine(install, "StartApp.App.exe")));
            var deadline = DateTime.UtcNow.AddMinutes(3); Process[] relaunched = [];
            while (DateTime.UtcNow < deadline)
            {
                await Task.Delay(2000);
                try
                {
                    var v = FileVersionInfo.GetVersionInfo(Path.Combine(install, "StartApp.App.dll")).ProductVersion!;
                    relaunched = Process.GetProcessesByName("StartApp.App");
                    if (v.StartsWith("0.2.0-beta.2+sha.") && relaunched.Length == 1 && relaunched[0].Id != running.Id) break;
                }
                catch (IOException) { }
            }
            Check("old running app was closed by the update", running.HasExited);
            Check("beta.2 is installed", FileVersionInfo.GetVersionInfo(Path.Combine(install, "StartApp.App.dll")).ProductVersion!.StartsWith("0.2.0-beta.2+sha."));
            Check($"app was relaunched (exactly one new instance; running now: {relaunched.Length}, ids {string.Join(",", relaunched.Select(r => r.Id))}, old id {running.Id})", relaunched.Length == 1 && relaunched[0].Id != running.Id);
            Check("uninstaller still present", Directory.GetFiles(install, "unins*.exe").Length > 0);
            using (var u = Registry.CurrentUser.OpenSubKey(Key)) Check("Windows app list shows beta.2", (u?.GetValue("DisplayVersion") as string) == "0.2.0-beta.2");
            Check("desktop shortcut kept", File.Exists(desktopLink));
            using (var k = Registry.CurrentUser.OpenSubKey(RunKey)) Check("start-up choice kept", k?.GetValue("CTW Launcher") is string);
            Check("user data file kept", File.ReadAllText(Path.Combine(data, "keep.txt")) == "keep-me");
            Check("store kept byte for byte", Hash(Path.Combine(data, "store.json")) == storeHash);
            foreach (var r in relaunched) { r.Kill(); await r.WaitForExitAsync(); }
            return 0;
        }
        catch (Exception e) { File.WriteAllText(Path.Combine(ev, "error.txt"), e.ToString()); return 1; }
        finally
        {
            File.WriteAllText(Path.Combine(ev, "checks.json"), JsonSerializer.Serialize(Checks, new JsonSerializerOptions { WriteIndented = true }));
            try { var log = Directory.GetFiles(Path.Combine(local, "CTWLauncher", "updates"), "setup.log", SearchOption.AllDirectories).FirstOrDefault(); if (log is not null) File.Copy(log, Path.Combine(ev, "setup.log"), true); } catch { }
        }
    }
}
