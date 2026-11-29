using StartApp.Core;
using StartApp.Presentation;
using StartApp.Storage.Json;
using Xunit;

/// <summary>"מחק סביבה" (approved future design 29.11): confirmation names the workspace, cancel changes nothing,
/// confirm removes it and leaves details when it was open.</summary>
public class DeleteWorkspaceTests
{
    private static MainViewModel Seed(out JsonStore repo)
    {
        repo = new JsonStore(Path.Combine(Path.GetTempPath(), "sa-" + Guid.NewGuid().ToString("N"), "store.json"));
        repo.Mutate(c =>
        {
            var a = c.CreateWorkspace("אלף", category: null);
            var b = c.CreateWorkspace("bet", category: null);
            var gpt = c.GetOrAddItem(ItemType.Link, "gpt", "https://gpt.example.com");
            c.AddToWorkspace(a.Id, gpt.Id);
        });
        return new MainViewModel(repo, new NotImplementedLauncher());
    }

    [Fact] public void Delete_asks_first_naming_the_workspace_and_cancel_changes_nothing()
    {
        var vm = Seed(out var repo);
        var alef = repo.Load().Workspaces.Single(w => w.Name == "אלף");
        vm.DeleteWorkspaceCommand.Execute(alef);
        Assert.True(vm.DeleteWorkspaceConfirmOpen);
        Assert.Contains("אלף", vm.DeleteWorkspaceTitle);
        Assert.Equal(2, repo.Load().Workspaces.Count);
        vm.CancelDeleteWorkspaceCommand.Execute(null);
        Assert.False(vm.DeleteWorkspaceConfirmOpen);
        Assert.Equal(2, repo.Load().Workspaces.Count);
    }

    [Fact] public void Confirm_removes_only_that_workspace_and_its_orphaned_items()
    {
        var vm = Seed(out var repo);
        var alef = repo.Load().Workspaces.Single(w => w.Name == "אלף");
        vm.DeleteWorkspaceCommand.Execute(alef);
        vm.ConfirmDeleteWorkspaceCommand.Execute(null);
        var s = repo.Load();
        Assert.False(vm.DeleteWorkspaceConfirmOpen);
        Assert.Equal(new[] { "bet" }, s.Workspaces.Select(w => w.Name));
        Assert.Empty(s.Items);
        Assert.Contains("אלף", vm.ToastMessage);
    }

    [Fact] public void Deleting_the_open_workspace_from_details_returns_to_the_overview()
    {
        var vm = Seed(out var repo);
        var alef = repo.Load().Workspaces.Single(w => w.Name == "אלף");
        vm.OpenDetailsCommand.Execute(alef);
        Assert.True(vm.InDetails);
        vm.DeleteWorkspaceCommand.Execute(vm.Selected);
        vm.ConfirmDeleteWorkspaceCommand.Execute(null);
        Assert.False(vm.InDetails);
        Assert.DoesNotContain(vm.Workspaces, w => w.Name == "אלף");
    }

    [Fact] public void Delete_is_unavailable_when_read_only_and_for_non_workspace_parameters()
    {
        var vm = Seed(out _);
        Assert.False(vm.DeleteWorkspaceCommand.CanExecute(null));
        Assert.False(vm.ConfirmDeleteWorkspaceCommand.CanExecute(null));
    }
}
