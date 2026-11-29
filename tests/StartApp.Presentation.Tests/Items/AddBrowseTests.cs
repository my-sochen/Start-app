using StartApp.Core;
using StartApp.Presentation;
using StartApp.Storage.Json;
using Xunit;

/// <summary>The add form's עיון button (agreed 29.11): files with a type picked first, folders, programs. Not in the edit popup.</summary>
public class AddBrowseTests
{
    private static MainViewModel Seed(out JsonStore repo)
    {
        repo = new JsonStore(Path.Combine(Path.GetTempPath(), "sa-" + Guid.NewGuid().ToString("N"), "store.json"));
        var vm = new MainViewModel(repo, new NotImplementedLauncher());
        vm.NewName = "w"; vm.CreateWorkspaceCommand.Execute(null);
        return vm;
    }

    [Fact] public void The_field_label_follows_the_item_type()
    {
        var vm = Seed(out var repo); using var _ = repo;
        vm.NewItemType = ItemType.Link; Assert.Equal("כתובת אתר", vm.NewTargetLabel);
        vm.NewItemType = ItemType.File; Assert.Equal("נתיב קובץ", vm.NewTargetLabel);
        vm.NewItemType = ItemType.Folder; Assert.Equal("נתיב תיקייה", vm.NewTargetLabel);
        vm.NewItemType = ItemType.Program; Assert.Equal("נתיב תוכנה", vm.NewTargetLabel);
    }

    [Fact] public void Browse_shows_for_files_folders_and_programs_but_not_websites_and_the_kind_box_only_for_files()
    {
        var vm = Seed(out var repo); using var _ = repo;
        vm.NewItemType = ItemType.Link; Assert.False(vm.ShowBrowse); Assert.False(vm.ShowBrowseFileKind);
        vm.NewItemType = ItemType.File; Assert.True(vm.ShowBrowse); Assert.True(vm.ShowBrowseFileKind);
        vm.NewItemType = ItemType.Folder; Assert.True(vm.ShowBrowse); Assert.False(vm.ShowBrowseFileKind);
        vm.NewItemType = ItemType.Program; Assert.True(vm.ShowBrowse); Assert.False(vm.ShowBrowseFileKind);
    }

    [Fact] public void Kinds_are_images_video_audio_and_all_files_with_all_files_as_the_untouched_default()
    {
        Assert.Equal(new[] { "כל הקבצים", "תמונות", "וידאו", "שמע" }, MainViewModel.BrowseFileKindLabels);
        var vm = Seed(out var repo); using var _ = repo;
        Assert.Equal(0, vm.BrowseFileKindIndex);
    }

    [Fact] public void A_picked_file_kind_opens_the_dialog_filtered_to_it_and_keeps_the_other_kinds_in_the_dialog_box()
    {
        var vm = Seed(out var repo); using var _ = repo;
        vm.NewItemType = ItemType.File;
        vm.BrowseFileKindIndex = 1;
        var parts = vm.BuildBrowseFilter().Split('|');
        Assert.Equal("תמונות", parts[0]); Assert.Contains("*.png", parts[1]); Assert.DoesNotContain("*.mp4", parts[1]);
        Assert.Contains("וידאו", parts); Assert.Contains("שמע", parts); Assert.Contains("כל הקבצים", parts);
        vm.BrowseFileKindIndex = 0;
        var all = vm.BuildBrowseFilter().Split('|');
        Assert.Equal("כל הקבצים", all[0]); Assert.Equal("*.*", all[1]);
    }

    [Fact] public void Folders_have_no_filter_and_programs_open_on_executables_with_an_all_files_choice()
    {
        var vm = Seed(out var repo); using var _ = repo;
        vm.NewItemType = ItemType.Folder;
        Assert.Equal("", vm.BuildBrowseFilter());
        Assert.Equal("בחירת תיקייה", vm.CreateBrowseRequest().Title);
        vm.NewItemType = ItemType.Program;
        var parts = vm.BuildBrowseFilter().Split('|');
        Assert.Equal("תוכנות", parts[0]); Assert.Contains("*.exe", parts[1]);
        Assert.Equal("כל הקבצים", parts[2]); Assert.Equal("*.*", parts[3]);
    }

    [Fact] public void A_browsed_path_fills_the_target_field_and_adds_like_a_typed_one()
    {
        var vm = Seed(out var repo); using var _ = repo;
        vm.NewItemType = ItemType.File;
        vm.ApplyBrowsedPath("C:\\docs\\a.txt");
        Assert.Equal("C:\\docs\\a.txt", vm.NewTarget);
        vm.AddItemCommand.Execute(null);
        Assert.Equal("C:\\docs\\a.txt", vm.Items.Single().Target);
        vm.ApplyBrowsedPath(null);
        Assert.Equal("", vm.NewTarget);
    }

    [Fact] public void A_cancelled_dialog_keeps_what_was_typed()
    {
        var vm = Seed(out var repo); using var _ = repo;
        vm.NewItemType = ItemType.File; vm.NewTarget = "C:\\typed.txt";
        vm.ApplyBrowsedPath("");
        Assert.Equal("C:\\typed.txt", vm.NewTarget);
    }
}
