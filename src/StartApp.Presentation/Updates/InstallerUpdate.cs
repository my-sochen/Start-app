using System.Diagnostics;
using System.Security.Cryptography;

namespace StartApp.Presentation;

/// <summary>A verified beta installer, downloaded and ready to run. Never run before the
/// size, sha256, name and executable-header checks pass.</summary>
public sealed record StagedInstaller(string Version, string InstallerPath, string? Sha256 = null);

/// <summary>Beta installer-only update (layout installer-v1). The offer still comes only
/// from the approved notice source; this type only downloads and verifies the exact approved
/// installer bytes. It never extracts anything and never touches the install folder.</summary>
public static class InstallerUpdateStager
{
    public const string Layout = "installer-v1";
    public static string InstallerName(string version) => "CTW-Launcher-Setup-" + version + ".exe";

    public static async Task<StagedInstaller> StageAsync(ApprovedUpdate update, IUpdatePackageTransport transport, string workRoot, IProgress<int>? progress, CancellationToken cancellationToken)
    {
        if (update.Layout != Layout || UpdateVersion.Parse(update.Version)?.Beta is null)
            throw new UpdatePackageVerificationException("Not an approved beta installer offer.");
        CleanupOld(workRoot, TimeSpan.FromDays(1));
        var dir = Path.Combine(workRoot, "installer-" + Guid.NewGuid().ToString("N"));
        var path = Path.Combine(dir, InstallerName(update.Version));
        Directory.CreateDirectory(dir);
        try
        {
            await transport.DownloadAsync(update, path, progress, cancellationToken).ConfigureAwait(false);
            var parts = (update.PublicationIdentity ?? "").Split('/');
            if (parts.Length != 4 || !long.TryParse(parts[2], System.Globalization.NumberStyles.None, System.Globalization.CultureInfo.InvariantCulture, out var size) || size <= 0)
                throw new UpdatePackageVerificationException("Approved record has no installer size.");
            if (new FileInfo(path).Length != size) throw new UpdatePackageVerificationException("Installer size does not match the approved record.");
            string hash;
            // The hash check has its own bound, so a slow disk is reported as a verification failure and not as a slow download.
            using var hashLimit = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken); hashLimit.CancelAfter(TimeSpan.FromMinutes(2));
            try
            {
                await using var input = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 81920, FileOptions.Asynchronous);
                hash = Convert.ToHexStringLower(await SHA256.HashDataAsync(input, hashLimit.Token).ConfigureAwait(false));
            }
            catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
            { throw new UpdatePackageVerificationException("Installer hash check took too long."); }
            if (!string.Equals(hash, update.Sha256, StringComparison.OrdinalIgnoreCase))
                throw new UpdatePackageVerificationException("Installer hash does not match the approved record.");
            var head = new byte[2];
            await using (var input = File.OpenRead(path)) { if (await input.ReadAsync(head, cancellationToken).ConfigureAwait(false) != 2 || head[0] != 0x4D || head[1] != 0x5A) throw new UpdatePackageVerificationException("Installer is not a Windows executable."); }
            return new StagedInstaller(update.Version, path, hash);
        }
        catch
        {
            try { if (Directory.Exists(dir)) Directory.Delete(dir, true); } catch (IOException) { } catch (UnauthorizedAccessException) { }
            throw;
        }
    }

    /// <summary>Removes staged installer folders from earlier updates (the running installer cannot delete its own folder).</summary>
    public static void CleanupOld(string workRoot, TimeSpan olderThan)
    {
        try
        {
            if (!Directory.Exists(workRoot)) return;
            foreach (var old in Directory.EnumerateDirectories(workRoot, "installer-*"))
                try { if (DateTime.UtcNow - Directory.GetLastWriteTimeUtc(old) > olderThan) Directory.Delete(old, true); } catch (IOException) { } catch (UnauthorizedAccessException) { }
        }
        catch (IOException) { } catch (UnauthorizedAccessException) { }
    }
}

/// <summary>Runs the verified installer silently, per-user (no admin prompt), over the running
/// install. User data lives in a separate folder the installer never touches. The user's
/// current shortcut and start-up choices are passed back so an update does not reset them.</summary>
public static class InstallerUpdateLauncher
{
    public static string BuildArguments(bool desktopShortcut, bool startup, string logPath)
    {
        var tasks = new List<string>();
        if (desktopShortcut) tasks.Add("desktopicon");
        if (startup) tasks.Add("startup");
        return "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /CLOSEAPPLICATIONS /RELAUNCH=1 /LOG=\"" + logPath + "\" /TASKS=\"" + string.Join(",", tasks) + "\"";
    }

    public static bool CurrentDesktopShortcut() =>
        File.Exists(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), "CTW Launcher.lnk"));

    public static bool CurrentStartup(string? selfPath = null)
    {
        if (!OperatingSystem.IsWindows()) return false;
        using var key = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run");
        // Only an entry that starts this install counts; an entry pointing at another copy is not ours to carry over.
        // selfPath: callers other than the app itself (the end-to-end update test) pass the installed app path.
        return key?.GetValue("CTW Launcher") is string value && ((selfPath ?? Environment.ProcessPath) is not { } self || value.Contains(self, StringComparison.OrdinalIgnoreCase));
    }

    /// <summary>Starts the installer detached. The caller closes the app right after.</summary>
    public static void Launch(StagedInstaller staged, bool desktopShortcut, bool startup)
    {
        // Re-check the bytes right before starting them: the file sat on disk since it was verified.
        if (staged.Sha256 is not null)
        {
            using var input = new FileStream(staged.InstallerPath, FileMode.Open, FileAccess.Read, FileShare.Read);
            if (!string.Equals(Convert.ToHexStringLower(SHA256.HashData(input)), staged.Sha256, StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("Installer changed after it was verified.");
        }
        var log = Path.Combine(Path.GetDirectoryName(staged.InstallerPath)!, "setup.log");
        var info = new ProcessStartInfo(staged.InstallerPath, BuildArguments(desktopShortcut, startup, log)) { UseShellExecute = false, CreateNoWindow = true };
        using var process = Process.Start(info) ?? throw new InvalidOperationException("Installer launch failed");
    }
}
