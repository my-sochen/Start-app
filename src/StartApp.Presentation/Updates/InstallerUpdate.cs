using System.Diagnostics;
using System.Security.Cryptography;

namespace StartApp.Presentation;

/// <summary>A verified beta installer, downloaded and ready to run. Never run before the
/// size, sha256, name and executable-header checks pass.</summary>
public sealed record StagedInstaller(string Version, string InstallerPath);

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
            await using (var input = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 81920, FileOptions.Asynchronous))
                hash = Convert.ToHexStringLower(await SHA256.HashDataAsync(input, cancellationToken).ConfigureAwait(false));
            if (!string.Equals(hash, update.Sha256, StringComparison.OrdinalIgnoreCase))
                throw new UpdatePackageVerificationException("Installer hash does not match the approved record.");
            var head = new byte[2];
            await using (var input = File.OpenRead(path)) { if (await input.ReadAsync(head, cancellationToken).ConfigureAwait(false) != 2 || head[0] != 0x4D || head[1] != 0x5A) throw new UpdatePackageVerificationException("Installer is not a Windows executable."); }
            return new StagedInstaller(update.Version, path);
        }
        catch
        {
            try { if (Directory.Exists(dir)) Directory.Delete(dir, true); } catch (IOException) { } catch (UnauthorizedAccessException) { }
            throw;
        }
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

    public static bool CurrentStartup()
    {
        if (!OperatingSystem.IsWindows()) return false;
        using var key = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run");
        return key?.GetValue("CTW Launcher") is string;
    }

    /// <summary>Starts the installer detached. The caller closes the app right after.</summary>
    public static void Launch(StagedInstaller staged, bool desktopShortcut, bool startup)
    {
        var log = Path.Combine(Path.GetDirectoryName(staged.InstallerPath)!, "setup.log");
        var info = new ProcessStartInfo(staged.InstallerPath, BuildArguments(desktopShortcut, startup, log)) { UseShellExecute = false, CreateNoWindow = true };
        using var process = Process.Start(info) ?? throw new InvalidOperationException("Installer launch failed");
    }
}
