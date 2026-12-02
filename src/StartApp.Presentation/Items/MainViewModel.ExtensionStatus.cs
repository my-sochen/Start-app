namespace StartApp.Presentation;

/// <summary>The optional browser extension as seen in Settings: whether it answers right now, and the link to install it.
/// The app works fully without the extension; this is information and a shortcut, never a requirement.</summary>
public sealed partial class MainViewModel
{
    /// <summary>The Edge Add-ons page of the extension. Empty until the extension is published (publishing needs the owner's approval);
    /// while empty the install button stays disabled.</summary>
    public const string ExtensionStoreUrl = "";
    public bool ExtensionInstallAvailable => ExtensionStoreUrl.Length > 0;
    private string _extensionStatusText = "בודק…";
    /// <summary>One line for Settings. "Connected" only while the browser with the extension is open; otherwise the reasons are named, not guessed.</summary>
    public string ExtensionStatusText { get => _extensionStatusText; private set => Set(ref _extensionStatusText, value); }

    public static string ExtensionStatusMessage(bool reachable, bool syncAvailable) =>
        !syncAvailable ? "סנכרון אתרים אינו זמין בגרסה הזו."
        : reachable ? "התוסף מחובר ופעיל."
        : "התוסף לא מחובר כרגע: הדפדפן סגור או שהתוסף לא מותקן. התוסף אופציונלי, והאפליקציה עובדת בלעדיו.";

    public async Task RefreshExtensionStatus()
    {
        var sync = SiteSync;
        if (sync is null) { ExtensionStatusText = ExtensionStatusMessage(false, false); return; }
        bool ok; try { ok = await sync.ExtensionReachable(); } catch (Exception) { ok = false; }
        ExtensionStatusText = ExtensionStatusMessage(ok, true);
    }
}
