using StartApp.Core;
using StartApp.Presentation;
using StartApp.Storage.Json;
using Xunit;

/// <summary>"עריכת כתובת" from an item row opens the address-only popup (approved 29.11), not the full item editor.
/// Saving changes this one instance only.</summary>
public class AddressPopupTests
{
    private static MainViewModel Seed(out JsonStore repo)
    {
        repo = new JsonStore(Path.Combine(Path.GetTempPath(), "sa-" + Guid.NewGuid().ToString("N"), "store.json"));
        var vm = new MainViewModel(repo, new NotImplementedLauncher());
        vm.NewName = "w"; vm.CreateWorkspaceCommand.Execute(null);
        vm.NewTarget = "https://a.example/"; vm.AddItemCommand.Execute(null);
        return vm;
    }

    [Fact] public void Edit_address_opens_the_address_popup_with_the_current_address_and_not_the_full_editor()
    {
        var vm = Seed(out var repo); using var _ = repo;
        vm.EditAddressCommand.Execute(vm.Items.Single());
        Assert.True(vm.AddressEditOpen);
        Assert.False(vm.ItemEditOpen);
        Assert.Equal("https://a.example/", vm.EditAddress);
        Assert.False(vm.AddressEditDirty);
    }

    [Fact] public void Saving_the_popup_changes_only_the_address_of_this_instance()
    {
        var vm = Seed(out var repo); using var _ = repo;
        var row = vm.Items.Single();
        vm.EditAddressCommand.Execute(row);
        vm.EditAddress = "https://b.example/";
        Assert.True(vm.AddressEditDirty);
        vm.SaveAddressCommand.Execute(null);
        Assert.False(vm.AddressEditOpen);
        var store = repo.Load();
        var member = store.Workspaces.Single().Items.Single();
        Assert.Equal(row.InstanceId, member.Id);
        Assert.Equal("https://b.example/", store.Items[member.ItemId].Target);
    }

    [Fact] public void Closing_a_clean_popup_changes_nothing_and_a_dirty_one_asks_first()
    {
        var vm = Seed(out var repo); using var _ = repo;
        vm.EditAddressCommand.Execute(vm.Items.Single());
        vm.CloseAddressEditCommand.Execute(null);
        Assert.False(vm.AddressEditOpen); Assert.False(vm.UnsavedOpen);
        vm.EditAddressCommand.Execute(vm.Items.Single());
        vm.EditAddress = "https://draft.example/";
        vm.CloseAddressEditCommand.Execute(null);
        Assert.True(vm.UnsavedOpen); Assert.True(vm.AddressEditOpen);
        Assert.Equal("https://a.example/", repo.Load().Items.Values.Single().Target);
    }
}

public class AddressPopupTitleTests
{
    [Fact] public void Website_popup_is_titled_address_and_a_path_item_popup_is_titled_path()
    {
        using var repo = new JsonStore(Path.Combine(Path.GetTempPath(), "sa-" + Guid.NewGuid().ToString("N"), "store.json"));
        var vm = new MainViewModel(repo, new NotImplementedLauncher());
        vm.NewName = "w"; vm.CreateWorkspaceCommand.Execute(null);
        vm.NewItemType = ItemType.Link; vm.NewTarget = "https://a.example/"; vm.NewItemName = "site"; vm.AddItemCommand.Execute(null);
        vm.NewItemType = ItemType.File; vm.NewTarget = "C:\\docs\\a.txt"; vm.NewItemName = "doc"; vm.AddItemCommand.Execute(null);
        var site = vm.Items.Single(r => r.Type == nameof(ItemType.Link));
        var file = vm.Items.Single(r => r.Type != nameof(ItemType.Link));
        vm.EditAddressCommand.Execute(site);
        Assert.Equal("עריכת כתובת", vm.AddressEditTitle);
        vm.CloseAddressEditCommand.Execute(null);
        vm.EditAddressCommand.Execute(file);
        Assert.Equal("עריכת נתיב", vm.AddressEditTitle);
        vm.EditAddress = " C:\\docs\\b.txt";
        vm.SaveAddressCommand.Execute(null);
        Assert.StartsWith("הנתיב", vm.AddressError);
    }
}
