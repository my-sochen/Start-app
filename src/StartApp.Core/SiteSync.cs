namespace StartApp.Core;

/// <summary>Name rule for a synced site (approved 30.11): the site's own short name (og:site_name) if it has one, else the page
/// title cut at its first separator, else the domain name. Empty, bot-check and error titles are never accepted.</summary>
public static class SiteNaming
{
    private const int MaxTitleName = 40;
    private static readonly string[] Separators = { " | ", " - ", " – ", " — ", " · ", " • ", " :: ", ": " };
    private static readonly string[] Rejected =
    {
        "just a moment", "attention required", "access denied", "forbidden", "403", "404", "not found", "are you a robot", "are you human",
        "robot check", "verify you are human", "please wait", "checking your browser", "security check", "one more step", "error", "untitled"
    };

    public static string Choose(string? siteName, string? title, string address)
    {
        var og = Clean(siteName);
        if (og is not null) return og;
        var cut = CutTitle(Clean(title));
        if (cut is not null) return cut;
        return DomainName(address) ?? "";
    }

    public static bool IsAcceptable(string? name) => Clean(name) is not null;

    /// <summary>Host without a leading "www.", or null when the address is not an absolute http(s) address.</summary>
    public static string? DomainName(string address)
    {
        if (!Uri.TryCreate(address, UriKind.Absolute, out var uri) || (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps)) return null;
        var host = uri.IdnHost;
        return host.StartsWith("www.", StringComparison.OrdinalIgnoreCase) ? host[4..] : host;
    }

    private static string? Clean(string? text)
    {
        if (text is null) return null;
        var t = string.Join(" ", text.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries));
        if (t.Length == 0) return null;
        var lower = t.ToLowerInvariant();
        foreach (var bad in Rejected) if (lower == bad || lower.StartsWith(bad + "...") || lower.StartsWith(bad + "…") || (bad.Length > 5 && lower.StartsWith(bad))) return null;
        return t;
    }

    private static string? CutTitle(string? title)
    {
        if (title is null) return null;
        var cut = title.Length;
        foreach (var sep in Separators) { var i = title.IndexOf(sep, StringComparison.Ordinal); if (i > 0 && i < cut) cut = i; }
        var name = title[..cut].Trim();
        return name.Length == 0 || name.Length > MaxTitleName ? null : name;
    }
}

/// <summary>When a site is synced (approved 30.11): always when it has no icon or no name, again when the last sync is more than
/// 15 days old. The manual sync buttons ignore this and sync regardless.</summary>
public static class SiteSyncPolicy
{
    public static readonly TimeSpan Interval = TimeSpan.FromDays(15);

    public static bool NeedsSync(bool hasIcon, bool hasName, DateTime? lastSyncUtc, DateTime nowUtc) =>
        !hasIcon || !hasName || lastSyncUtc is null || nowUtc - lastSyncUtc.Value > Interval;
}

public enum DefaultBrowser { None, Edge, Chrome, Other }

/// <summary>"Open with default" for the sync means the browser Windows sets for links. Only Chrome and Edge have the extension;
/// any other default browser leaves the generic icon.</summary>
public static class DefaultBrowserPolicy
{
    public static DefaultBrowser FromExecutable(string? path)
    {
        if (string.IsNullOrWhiteSpace(path)) return DefaultBrowser.None;
        var file = path.Replace('/', '\\'); file = file[(file.LastIndexOf('\\') + 1)..];
        if (file.Equals("msedge.exe", StringComparison.OrdinalIgnoreCase)) return DefaultBrowser.Edge;
        if (file.Equals("chrome.exe", StringComparison.OrdinalIgnoreCase)) return DefaultBrowser.Chrome;
        return DefaultBrowser.Other;
    }

    public static bool CanSync(DefaultBrowser b) => b is DefaultBrowser.Edge or DefaultBrowser.Chrome;
}

/// <summary>What the browser extension found for one address. The name follows SiteNaming; icon decoding is the caller's job.</summary>
public sealed record SiteLookup(string Address, bool Reachable, int? Status, string? Title, string? SiteName, byte[]? Icon, string? IconMime, string? FinalAddress)
{
    /// <summary>A usable answer: the site responded with a success page. Error and bot-check pages (403, 404, 5xx) do not set name or icon.</summary>
    public bool IsGoodPage => Reachable && Status is >= 200 and < 300;
    public string Name => SiteNaming.Choose(IsGoodPage ? SiteName : null, IsGoodPage ? Title : null, Address);
}


/// <summary>What the last sync learned about one link item (kept beside the item, never in it, so user text is never replaced by it).
/// IconFile is a file name inside the app's site-icons folder; null = no icon (the generic globe shows).</summary>
public sealed class SiteSyncRecord
{
    public string? Name { get; set; }
    public string? IconFile { get; set; }
    public DateTime SyncedAtUtc { get; set; }
    /// <summary>False when the site could not be reached at the last sync (the typed address and globe stay; the user decides).</summary>
    public bool Reachable { get; set; }
}
