using StartApp.Core;
using System.Windows.Input;

namespace StartApp.Presentation;

/// <summary>"מחק סביבה" (approved future design 29.11): one action from the card context menu and the details screen.
/// The parameter is the workspace. A confirmation naming the workspace always comes first; cancel changes nothing.</summary>
public sealed partial class MainViewModel
{
    private string? _deleteWorkspaceId;
    public bool DeleteWorkspaceConfirmOpen => _deleteWorkspaceId is not null;
    public string DeleteWorkspaceName => _deleteWorkspaceId is { } id && _current.Workspaces.FirstOrDefault(w => w.Id == id) is { } w ? w.Name : "";
    public string DeleteWorkspaceTitle => $"למחוק את הסביבה '{DeleteWorkspaceName}'?";
    public string DeleteWorkspaceNotice => "הסביבה והאייטמים שלה יימחקו מהאפליקציה. אי אפשר לבטל את הפעולה. הקבצים, התיקיות והאתרים עצמם לא יימחקו.";

    private bool DeleteWorkspaceAllowed => !ReadOnly && !IsChecking && !IsLaunching && !SelectionPending && !OpenDecisionPending && !UnsavedOpen && !CaptureOpen;

    public ICommand DeleteWorkspaceCommand => _deleteWorkspace ??= Cmd(p =>
    {
        if (p is not Workspace w) return;
        _deleteWorkspaceId = w.Id; RaiseDeleteWorkspace();
    }, p => DeleteWorkspaceAllowed && p is Workspace);
    private ICommand? _deleteWorkspace;

    public ICommand ConfirmDeleteWorkspaceCommand => _confirmDeleteWorkspace ??= Cmd(_ =>
    {
        if (_deleteWorkspaceId is not { } id) return;
        var name = DeleteWorkspaceName;
        _deleteWorkspaceId = null;
        if (!_current.Workspaces.Any(w => w.Id == id)) { RaiseDeleteWorkspace(); return; }
        var wasSelected = Selected?.Id == id;
        if (wasSelected) { ItemEditOpen = false; AddressEditOpen = false; OpenWithOpen = false; InDetails = false; }
        var ok = Apply(c => c.DeleteWorkspace(id));
        RaiseDeleteWorkspace();
        if (ok) ShowToast($"הסביבה '{name}' נמחקה.", false);
        else ShowToast("לא בוצעה מחיקה. הנתונים לא השתנו.", true, Status);
    }, _ => _deleteWorkspaceId is not null && DeleteWorkspaceAllowed);
    private ICommand? _confirmDeleteWorkspace;

    public ICommand CancelDeleteWorkspaceCommand => _cancelDeleteWorkspace ??= Cmd(_ =>
    {
        _deleteWorkspaceId = null; RaiseDeleteWorkspace();
    }, _ => _deleteWorkspaceId is not null);
    private ICommand? _cancelDeleteWorkspace;

    private void RaiseDeleteWorkspace()
    {
        Raise(nameof(DeleteWorkspaceConfirmOpen)); Raise(nameof(DeleteWorkspaceName)); Raise(nameof(DeleteWorkspaceTitle)); RaiseCommands();
    }
}
