using StartApp.Core;
using StartApp.Presentation;
using StartApp.Storage.Json;

namespace StartApp.Presentation.Tests;

public class CaptureCategoryIsolationTests
{
    private static JsonStore Repo() => new(Path.Combine(Path.GetTempPath(), "ctw-cat-" + Guid.NewGuid(), "store.json"));
    private sealed class FixtureCapturer : IOpenItemCapturer
    {
        public CaptureScan Scan() => new(new[] { new CapturedItem(ItemType.Folder, "sample", @"C:\sample") }, Array.Empty<string>());
    }

    [Fact]
    public async Task Category_manager_cannot_open_over_active_capture()
    {
        using var repo = Repo();
        var vm = new MainViewModel(repo, new NotImplementedLauncher(), capturer: new FixtureCapturer()) { ScanMinVisible = TimeSpan.Zero };
        vm.CaptureNewCommand.Execute(null);
        await vm.CurrentScan!;
        Assert.True(vm.CaptureOpen);
        Assert.False(vm.ManageCategoriesCommand.CanExecute("catalog"));
        vm.ManageCategoriesCommand.Execute("catalog");
        Assert.False(vm.CategoryEditOpen);
        Assert.True(vm.CaptureOpen);
        vm.CaptureCloseCommand.Execute(null);
        Assert.True(vm.ManageCategoriesCommand.CanExecute("catalog"));
        vm.ManageCategoriesCommand.Execute("catalog");
        Assert.True(vm.CategoryEditOpen);
    }

    [Fact]
    public void Capture_cannot_start_while_the_category_manager_is_open()
    {
        using var repo = Repo();
        var vm = new MainViewModel(repo, new NotImplementedLauncher(), capturer: new FixtureCapturer());
        vm.ManageCategoriesCommand.Execute("catalog");
        Assert.True(vm.CategoryEditOpen);
        Assert.False(vm.CaptureNewCommand.CanExecute(null));
        Assert.False(vm.CaptureExistingCommand.CanExecute(null));
        vm.CaptureNewCommand.Execute(null);
        Assert.False(vm.CaptureOpen);
        vm.CloseCategoryPopupCommand.Execute(null);
        Assert.True(vm.CaptureNewCommand.CanExecute(null));
    }
}
