using StartApp.Core;
using StartApp.Presentation;
using StartApp.Storage.Json;
using Xunit;

/// <summary>Typing a file, folder or program address needs a full Windows path (user, 29.11); websites keep their own rule.</summary>
public class PathValidationTests
{
    private static MainViewModel Seed(out JsonStore repo)
    {
        repo = new JsonStore(Path.Combine(Path.GetTempPath(), "sa-" + Guid.NewGuid().ToString("N"), "store.json"));
        var vm = new MainViewModel(repo, new NotImplementedLauncher());
        vm.NewName = "w"; vm.CreateWorkspaceCommand.Execute(null);
        return vm;
    }

    [Theory]
    [InlineData(ItemType.File, "relative.txt")]
    [InlineData(ItemType.File, "docs\\a.txt")]
    [InlineData(ItemType.Folder, "docs")]
    [InlineData(ItemType.Program, "notepad.exe")]
    [InlineData(ItemType.File, "C:/forward/slashes.txt")]
    public void Typed_non_full_paths_are_rejected_with_the_path_message(ItemType type, string target)
    {
        Assert.Equal(Catalog.PathTargetError, Catalog.ValidateTypedTarget(type, target));
    }

    [Theory]
    [InlineData(ItemType.File, "C:\\Docs\\a.txt")]
    [InlineData(ItemType.Folder, "D:\\Projects")]
    [InlineData(ItemType.Program, "C:\\Windows\\notepad.exe")]
    [InlineData(ItemType.File, "\\\\server\\share\\a.txt")]
    [InlineData(ItemType.Link, "https://example.com/")]
    public void Full_paths_and_websites_pass(ItemType type, string target)
    {
        Assert.Null(Catalog.ValidateTypedTarget(type, target));
    }

    [Fact] public void Websites_keep_their_own_message()
    {
        Assert.Equal(Catalog.WebsiteTargetError, Catalog.ValidateTypedTarget(ItemType.Link, "example.com"));
    }

    [Fact] public void The_add_form_shows_the_path_message_and_adds_nothing()
    {
        var vm = Seed(out var repo); using var _ = repo;
        vm.NewItemType = ItemType.File; vm.NewTarget = "relative.txt";
        vm.AddItemCommand.Execute(null);
        Assert.Equal(Catalog.PathTargetError, vm.AddItemError);
        Assert.Empty(vm.Items);
        vm.NewTarget = "C:\\docs\\a.txt";
        vm.AddItemCommand.Execute(null);
        Assert.Single(vm.Items);
    }

    [Fact] public void The_address_popup_shows_the_path_message_and_keeps_the_old_address()
    {
        var vm = Seed(out var repo); using var _ = repo;
        vm.NewItemType = ItemType.File; vm.NewTarget = "C:\\docs\\a.txt"; vm.NewItemName = "doc"; vm.AddItemCommand.Execute(null);
        vm.EditAddressCommand.Execute(vm.Items.Single());
        vm.EditAddress = "relative.txt";
        vm.SaveAddressCommand.Execute(null);
        Assert.Equal(Catalog.PathTargetError, vm.AddressError);
        Assert.True(vm.AddressEditOpen);
        Assert.Equal("C:\\docs\\a.txt", repo.Load().Items.Values.Single().Target);
        vm.EditAddress = "D:\\other\\b.txt";
        vm.SaveAddressCommand.Execute(null);
        Assert.False(vm.AddressEditOpen);
        Assert.Equal("D:\\other\\b.txt", repo.Load().Items.Values.Single().Target);
    }
}
