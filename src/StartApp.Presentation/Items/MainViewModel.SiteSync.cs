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
        SyncSiteCommand = Cmd(async p => { if (SiteIdOf(p) is { } id) await RunSiteSync(new[] { id }, force: true, ask: AskBeforeBrowserSyncSite); }, p => SiteSync is not null && !SiteSyncRunning && !ReadOnly && SiteIdOf(p) is not null);
        AcceptBrowserPromptCommand = Cmd(_ => AnswerBrowserPrompt(true), _ => BrowserPromptOpen);
        DeclineBrowserPromptCommand = Cmd(_ => AnswerBrowserPrompt(false), _ => BrowserPromptOpen);
        SyncAllSitesCommand = Cmd(async _ => await RunSiteSync(null, force: true, ask: AskBeforeBrowserSyncAll), _ => SiteSync is not null && !SiteSyncRunning && !ReadOnly);
    }

    /// <summary>The automatic pass at app start. Opens a closed browser only after the user's yes, unless the question is turned off for app launch in Settings.</summary>
    public Task SyncDueSitesAtStart() => SiteSync is null || ReadOnly ? Task.CompletedTask : RunSiteSync(SiteSync.DueItemIds(_repo.Load()), force: false, ask: AskBeforeBrowserAtLaunch, quietWhenNothingToDo: true);

    /// <summary>The item id of a site row (details or all-items); null for anything that is not a single site item.</summary>
    private static string? SiteIdOf(object? p) => p switch { ItemRow { Type: "Link" } r => r.ItemId, AllItemRow { Type: "Link", MixedTypes: false } r => r.ItemId, _ => null };
    private TaskCompletionSource<bool>? _browserPrompt;
    public bool BrowserPromptOpen => _browserPrompt is not null;
    public string BrowserPromptMessage => "כדי לסנכרן אתרים הדפדפן צריך להיות פתוח. לפתוח אותו עכשיו? הוא ייפתח ממוזער.";
    public ICommand AcceptBrowserPromptCommand { get; private set; } = null!;
    public ICommand DeclineBrowserPromptCommand { get; private set; } = null!;
    private Task<bool> AskOpenBrowser()
    {
        _browserPrompt ??= new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        Raise(nameof(BrowserPromptOpen)); RaiseCommands(); return _browserPrompt.Task;
    }
    private void AnswerBrowserPrompt(bool open) { var p = _browserPrompt; _browserPrompt = null; Raise(nameof(BrowserPromptOpen)); RaiseCommands(); p?.TrySetResult(open); }

    private async Task RunSiteSync(IReadOnlyCollection<string>? ids, bool force, bool ask, bool quietWhenNothingToDo = false)
    {
        if (SiteSync is null || SiteSyncRunning) return;
        if (ids is { Count: 0 } && quietWhenNothingToDo) return;
        SiteSyncRunning = true;
        try
        {
            ShowToast("מסנכרן אתרים…", false);
            var report = await SiteSync.Sync(ids, force, startBrowserIfClosed: false);
            // Browser closed: ask first unless the user turned the question off for this case (Settings); it opens minimized.
            if (report.State == SiteSyncState.BrowserClosed && (!ask || await AskOpenBrowser()))
            { ShowToast("פותח את הדפדפן ומסנכרן…", false); report = await SiteSync.Sync(ids, force, startBrowserIfClosed: true); }
            Show(_repo.Load()); if (InAllItems) RefreshAllItems(); SiteIconsChanged?.Invoke();
            if (quietWhenNothingToDo && report.State == SiteSyncState.ExtensionMissing) ToastVisible = false; // start-up: the extension is optional, no nagging
            else ShowToast(SiteSyncMessage(report), report.State != SiteSyncState.Done);
        }
        catch (Exception e) when (e is IOException or InvalidOperationException or UnauthorizedAccessException or StoreLockedException)
        { ShowToast("הסנכרון נכשל. הנתונים לא השתנו.", true, e.Message); }
        finally { SiteSyncRunning = false; }
    }

    public static string SiteSyncMessage(SiteSyncReport r) => r.State switch
    {
        SiteSyncState.NoSupportedBrowser => "הדפדפן המוגדר כברירת מחדל אינו Chrome או Edge, לכן האייקונים נשארים כלליים.",
        SiteSyncState.ExtensionMissing => "תוסף CTW Launcher לא מותקן בדפדפן, ולכן אין סנכרון. התוסף אופציונלי, והאפליקציה ממשיכה לעבוד כרגיל.",
        SiteSyncState.BrowserClosed => "הסנכרון לא בוצע כי הדפדפן סגור. אפשר לסנכרן שוב מתי שנוח.",
        _ when r.Considered == 0 => "אין אתרים לסנכרן.",
        _ when r.Synced == 0 && r.Unreachable == 0 => "כל האתרים כבר מסונכרנים.",
        _ => r.Unreachable == 0 ? $"סונכרנו {r.Synced} אתרים." : $"סונכרנו {r.Synced} אתרים. {r.Unreachable} לא נמצאו, הכתובת נשארה."
    };
}
