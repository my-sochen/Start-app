using StartApp.Core;

namespace StartApp.Presentation;

/// <summary>What the add form's עיון button asks the view to show: a Windows file or folder dialog.</summary>
public sealed record BrowseRequest(ItemType Type, string Title, string Filter, string InitialPath);

/// <summary>A file type the user picks before browsing for a file; the dialog opens already filtered to it (decision ב, 29.11).</summary>
public sealed record BrowseFileKind(string Label, string[] Extensions);

public sealed partial class MainViewModel
{
    /// <summary>The list is ours: images, video, audio, all files. "כל הקבצים" is first so an untouched form opens unfiltered.</summary>
    public static IReadOnlyList<BrowseFileKind> BrowseFileKinds { get; } = new[]
    {
        new BrowseFileKind("כל הקבצים", new[] { "*" }),
        new BrowseFileKind("תמונות", new[] { "png", "jpg", "jpeg", "gif", "bmp", "webp", "heic", "tif", "tiff", "svg", "ico" }),
        new BrowseFileKind("וידאו", new[] { "mp4", "mkv", "avi", "mov", "wmv", "webm", "m4v", "mpg", "mpeg" }),
        new BrowseFileKind("שמע", new[] { "mp3", "wav", "flac", "m4a", "aac", "ogg", "wma", "opus" }),
    };
    public static IReadOnlyList<string> BrowseFileKindLabels { get; } = BrowseFileKinds.Select(k => k.Label).ToArray();
    private static readonly string[] ProgramExtensions = { "exe", "bat", "cmd", "com", "msi", "lnk" };

    private int _browseFileKindIndex;
    public int BrowseFileKindIndex
    {
        get => _browseFileKindIndex;
        set { var v = Math.Clamp(value, 0, BrowseFileKinds.Count - 1); if (_browseFileKindIndex != v) { _browseFileKindIndex = v; Raise(nameof(BrowseFileKindIndex)); } }
    }

    /// <summary>The add field's label follows the item type: אתר "כתובת אתר", קובץ "נתיב קובץ", תיקייה "נתיב תיקייה", תוכנה "נתיב תוכנה".</summary>
    public string NewTargetLabel => NewItemType switch
    {
        ItemType.Link => "כתובת אתר",
        ItemType.File => "נתיב קובץ",
        ItemType.Folder => "נתיב תיקייה",
        _ => "נתיב תוכנה",
    };
    /// <summary>Websites have nothing to browse for.</summary>
    public bool ShowBrowse => NewItemType != ItemType.Link;
    public bool ShowBrowseFileKind => NewItemType == ItemType.File;
    private void RaiseBrowseState() { Raise(nameof(NewTargetLabel)); Raise(nameof(ShowBrowse)); Raise(nameof(ShowBrowseFileKind)); }

    private static string Pattern(string[] exts) => string.Join(";", exts.Select(e => e == "*" ? "*.*" : "*." + e));
    private static string FilterItem(string label, string[] exts) => label + "|" + Pattern(exts);

    /// <summary>The Windows file-dialog filter string. Files: the picked type first, then the other types, so the dialog's own type box can switch.
    /// Programs: executables first, then all files. Folders have no filter.</summary>
    public string BuildBrowseFilter()
    {
        switch (NewItemType)
        {
            case ItemType.Folder: return "";
            case ItemType.Program:
                return FilterItem("תוכנות", ProgramExtensions) + "|" + FilterItem("כל הקבצים", new[] { "*" });
            default:
                var picked = BrowseFileKinds[BrowseFileKindIndex];
                var rest = BrowseFileKinds.Where(k => k != picked);
                return string.Join("|", new[] { picked }.Concat(rest).Select(k => FilterItem(k.Label, k.Extensions)));
        }
    }

    /// <summary>Builds the dialog request from the current form; the dialog opens in the folder of an already typed path.</summary>
    public BrowseRequest CreateBrowseRequest()
    {
        var title = NewItemType switch { ItemType.Folder => "בחירת תיקייה", ItemType.Program => "בחירת תוכנה", _ => "בחירת קובץ" };
        return new BrowseRequest(NewItemType, title, BuildBrowseFilter(), NewTarget);
    }

    /// <summary>The dialog's result lands in the same field the user could have typed in, so validation and add work as before.</summary>
    public void ApplyBrowsedPath(string? path)
    {
        if (string.IsNullOrWhiteSpace(path)) return;
        NewTarget = path;
    }
}
