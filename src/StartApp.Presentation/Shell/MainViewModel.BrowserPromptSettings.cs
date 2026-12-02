using StartApp.Core;
namespace StartApp.Presentation;

/// <summary>Settings: for each way a site sync can find the browser closed, whether to ask before opening it (default yes).</summary>
public sealed partial class MainViewModel
{
    public bool AskBeforeBrowserSyncAll { get => _current.AskBeforeBrowserSyncAll; set => SetAsk("all", value, nameof(AskBeforeBrowserSyncAll), v => _current.AskBeforeBrowserSyncAll = v, AskBeforeBrowserSyncAll); }
    public bool AskBeforeBrowserSyncSite { get => _current.AskBeforeBrowserSyncSite; set => SetAsk("site", value, nameof(AskBeforeBrowserSyncSite), v => _current.AskBeforeBrowserSyncSite = v, AskBeforeBrowserSyncSite); }
    public bool AskBeforeBrowserAtLaunch { get => _current.AskBeforeBrowserAtLaunch; set => SetAsk("launch", value, nameof(AskBeforeBrowserAtLaunch), v => _current.AskBeforeBrowserAtLaunch = v, AskBeforeBrowserAtLaunch); }

    private void SetAsk(string which, bool value, string property, Action<bool> apply, bool current)
    {
        if (value == current || ReadOnly) return;
        try { _repo.Mutate(c => c.SetBrowserPrompt(which, value)); apply(value); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or InvalidOperationException or StoreLockedException or StoreCorruptException) { ShowToast("ההגדרה לא נשמרה.", true, e.Message); }
        Raise(property);
    }
}
