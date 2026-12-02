using StartApp.Core;

namespace StartApp.Presentation;

/// <summary>"פתח באמצעות" in the add form: the same dropdown and rules as the item edit window (a browser for sites,
/// a program for files, greyed out for folders, not offered for programs).</summary>
public sealed partial class MainViewModel
{
    public string NewItemOpenWith
    {
        get => _manualAdd.OpenWith;
        set { var text = value ?? ""; if (_manualAdd.OpenWith != text) { _manualAdd.OpenWith = text; Raise(nameof(NewItemOpenWith)); ClearDup(); } }
    }
    public string? NewItemFileTarget => _manualAdd.EffectiveType == ItemType.File ? NewTarget : null;
    public string NewItemWebsiteTarget => NewTarget;
    public bool NewItemOpenWithApplicable => _manualAdd.EffectiveType != ItemType.Program;
    public bool NewItemOpenWithEnabled => _manualAdd.EffectiveType is ItemType.File or ItemType.Link;
    public string NewItemOpenWithDefaultLabel => _manualAdd.EffectiveType == ItemType.Folder ? "ללא" : "ברירת המחדל של Windows";

    private void RaiseAddOpenWith()
    {
        Raise(nameof(NewItemFileTarget)); Raise(nameof(NewItemWebsiteTarget)); Raise(nameof(NewItemOpenWithApplicable));
        Raise(nameof(NewItemOpenWithEnabled)); Raise(nameof(NewItemOpenWithDefaultLabel));
    }

    /// <summary>The launch setting typed in the add form for the given type, or null for the Windows default.</summary>
    private LaunchConfig? AddFormLaunch(ItemType type)
    {
        var v = NewItemOpenWith.Trim();
        if (v.Length == 0 || type is ItemType.Program or ItemType.Folder) return null;
        return type == ItemType.Link ? new LaunchConfig(Browser: v) : new LaunchConfig(OpenWith: v);
    }
}
