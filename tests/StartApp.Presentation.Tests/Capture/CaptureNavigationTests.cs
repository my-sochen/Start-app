using StartApp.Core;
using StartApp.Presentation;
using StartApp.Storage.Json;

namespace StartApp.Presentation.Tests;

public class CaptureNavigationTests
{
    private static JsonStore Repo() => new(Path.Combine(Path.GetTempPath(), "ctw-nav-" + Guid.NewGuid(), "store.json"));
    private sealed class FixtureCapturer : IOpenItemCapturer
    {
        public CaptureScan Scan() => new(new[] { new CapturedItem(ItemType.Folder, "sample", @"C:\sample") }, Array.Empty<string>());
    }

    [Fact]
    public async Task Covering_navigation_never_opens_over_capture_or_discards_its_selection()
    {
        using var repo = Repo();
        var vm = new MainViewModel(repo, new NotImplementedLauncher(), capturer: new FixtureCapturer()) { ScanMinVisible = TimeSpan.Zero };
        vm.CaptureNewCommand.Execute(null);
        await vm.CurrentScan!;
        var selected = Assert.Single(vm.CaptureRows);
        selected.IsChecked = false;
        foreach (var command in new[] { vm.OpenSettingsCommand, vm.OpenGlobalEnvCommand, vm.OpenAllItemsCommand, vm.GoHomeCommand })
        {
            Assert.False(command.CanExecute(null));
            command.Execute(null);
            Assert.True(vm.CaptureOpen);
        }
        vm.ShowCreateScreen();
        Assert.False(vm.InCreate || vm.InSettings || vm.InGlobalEnv || vm.InAllItems);
        Assert.Same(selected, Assert.Single(vm.CaptureRows));
        Assert.False(selected.IsChecked);
        Assert.True(vm.CaptureCloseCommand.CanExecute(null));
        vm.CaptureCloseCommand.Execute(null);
        Assert.True(vm.OpenSettingsCommand.CanExecute(null));
        Assert.True(vm.OpenGlobalEnvCommand.CanExecute(null));
        Assert.True(vm.OpenAllItemsCommand.CanExecute(null));
    }

    [Theory]
    [InlineData("settings", false)]
    [InlineData("global", false)]
    [InlineData("all-items", false)]
    [InlineData("settings", true)]
    [InlineData("global", true)]
    public void Capture_cannot_start_under_a_covering_page_even_when_invoked_directly(string page, bool fromDetails)
    {
        using var repo = Repo();
        var vm = new MainViewModel(repo, new NotImplementedLauncher(), capturer: new FixtureCapturer());
        if (fromDetails)
        {
            vm.NewName = "disposable";
            vm.CreateAndOpenDetails();
            Assert.True(vm.InDetails);
            Assert.True(vm.AddFromOpenCommand.CanExecute(null));
        }
        else
        {
            Assert.True(vm.InOverview);
            Assert.True(vm.CaptureNewCommand.CanExecute(null));
            Assert.True(vm.CaptureExistingCommand.CanExecute(null));
        }
        var command = page switch { "settings" => vm.OpenSettingsCommand, "global" => vm.OpenGlobalEnvCommand, _ => vm.OpenAllItemsCommand };
        Assert.True(command.CanExecute(null));
        command.Execute(null);
        Assert.True(page switch { "settings" => vm.InSettings, "global" => vm.InGlobalEnv, _ => vm.InAllItems });
        foreach (var capture in new[] { vm.CaptureNewCommand, vm.CaptureExistingCommand, vm.AddFromOpenCommand })
        {
            Assert.False(capture.CanExecute(null));
            capture.Execute(null);
            Assert.False(vm.CaptureOpen);
            Assert.Null(vm.CurrentScan);
        }
        Assert.True(vm.GoHomeCommand.CanExecute(null));
        vm.GoHomeCommand.Execute(null);
        Assert.True(vm.CaptureNewCommand.CanExecute(null));
        Assert.True(vm.CaptureExistingCommand.CanExecute(null));
    }
}
