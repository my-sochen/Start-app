using StartApp.Core;
using StartApp.Platform.Windows;

namespace StartApp.App;

/// <summary>Capture of open sites. When the optional Edge extension is connected, Edge's tabs come from the extension (all windows, no
/// tab switching) and any other browser is still read through its address bar. When the extension is not connected, or does not answer,
/// everything is read the way it always was. The result list and its duplicate handling are the same either way.</summary>
public sealed class ExtensionFirstBrowserCapturer : ICooperativeCapturer
{
    private const string EdgeProcess = "msedge";
    private readonly bool _exact;
    private readonly Func<CancellationToken, Task<IReadOnlyList<BrowserTabInfo>?>> _edgeTabs;
    public ExtensionFirstBrowserCapturer(bool exactEvidence = false) : this(exactEvidence, ReadEdgeTabs) { }
    internal ExtensionFirstBrowserCapturer(bool exactEvidence, Func<CancellationToken, Task<IReadOnlyList<BrowserTabInfo>?>> edgeTabs) { _exact = exactEvidence; _edgeTabs = edgeTabs; }

    public CaptureScan Scan() => Scan(CancellationToken.None);
    public CaptureScan Scan(CancellationToken cancellationToken)
    {
        IReadOnlyList<BrowserTabInfo>? tabs = null;
        try { tabs = _edgeTabs(cancellationToken).GetAwaiter().GetResult(); }
        catch (Exception e) when (e is System.IO.IOException or InvalidOperationException or TimeoutException or System.ComponentModel.Win32Exception) { tabs = null; }
        cancellationToken.ThrowIfCancellationRequested();
        if (tabs is null) return new BrowserAddressBarCapturer(_exact).Scan(cancellationToken);    // no extension: the existing method, unchanged
        var items = new List<CapturedItem>(ExtensionTabCapture.Build(tabs, EdgePath(), _exact));
        var rest = new BrowserAddressBarCapturer(_exact, new HashSet<string>(StringComparer.OrdinalIgnoreCase) { EdgeProcess }).Scan(cancellationToken);
        items.AddRange(rest.Items);
        var notes = new List<string>(rest.Notes) { "Edge tabs were read through the Start-app extension, without switching tabs" };
        return new CaptureScan(items, notes);
    }

    private static async Task<IReadOnlyList<BrowserTabInfo>?> ReadEdgeTabs(CancellationToken token)
    {
        if (!System.Diagnostics.Process.GetProcessesByName(EdgeProcess).Any()) return null;       // Edge not running: nothing to ask
        var session = await SiteBridgeSession.TryConnect(500);
        if (session is null) return null;
        try
        {
            if (!await session.Ping(1500)) return null;
            return await session.Tabs(8000);
        }
        finally { await session.DisposeAsync(); }
    }

    private static string? EdgePath()
    {
        foreach (var p in System.Diagnostics.Process.GetProcessesByName(EdgeProcess))
        {
            try { var f = p.MainModule?.FileName; if (!string.IsNullOrEmpty(f)) return f; }
            catch (Exception e) when (e is System.ComponentModel.Win32Exception or InvalidOperationException) { }
            finally { p.Dispose(); }
        }
        return null;
    }
}
