using StartApp.Core;
using StartApp.Presentation;
using StartApp.Storage.Json;
using Xunit;

/// <summary>"פתח באמצעות" in the add form (agreed 2026-11-29): same rules as the item edit window.</summary>
public class AddOpenWithTests
{
    private static string Tmp() => Path.Combine(Path.GetTempPath(), "sa-" + Guid.NewGuid().ToString("N"), "store.json");
    private static MainViewModel Vm(JsonStore repo)
    {
        var vm = new MainViewModel(repo, new NotImplementedLauncher());
        vm.NewName = "w"; vm.CreateWorkspaceCommand.Execute(null);
        return vm;
    }
    private const string Exe = @"C:\Apps\viewer.exe";

    [Fact] public void A_file_is_added_with_the_chosen_program()
    {
        using var repo = new JsonStore(Tmp()); var vm = Vm(repo);
        vm.NewItemType = ItemType.File; vm.NewTarget = @"C:\a.txt"; vm.NewItemOpenWith = Exe;
        vm.AddItemCommand.Execute(null);
        var m = repo.Load().Workspaces.Single().Items.Single();
        Assert.Equal(Exe, m.Launch?.OpenWith);
        Assert.Equal("", vm.NewItemOpenWith);
    }

    [Fact] public void A_site_is_added_with_the_chosen_browser()
    {
        using var repo = new JsonStore(Tmp()); var vm = Vm(repo);
        vm.NewTarget = "https://example.com/"; vm.NewItemOpenWith = Exe;
        vm.AddItemCommand.Execute(null);
        Assert.Equal(Exe, repo.Load().Workspaces.Single().Items.Single().Launch?.Browser);
    }

    [Fact] public void Default_choice_stores_no_launch_setting()
    {
        using var repo = new JsonStore(Tmp()); var vm = Vm(repo);
        vm.NewItemType = ItemType.File; vm.NewTarget = @"C:\a.txt";
        vm.AddItemCommand.Execute(null);
        Assert.Null(repo.Load().Workspaces.Single().Items.Single().Launch);
    }

    [Fact] public void Programs_do_not_offer_it_and_folders_are_greyed_out()
    {
        using var repo = new JsonStore(Tmp()); var vm = Vm(repo);
        vm.NewItemType = ItemType.Program;
        Assert.False(vm.NewItemOpenWithApplicable);
        vm.NewItemType = ItemType.Folder;
        Assert.True(vm.NewItemOpenWithApplicable); Assert.False(vm.NewItemOpenWithEnabled);
        vm.NewItemType = ItemType.File;
        Assert.True(vm.NewItemOpenWithEnabled);
    }

    [Fact] public void Changing_the_type_clears_the_choice_and_a_bad_program_path_is_refused()
    {
        using var repo = new JsonStore(Tmp()); var vm = Vm(repo);
        vm.NewItemType = ItemType.File; vm.NewItemOpenWith = Exe;
        vm.NewItemType = ItemType.Link;
        Assert.Equal("", vm.NewItemOpenWith);
        vm.NewItemType = ItemType.File; vm.NewTarget = @"C:\a.txt"; vm.NewItemOpenWith = "viewer";
        vm.AddItemCommand.Execute(null);
        Assert.Empty(repo.Load().Workspaces.Single().Items);
    }
}
