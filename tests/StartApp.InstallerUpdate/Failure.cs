using System.Diagnostics;
using System.Security.Cryptography;
using System.Text.Json;
using Microsoft.Win32;
using StartApp.Presentation;

// Real Windows scenario: the installer starts, closes the running app, and then CANNOT finish
// (one file it must replace is held open, exclusively, by another program). We observe what the
// user is left with. Observations are recorded as facts; only data loss fails the run.
static class Failure
{
    static readonly List<object> Obs = [];
    static string Prog = "";
    static void Note(string name, object value) { Obs.Add(new { name, value }); if (Prog != "") try { File.AppendAllText(Prog, DateTime.UtcNow.ToString("HH:mm:ss") + " " + name + ": " + JsonSerializer.Serialize(value) + "\n"); } catch { } }
    static string Hash(string p) => Convert.ToHexStringLower(SHA256.HashData(File.ReadAllBytes(p)));
    const string Key = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\{B7E4A1C2-5F3D-4E8A-9C60-2D1F8A5B3E77}_is1";
    static string Ver(string install) { try { return FileVersionInfo.GetVersionInfo(Path.Combine(install, "StartApp.App.dll")).ProductVersion ?? "?"; } catch (Exception e) { return "unreadable: " + e.GetType().Name; } }

    public static async Task<int> Run(string outDir, string ev, string payloadOld, string payloadNew)
    {
        var local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        var install = Path.Combine(local, "Programs", "StartApp");
        var data = Path.Combine(local, "CTWLauncher");
        Prog = Path.Combine(ev, "failure-progress.txt"); File.AppendAllText(Prog, "start\n");
        var failed = false;
        Process? hold = null;
        try
        {
            var one = Directory.GetFiles(outDir, "CTW-Launcher-Setup-0.2.0-beta.1.exe").Single();
            var two = Directory.GetFiles(outDir, "CTW-Launcher-Setup-0.2.0-beta.2.exe").Single();
            // A program file that differs between the two versions. It is held AFTER the app is closed, which is
            // exactly the state the installer meets when another program (antivirus, backup, indexer) has it open.
            // The app's own program file: the first one the installer must replace (the first test proved beta.2 replaces it).
            var target = "StartApp.App.dll";
            Note("file held open", target);
            var p = Process.Start(new ProcessStartInfo(one, "/VERYSILENT /NORESTART /TASKS=\"desktopicon,startup,!launchafter\"") { UseShellExecute = false })!;
            await p.WaitForExitAsync(); if (p.ExitCode != 0) throw new Exception("beta.1 install failed");
            Directory.CreateDirectory(data);
            File.WriteAllText(Path.Combine(data, "keep.txt"), "keep-me");
            var running = Process.Start(new ProcessStartInfo(Path.Combine(install, "StartApp.App.exe")) { UseShellExecute = false })!;
            await Task.Delay(4000);
            Note("beta.1 running before update", !running.HasExited);
            var offer = new ApprovedUpdate("0.2.0-beta.2", new string('a', 40), Hash(two), $"1/2/{new FileInfo(two).Length}/3", InstallerUpdateStager.Layout);
            var work = Path.Combine(data, "updates");
            var staged = await InstallerUpdateStager.StageAsync(offer, new CopyTransport(two), work, null, CancellationToken.None);
            // The product closes itself right after launching the installer; here the app is closed first, then the file is held.
            running.Kill(); await running.WaitForExitAsync(); await Task.Delay(1000);
            // A separate program holds the file (like antivirus or a backup tool would); this test program holds nothing,
            // so the installer cannot close it as a side effect.
            var holdPath = Path.Combine(install, target!).Replace("'", "''");
            hold = Process.Start(new ProcessStartInfo("pwsh", "-NoProfile -Command \"$f=[IO.File]::Open('" + holdPath + "','Open','ReadWrite','None'); Start-Sleep 900\"") { UseShellExecute = false, CreateNoWindow = true })!;
            await Task.Delay(4000);
            Note("holder program running", !hold.HasExited);
            InstallerUpdateLauncher.Launch(staged, true, true);
            var deadline = DateTime.UtcNow.AddMinutes(3); var setupGone = false;
            while (DateTime.UtcNow < deadline)
            {
                await Task.Delay(2000);
                if (Process.GetProcesses().All(x => !x.ProcessName.StartsWith("CTW-Launcher-Setup", StringComparison.OrdinalIgnoreCase) && !x.ProcessName.StartsWith("is-", StringComparison.OrdinalIgnoreCase))) { setupGone = true; break; }
            }
            Note("installer process ended by itself within 3 minutes", setupGone);
            await Task.Delay(3000);
            Note("holder program still alive after installer ran (false = installer closed it)", !hold.HasExited);
            Note("app running after the failed update (user would see)", Process.GetProcessesByName("StartApp.App").Length);
            Note("version on disk while the file is still held", Ver(install));
            Note("uninstaller present", Directory.Exists(install) && Directory.GetFiles(install, "unins*.exe").Length > 0);
            using (var u = Registry.CurrentUser.OpenSubKey(Key)) Note("Windows app list version", u?.GetValue("DisplayVersion") as string ?? "(entry missing)");
            Note("desktop shortcut kept", File.Exists(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), "CTW Launcher.lnk")));
            Note("user data kept", File.Exists(Path.Combine(data, "keep.txt")) && File.ReadAllText(Path.Combine(data, "keep.txt")) == "keep-me");
            if (!(File.Exists(Path.Combine(data, "keep.txt")) && File.ReadAllText(Path.Combine(data, "keep.txt")) == "keep-me")) failed = true;
            var log = Directory.GetFiles(work, "setup.log", SearchOption.AllDirectories).FirstOrDefault();
            if (log is not null)
            {
                File.Copy(log, Path.Combine(ev, "failure-setup.log"), true);
                var lines = File.ReadAllLines(log);
                Note("installer log: lines mentioning errors, rollback or exit", lines.Where(l => l.Contains("rror", StringComparison.OrdinalIgnoreCase) || l.Contains("roll", StringComparison.OrdinalIgnoreCase) || l.Contains("Exit code", StringComparison.OrdinalIgnoreCase) || l.Contains("Setup is stopping", StringComparison.OrdinalIgnoreCase) || l.Contains("Failed", StringComparison.OrdinalIgnoreCase)).Take(25).ToArray());
            }
            else Note("installer log present", false);
            // Recovery: release the file and try to start the app as the user would.
            try { hold.Kill(true); await hold.WaitForExitAsync(); } catch { } hold = null;
            var again = Process.Start(new ProcessStartInfo(Path.Combine(install, "StartApp.App.exe")) { UseShellExecute = false });
            await Task.Delay(5000);
            Note("app starts again after the file is released", again is not null && !again.HasExited);
            Note("version after restart", Ver(install));
            foreach (var r in Process.GetProcessesByName("StartApp.App")) { try { r.Kill(); } catch { } }
            // A second attempt now that nothing is held: the update should complete.
            var staged2 = await InstallerUpdateStager.StageAsync(offer, new CopyTransport(two), work, null, CancellationToken.None);
            InstallerUpdateLauncher.Launch(staged2, true, true);
            var d2 = DateTime.UtcNow.AddMinutes(3); var done = false;
            while (DateTime.UtcNow < d2) { await Task.Delay(2000); if (Ver(install).StartsWith("0.2.0-beta.2+sha.") && Process.GetProcessesByName("StartApp.App").Length == 1) { done = true; break; } }
            Note("retry after the file is released reaches beta.2 and relaunches", done);
            if (!done) failed = true;
            foreach (var r in Process.GetProcessesByName("StartApp.App")) { try { r.Kill(); } catch { } }
            return failed ? 1 : 0;
        }
        catch (Exception e) { File.WriteAllText(Path.Combine(ev, "failure-error.txt"), e.ToString()); return 1; }
        finally
        {
            try { hold?.Kill(true); } catch { }
            File.WriteAllText(Path.Combine(ev, "failure-observations.json"), JsonSerializer.Serialize(Obs, new JsonSerializerOptions { WriteIndented = true }));
        }
    }
}
