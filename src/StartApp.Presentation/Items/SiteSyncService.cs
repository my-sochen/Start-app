using StartApp.Core;
namespace StartApp.Presentation;

public enum SiteSyncState { Done, NoSupportedBrowser, BrowserClosed, ExtensionMissing }
public sealed record SiteSyncReport(SiteSyncState State, int Considered, int Synced, int Unreachable, int Skipped);

/// <summary>One open connection to the browser extension.</summary>
public interface ISiteLookupSession : IAsyncDisposable { Task<SiteLookup?> Lookup(string address); }

/// <summary>Everything the sync needs from Windows: the default browser, a connection to the extension (optionally starting the
/// browser), and the icon files.</summary>
public interface ISiteSyncEnvironment
{
    DefaultBrowser DefaultBrowser { get; }
    /// <summary>The default browser is running right now (with or without the extension).</summary>
    bool BrowserRunning { get; }
    /// <summary>Null = the extension is not reachable (browser closed, or it could not be started).</summary>
    Task<ISiteLookupSession?> Connect(bool startBrowserIfClosed);
    /// <summary>Stores the icon and returns its file name, or null when it cannot be used.</summary>
    string? SaveIcon(byte[] bytes, string? mime);
    bool IconExists(string file);
    /// <summary>The extension answers right now (browser open with the extension). Never starts the browser.</summary>
    Task<bool> ExtensionReachable() => Task.FromResult(false);
}

/// <summary>Sync of link items through the browser extension (approved 30.11): sites with no icon or no name are always tried,
/// others again after 15 days, and the manual buttons sync regardless. A synced name only replaces a name that was automatic
/// (empty, the address, its domain, or an earlier synced name), so text the user typed is never overwritten.</summary>
public sealed class SiteSyncService(IStoreRepository repo, ISiteSyncEnvironment env, Func<DateTime>? utcNow = null)
{
    private const int MaxParallel = 8;
    private readonly Func<DateTime> _now = utcNow ?? (() => DateTime.UtcNow);

    public Task<bool> ExtensionReachable() => env.ExtensionReachable();

    public static bool IsSyncable(Item item) => item.Type == ItemType.Link && ItemIconPolicy.WebIconAddress(item.Target) is not null;

    /// <summary>Link items the automatic rule would sync now (used at app start).</summary>
    public IReadOnlyList<string> DueItemIds(Store store) => store.Items.Values.Where(IsSyncable).Where(i => IsDue(store, i)).Select(i => i.Id).ToList();

    private bool IsDue(Store store, Item item)
    {
        store.SiteSync.TryGetValue(item.Id, out var rec);
        var hasIcon = rec?.IconFile is { } f && env.IconExists(f);
        return SiteSyncPolicy.NeedsSync(hasIcon, !string.IsNullOrWhiteSpace(rec?.Name), rec?.SyncedAtUtc, _now());
    }

    /// <param name="itemIds">Null = every link item. force = manual button: ignore the 15-day rule.</param>
    public async Task<SiteSyncReport> Sync(IReadOnlyCollection<string>? itemIds, bool force, bool startBrowserIfClosed)
    {
        var store = repo.Load();
        var all = store.Items.Values.Where(i => IsSyncable(i) && (itemIds is null || itemIds.Contains(i.Id))).ToList();
        var due = force ? all : all.Where(i => IsDue(store, i)).ToList();
        if (due.Count == 0) return new(SiteSyncState.Done, all.Count, 0, 0, all.Count);
        if (!DefaultBrowserPolicy.CanSync(env.DefaultBrowser)) return new(SiteSyncState.NoSupportedBrowser, all.Count, 0, 0, 0);
        await using var session = await env.Connect(startBrowserIfClosed);
        // No connection: the browser is closed (ask to open it), or it is open / was just started but has no CTW Launcher extension (optional, never an error).
        if (session is null) return new(startBrowserIfClosed || env.BrowserRunning ? SiteSyncState.ExtensionMissing : SiteSyncState.BrowserClosed, all.Count, 0, 0, 0);

        var gate = new SemaphoreSlim(MaxParallel);
        var results = await Task.WhenAll(due.Select(async item =>
        {
            await gate.WaitAsync();
            try { return (item, lookup: await session.Lookup(item.Target)); }
            finally { gate.Release(); }
        }));

        var icons = results.ToDictionary(r => r.item.Id, r => r.lookup?.Icon is { Length: > 0 } b ? env.SaveIcon(b, r.lookup.IconMime) : null);
        var now = _now(); int synced = 0, unreachable = 0;
        repo.Mutate(c =>
        {
            foreach (var key in c.Store.SiteSync.Keys.Where(k => !c.Store.Items.ContainsKey(k)).ToList()) c.Store.SiteSync.Remove(key);
            foreach (var (item, lookup) in results)
            {
                if (!c.Store.Items.TryGetValue(item.Id, out var current) || current.Target != item.Target) continue; // changed while syncing
                c.Store.SiteSync.TryGetValue(item.Id, out var old);
                var rec = old ?? new SiteSyncRecord();
                rec.SyncedAtUtc = now;
                if (lookup is null || !lookup.Reachable) { rec.Reachable = false; unreachable++; c.Store.SiteSync[item.Id] = rec; continue; }
                rec.Reachable = true; synced++;
                var name = lookup.Name;
                if (SiteNaming.IsAcceptable(name) && IsAutomaticName(current, old))
                    c.Store.Items[item.Id] = current with { Name = name };
                if (lookup.IsGoodPage || old?.Name is null) rec.Name = name;
                if (icons[item.Id] is { } file) rec.IconFile = file;
                c.Store.SiteSync[item.Id] = rec;
            }
        });
        return new(SiteSyncState.Done, all.Count, synced, unreachable, all.Count - due.Count);
    }

    /// <summary>The user's own text is never replaced: only an automatic name is.</summary>
    public static bool IsAutomaticName(Item item, SiteSyncRecord? previous)
    {
        var n = item.Name.Trim();
        return n.Length == 0 || n == item.Target || n == SiteNaming.DomainName(item.Target) || n == ("www." + SiteNaming.DomainName(item.Target)) || (previous?.Name is { } p && n == p);
    }
}
