using System.Diagnostics;
using System.IO;
using System.Security.Cryptography;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using StartApp.Core;
using StartApp.Platform.Windows;
using StartApp.Presentation;

namespace StartApp.App;

/// <summary>Windows side of the site sync: the browser Windows uses for links, the connection to the browser extension (starting the
/// browser minimized when the user pressed a sync button), and the stored icon files.
/// POC: the extension and its helper are prepared outside the app; STARTAPP_SITESYNC_BROWSER_ARGS adds browser arguments (for the test machine).</summary>
internal sealed class WindowsSiteSyncEnvironment(string iconDir) : ISiteSyncEnvironment
{
    private const int StartWaitSeconds = 25;
    private static string? DefaultExe() { var e = WindowsProtocolAssociations.ExecutableFor("https"); return string.IsNullOrWhiteSpace(e) ? null : e; }
    public DefaultBrowser DefaultBrowser => DefaultBrowserPolicy.FromExecutable(DefaultExe());
    public bool BrowserRunning
    {
        get
        {
            var exe = DefaultExe(); if (exe is null) return false;
            try { return Process.GetProcessesByName(Path.GetFileNameWithoutExtension(exe)).Length > 0; }
            catch (Exception e) when (e is InvalidOperationException or System.ComponentModel.Win32Exception) { return false; }
        }
    }

    public async Task<bool> ExtensionReachable()
    {
        var session = await SiteBridgeSession.TryConnect(400);
        if (session is null) return false;
        try { return await session.Ping(1500); } finally { await session.DisposeAsync(); }
    }

    public async Task<ISiteLookupSession?> Connect(bool startBrowserIfClosed)
    {
        var session = await SiteBridgeSession.TryConnect(500);
        if (session is null && startBrowserIfClosed && DefaultExe() is { } exe && File.Exists(exe))
        {
            var psi = new ProcessStartInfo(exe) { UseShellExecute = false };
            psi.ArgumentList.Add("--start-minimized");
            foreach (var a in (Environment.GetEnvironmentVariable("STARTAPP_SITESYNC_BROWSER_ARGS") ?? "").Split('|', StringSplitOptions.RemoveEmptyEntries)) psi.ArgumentList.Add(a);
            psi.ArgumentList.Add("about:blank");
            try { using var p = Process.Start(psi); }
            catch (Exception e) when (e is System.ComponentModel.Win32Exception or InvalidOperationException) { return null; }
            var until = DateTime.UtcNow.AddSeconds(StartWaitSeconds);
            while (session is null && DateTime.UtcNow < until) { await Task.Delay(400); MinimizeStartedBrowserWindows(); session = await SiteBridgeSession.TryConnect(300); }
            for (var i = 0; i < 5; i++) { MinimizeStartedBrowserWindows(); await Task.Delay(300); }
        }
        if (session is null) return null;
        if (!await session.Ping()) { await session.DisposeAsync(); return null; }
        return new Session(session);
    }

    /// <summary>The browser we start only needs to run: its blank window is minimized without taking focus. Only windows titled "about:blank" of the browser
    /// process are touched, never a window the user opened.</summary>
    private static void MinimizeStartedBrowserWindows()
    {
        try
        {
            var ids = Process.GetProcesses().Where(p => p.ProcessName is "msedge" or "chrome").Select(p => (uint)p.Id).ToHashSet();
            EnumWindows((h, _) =>
            {
                if (!IsWindowVisible(h) || IsIconic(h)) return true;
                GetWindowThreadProcessId(h, out var pid);
                if (!ids.Contains(pid)) return true;
                var title = new System.Text.StringBuilder(256); GetWindowText(h, title, title.Capacity);
                if (title.ToString().StartsWith("about:blank", StringComparison.OrdinalIgnoreCase)) ShowWindow(h, 7 /* SW_SHOWMINNOACTIVE */);
                return true;
            }, IntPtr.Zero);
        }
        catch (Exception e) when (e is InvalidOperationException or System.ComponentModel.Win32Exception) { }
    }
    private delegate bool EnumProc(IntPtr h, IntPtr l);
    [System.Runtime.InteropServices.DllImport("user32.dll")] private static extern bool EnumWindows(EnumProc cb, IntPtr l);
    [System.Runtime.InteropServices.DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr h);
    [System.Runtime.InteropServices.DllImport("user32.dll")] private static extern bool IsIconic(IntPtr h);
    [System.Runtime.InteropServices.DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [System.Runtime.InteropServices.DllImport("user32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode)] private static extern int GetWindowText(IntPtr h, System.Text.StringBuilder t, int n);
    [System.Runtime.InteropServices.DllImport("user32.dll")] private static extern bool ShowWindow(IntPtr h, int cmd);

    public string? SaveIcon(byte[] bytes, string? mime)
    {
        if (bytes.Length is 0 or > 262144) return null;
        var ext = mime is not null && mime.Contains("png", StringComparison.OrdinalIgnoreCase) ? "png" : mime is not null && (mime.Contains("jpeg", StringComparison.OrdinalIgnoreCase) || mime.Contains("jpg", StringComparison.OrdinalIgnoreCase)) ? "jpg" : mime is not null && mime.Contains("gif", StringComparison.OrdinalIgnoreCase) ? "gif" : "ico";
        var name = Convert.ToHexString(SHA256.HashData(bytes))[..20].ToLowerInvariant() + "." + ext;
        try { Directory.CreateDirectory(iconDir); var path = Path.Combine(iconDir, name); if (!File.Exists(path)) File.WriteAllBytes(path, bytes); return name; }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return null; }
    }

    public bool IconExists(string file) => !string.IsNullOrEmpty(file) && file == Path.GetFileName(file) && File.Exists(Path.Combine(iconDir, file));

    private sealed class Session(SiteBridgeSession inner) : ISiteLookupSession
    {
        public Task<SiteLookup?> Lookup(string address) => inner.Lookup(address);
        public ValueTask DisposeAsync() => inner.DisposeAsync();
    }
}

/// <summary>Synced site icons by the same address the icon loader uses (the site's origin), so every place that shows an icon sees them.</summary>
internal static class SiteIconRegistry
{
    private static readonly object Gate = new();
    private static Dictionary<string, string> _byAddress = new();
    private static string _dir = "";
    public static event Action? Changed;

    public static void Refresh(Store store, string iconDir)
    {
        var map = new Dictionary<string, string>();
        foreach (var (id, rec) in store.SiteSync)
            if (rec.IconFile is { Length: > 0 } f && store.Items.TryGetValue(id, out var item) && ItemIconPolicy.WebIconAddress(item.Target) is { } address && f == Path.GetFileName(f))
                map[address] = f;
        lock (Gate) { _byAddress = map; _dir = iconDir; }
        Changed?.Invoke();
    }

    public static string? PathFor(string webIconAddress)
    {
        lock (Gate) return _byAddress.TryGetValue(webIconAddress, out var f) ? Path.Combine(_dir, f) : null;
    }

    public static ImageSource? Load(string webIconAddress)
    {
        if (PathFor(webIconAddress) is not { } path || !File.Exists(path)) return null;
        try
        {
            using var stream = new MemoryStream(File.ReadAllBytes(path));
            var image = new BitmapImage(); image.BeginInit(); image.CacheOption = BitmapCacheOption.OnLoad; image.DecodePixelWidth = 20; image.StreamSource = stream; image.EndInit(); image.Freeze(); return image;
        }
        catch (Exception e) when (e is IOException or NotSupportedException or InvalidOperationException or UnauthorizedAccessException or FileFormatException) { return null; }
    }
}
