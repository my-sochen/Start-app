using System.Collections.ObjectModel;
using System.Windows.Input;
using StartApp.Core;

namespace StartApp.Presentation;

/// <summary>Items added while the environment is still being created (agreed 2026-11-26). They live in the create draft
/// and reach the catalog only when צור סביבה succeeds; leaving the screen without saving discards them.</summary>
public sealed partial class MainViewModel
{
    public sealed record CreateItemRow(StagedCreateItem Source, string Name, string Target, string TypeLabel);

    public ObservableCollection<CreateItemRow> CreateItems { get; } = new();
    public bool HasCreateItems => CreateItems.Count > 0;
    public ICommand RemoveCreateItemCommand { get; private set; } = null!;

    private void InitCreateItemCommands()
    {
        RemoveCreateItemCommand = Cmd(p => RemoveCreateItem((CreateItemRow)p!), p => p is CreateItemRow && InCreate);
    }

    private static string SingularTypeLabel(ItemType t) => t switch
    { ItemType.Link => "אתר", ItemType.Folder => "תיקייה", ItemType.File => "קובץ", _ => "תוכנה" };

    private void StageCreateItem(bool force)
    {
        var type = _manualAdd.EffectiveType; var target = NewTarget; var desc = NewDescription; var name = NewItemName;
        var launch = AddFormLaunch(type);
        var err = _manualAdd.ValidationError ?? (launch is null ? null : Catalog.ValidateLaunch(type, launch));
        if (err != null) { FieldError("add", Catalog.IsFriendlyTargetError(err) ? err : "פרטי האייטם אינם תקינים. בדקו את הכתובת בהתאם לסוג, את השם ואת התיאור.", "Not added: " + err); return; }
        if (!force && _workspaceCreate.Items.Any(i => i.Type == type && i.Target == target))
        {
            _manualAdd.DuplicatePending = true; Raise(nameof(DuplicatePending)); RaiseCommands();
            DuplicateMessage = "הכתובת כבר קיימת בסביבה. להוסיף עותק נפרד עם שם והגדרות משלו?";
            return;
        }
        _manualAdd.DuplicatePending = false; DuplicateMessage = ""; Raise(nameof(DuplicatePending));
        ClearFieldErrors();
        AddCreateItem(new StagedCreateItem(type, target, name, desc, launch));
        NewTarget = ""; NewDescription = ""; NewItemName = ""; NewItemOpenWith = "";
    }

    /// <summary>Adds one item to the environment being created. Also used by the resource picker while the create screen is open.</summary>
    private void AddCreateItem(StagedCreateItem item)
    {
        _workspaceCreate.Items.Add(item);
        CreateItems.Add(new CreateItemRow(item, string.IsNullOrWhiteSpace(item.Name) ? DisplayName(item.Type, item.Target) : item.Name, item.Target, SingularTypeLabel(item.Type)));
        Raise(nameof(HasCreateItems)); Raise(nameof(CreateDirty)); RaiseCommands();
    }

    private void RemoveCreateItem(CreateItemRow row)
    {
        _workspaceCreate.Items.Remove(row.Source); CreateItems.Remove(row);
        Raise(nameof(HasCreateItems)); Raise(nameof(CreateDirty)); RaiseCommands();
    }

    private void ClearCreateItems()
    {
        _workspaceCreate.Items.Clear(); CreateItems.Clear();
        Raise(nameof(HasCreateItems)); Raise(nameof(CreateDirty));
    }
}
