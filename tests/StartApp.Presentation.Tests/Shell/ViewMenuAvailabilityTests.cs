using StartApp.Presentation;
using StartApp.Storage.Json;
using Xunit;

/// <summary>The תצוגה menu works only on the main screen (agreed 2026-11-27).</summary>
public class ViewMenuAvailabilityTests
{
    private static string Tmp() => Path.Combine(Path.GetTempPath(), "sa-" + Guid.NewGuid().ToString("N"), "store.json");

    [Fact] public void Available_on_the_main_screen_only()
    {
        using var repo = new JsonStore(Tmp()); var vm = new MainViewModel(repo, new NotImplementedLauncher());
        Assert.True(vm.ViewMenuAvailable);

        vm.ShowCreateScreen();
        Assert.False(vm.ViewMenuAvailable);
        vm.GoHomeCommand.Execute(null);
        Assert.True(vm.ViewMenuAvailable);

        vm.OpenAllItemsCommand.Execute(null);
        Assert.False(vm.ViewMenuAvailable);
        vm.GoHomeCommand.Execute(null);

        vm.OpenSettingsCommand.Execute(null);
        Assert.False(vm.ViewMenuAvailable);
        vm.GoHomeCommand.Execute(null);

        vm.OpenGlobalEnvCommand.Execute(null);
        Assert.False(vm.ViewMenuAvailable);
        vm.GoHomeCommand.Execute(null);
        Assert.True(vm.ViewMenuAvailable);
    }

    [Fact] public void Change_is_announced_to_the_view()
    {
        using var repo = new JsonStore(Tmp()); var vm = new MainViewModel(repo, new NotImplementedLauncher());
        var raised = new List<string?>(); vm.PropertyChanged += (_, e) => raised.Add(e.PropertyName);
        vm.OpenSettingsCommand.Execute(null);
        Assert.Contains(nameof(MainViewModel.ViewMenuAvailable), raised);
    }
}
