using StartApp.Core;
using StartApp.Presentation;
using StartApp.Storage.Json;
using Xunit;

/// <summary>Items added on the create screen (agreed 2026-11-26): staged in the draft, saved only with the environment.</summary>
public class CreateItemsTests
{
    private static string Tmp() => Path.Combine(Path.GetTempPath(), "sa-" + Guid.NewGuid().ToString("N"), "store.json");
    private static MainViewModel Vm(JsonStore repo) => new(repo, new NotImplementedLauncher());

    [Fact] public void Added_item_is_staged_not_stored_until_creation()
    {
        using var repo = new JsonStore(Tmp()); var vm = Vm(repo);
        vm.ShowCreateScreen();
        vm.NewTarget = "https://example.com/";
        Assert.True(vm.AddItemCommand.CanExecute(null));
        vm.AddItemCommand.Execute(null);
        Assert.Single(vm.CreateItems);
        Assert.Equal("", vm.NewTarget);
        Assert.True(vm.CreateDirty);
        Assert.Empty(vm.Workspaces);

        vm.NewName = "with item"; vm.CreateWorkspaceCommand.Execute(null);
        var ws = Assert.Single(vm.Workspaces);
        Assert.Single(ws.Items);
        Assert.Empty(vm.CreateItems);
    }

    [Fact] public void Site_rule_applies_on_the_create_screen()
    {
        using var repo = new JsonStore(Tmp()); var vm = Vm(repo);
        vm.ShowCreateScreen();
        vm.NewItemType = ItemType.Link; vm.NewTarget = "ftp://example.com/x";
        vm.AddItemCommand.Execute(null);
        Assert.Empty(vm.CreateItems);
        Assert.Contains("כתובת אתר חייבת", vm.AddItemError);
    }

    [Fact] public void Removing_a_staged_item_drops_it()
    {
        using var repo = new JsonStore(Tmp()); var vm = Vm(repo);
        vm.ShowCreateScreen();
        vm.NewTarget = "https://example.com/"; vm.AddItemCommand.Execute(null);
        vm.NewTarget = "https://example.org/"; vm.AddItemCommand.Execute(null);
        vm.RemoveCreateItemCommand.Execute(vm.CreateItems[0]);
        Assert.Single(vm.CreateItems);
        vm.NewName = "n"; vm.CreateWorkspaceCommand.Execute(null);
        Assert.Single(vm.Workspaces[0].Items);
    }

    [Fact] public void Same_target_twice_asks_before_adding_a_copy()
    {
        using var repo = new JsonStore(Tmp()); var vm = Vm(repo);
        vm.ShowCreateScreen();
        vm.NewTarget = "https://example.com/"; vm.AddItemCommand.Execute(null);
        vm.NewTarget = "https://example.com/"; vm.AddItemCommand.Execute(null);
        Assert.Single(vm.CreateItems); Assert.True(vm.DuplicatePending);
        vm.ConfirmDuplicateCommand.Execute(null);
        Assert.Equal(2, vm.CreateItems.Count);
    }

    [Fact] public void Staged_items_alone_make_the_create_screen_dirty_and_leaving_discards_them()
    {
        using var repo = new JsonStore(Tmp()); var vm = Vm(repo);
        vm.ShowCreateScreen();
        vm.NewTarget = "https://example.com/"; vm.AddItemCommand.Execute(null);
        vm.LeaveCreateScreen();
        Assert.True(vm.UnsavedOpen && vm.InCreate);
        vm.ExitWithoutSavingCommand.Execute(null);
        Assert.False(vm.InCreate);
        Assert.Empty(vm.CreateItems);
        Assert.False(vm.CreateDirty);
    }
}
