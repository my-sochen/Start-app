using StartApp.Core;
using StartApp.Presentation;
using StartApp.Storage.Json;
using Xunit;

/// <summary>New environment in three steps (2026-12-06): details and "set as default", card design, items.</summary>
public class CreateStepsTests
{
    private static string Tmp() => Path.Combine(Path.GetTempPath(), "sa-" + Guid.NewGuid().ToString("N"), "store.json");
    private static MainViewModel Vm(JsonStore repo) => new(repo, new NotImplementedLauncher());

    [Fact] public void Create_screen_opens_on_step_one_and_next_needs_a_name()
    {
        using var repo = new JsonStore(Tmp()); var vm = Vm(repo);
        vm.ShowCreateScreen();
        Assert.Equal(1, vm.CreateStep); Assert.True(vm.CreateStep1Visible); Assert.False(vm.CreateStep2Visible);
        Assert.False(vm.CreateNextStepCommand.CanExecute(null));
        Assert.False(vm.CreateBackStepCommand.CanExecute(null));
        vm.NewName = "steps";
        Assert.True(vm.CreateNextStepCommand.CanExecute(null));
    }

    [Fact] public void Steps_go_forward_and_back_and_keep_the_typed_values()
    {
        using var repo = new JsonStore(Tmp()); var vm = Vm(repo);
        vm.ShowCreateScreen(); vm.NewName = "steps"; vm.NewWorkspaceDescription = "about";
        vm.CreateNextStepCommand.Execute(null); Assert.Equal(2, vm.CreateStep); Assert.True(vm.CreateStep2Visible);
        vm.NewWorkspaceColor = "#E6CE9A";
        vm.CreateNextStepCommand.Execute(null); Assert.Equal(3, vm.CreateStep); Assert.True(vm.CreateStep3Visible);
        Assert.False(vm.CreateNextStepCommand.CanExecute(null));
        vm.CreateBackStepCommand.Execute(null); vm.CreateBackStepCommand.Execute(null);
        Assert.Equal(1, vm.CreateStep);
        Assert.Equal("steps", vm.NewName); Assert.Equal("about", vm.NewWorkspaceDescription); Assert.Equal("#E6CE9A", vm.NewWorkspaceColor);
    }

    [Fact] public void Set_as_default_applies_after_creation_when_no_default_exists()
    {
        using var repo = new JsonStore(Tmp()); var vm = Vm(repo);
        vm.ShowCreateScreen(); vm.NewName = "first"; vm.NewWorkspaceIsDefault = true;
        Assert.True(vm.CreateDirty);
        vm.CreateWorkspaceCommand.Execute(null);
        var ws = Assert.Single(vm.Workspaces);
        Assert.Equal(ws.Id, vm.DefaultWorkspaceId);
        Assert.False(vm.NewWorkspaceIsDefault); Assert.Equal(1, vm.CreateStep);
    }

    [Fact] public void Without_the_choice_no_default_is_set()
    {
        using var repo = new JsonStore(Tmp()); var vm = Vm(repo);
        vm.ShowCreateScreen(); vm.NewName = "plain"; vm.CreateWorkspaceCommand.Execute(null);
        Assert.Single(vm.Workspaces); Assert.True(string.IsNullOrEmpty(vm.DefaultWorkspaceId));
    }

    [Fact] public void Replacing_an_existing_default_asks_for_the_usual_confirmation()
    {
        using var repo = new JsonStore(Tmp()); var vm = Vm(repo);
        vm.ShowCreateScreen(); vm.NewName = "old"; vm.NewWorkspaceIsDefault = true; vm.CreateWorkspaceCommand.Execute(null);
        var oldId = vm.DefaultWorkspaceId;
        vm.ShowCreateScreen(); vm.NewName = "new"; vm.NewWorkspaceIsDefault = true; vm.CreateWorkspaceCommand.Execute(null);
        Assert.Equal(2, vm.Workspaces.Count);
        Assert.True(vm.DefaultConfirmOpen); Assert.Equal(oldId, vm.DefaultWorkspaceId);
        vm.ConfirmDefaultReplaceCommand.Execute(null);
        Assert.Equal(vm.Workspaces.Single(w => w.Name == "new").Id, vm.DefaultWorkspaceId);
    }
}
