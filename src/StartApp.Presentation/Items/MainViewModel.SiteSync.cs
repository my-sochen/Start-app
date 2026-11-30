using System.Windows.Input;
using StartApp.Core;
namespace StartApp.Presentation;

/// <summary>Sync of site names and icons through the browser extension: one button per site item, one for all sites, and the
/// automatic pass at start (only sites with no icon or no name, or last synced more than 15 days ago).</summary>
public sealed partial class MainViewModel
{
    /// <summary>Set by the app once the Windows side exists. Null = sync is not available (tests, other builds).</summary>
    public SiteSyncService? SiteSync { get; set; }
    public ICommand SyncSiteCommand { get; private set; } = null!;
    public ICommand SyncAllSitesCommand { get; private set; } = null!;
    private bool _siteSyncRunning;
    public bool SiteSyncRunning { get => _siteSyncRunning; private set { Set(ref _siteSyncRunning, value); RaiseCommands(); } }
    /// <summary>Raised after a sync changed stored icons, so icons already on screen reload.</summary>
    public event Action? SiteIconsChanged;

    private void InitSiteSyncCommands()
    {
        SyncSiteCommand = Cmd(async p => { if (p is ItemRow row) await RunSiteSync(new[] { row.ItemId }, force: true, startBrowser: true); }, p => SiteSync is not null && !SiteSyncRunning && !ReadOnly && p is ItemRow { Type: "Link" });
        SyncAllSitesCommand = Cmd(async _ => await RunSiteSync(null, force: true, startBrowser: true), _ => SiteSync is not null && !SiteSyncRunning && !ReadOnly);
    }

    /// <summary>The automatic pass at app start. Never starts the browser by itself: a closed browser only gives the notice.</summary>
    public Task SyncDueSitesAtStart() => SiteSync is null || ReadOnly ? Task.CompletedTask : RunSiteSync(SiteSync.DueItemIds(_repo.Load()), force: false, startBrowser: false, quietWhenNothingToDo: true);

    private async Task RunSiteSync(IReadOnlyCollection<string>? ids, bool force, bool startBrowser, bool quietWhenNothingToDo = false)
    {
        if (SiteSync is null || SiteSyncRunning) return;
        if (ids is { Count: 0 } && quietWhenNothingToDo) return;
        SiteSyncRunning = true;
        try
        {
            ShowToast("מסנכרן אתרים…", false);
            var report = await SiteSync.Sync(ids, force, startBrowser);
            Show(_repo.Load()); if (InAllItems) RefreshAllItems(); SiteIconsChanged?.Invoke();
            ShowToast(SiteSyncMessage(report), report.State != SiteSyncState.Done);
        }
        catch (Exception e) when (e is IOException or InvalidOperationException or UnauthorizedAccessException or StoreLockedException)
        { ShowToast("הסנכרון נכשל. הנתונים לא השתנו.", true, e.Message); }
        finally { SiteSyncRunning = false; }
    }

    public static string SiteSyncMessage(SiteSyncReport r) => r.State switch
    {
        SiteSyncState.NoSupportedBrowser => "הדפדפן המוגדר כברירת מחדל אינו Chrome או Edge, לכן האייקונים נשארים כלליים.",
        SiteSyncState.BrowserClosed => "כדי לסנכרן אתרים הדפדפן צריך להיות פתוח. פתחו את הדפדפן ונסו שוב.",
        _ when r.Considered == 0 => "אין אתרים לסנכרן.",
        _ when r.Synced == 0 && r.Unreachable == 0 => "כל האתרים כבר מסונכרנים.",
        _ => r.Unreachable == 0 ? $"סונכרנו {r.Synced} אתרים." : $"סונכרנו {r.Synced} אתרים. {r.Unreachable} לא נמצאו, הכתובת נשארה."
    };
}
