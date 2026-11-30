namespace StartApp.Core;

/// <summary>One open browser tab as the extension reports it (committed address, never a half-typed one).</summary>
public sealed record BrowserTabInfo(int WindowId, string Url, bool Incognito);

/// <summary>Turns the extension's tab list into capture items with the same rules and the same duplicate handling as the address-bar
/// scan: only real http(s) sites, one item per address within a browser window, host as the name, the browser path kept.</summary>
public static class ExtensionTabCapture
{
    public static IReadOnlyList<CapturedItem> Build(IEnumerable<BrowserTabInfo> tabs, string? browserPath, bool exactEvidence)
    {
        var items = new List<CapturedItem>();
        var seen = new HashSet<(int, string)>();
        foreach (var tab in tabs)
        {
            if (tab.Incognito) continue;                       // private windows are never captured
            var site = exactEvidence ? (ExactObservedUrl.Key(tab.Url) is null ? null : tab.Url) : CaptureRules.SiteFromAddressText(tab.Url);
            if (site is null) continue;                        // new-tab pages, edge:// pages, files and the like
            if (!seen.Add((tab.WindowId, site))) continue;     // same address twice in one window: once
            var host = Uri.TryCreate(site, UriKind.Absolute, out var u) ? u.Host : site;
            items.Add(new CapturedItem(ItemType.Link, host, site, browserPath));
        }
        return items;
    }
}
