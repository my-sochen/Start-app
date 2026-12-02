using StartApp.Presentation;
using StartApp.Storage.Json;
using Xunit;

/// <summary>The בית title-bar tab: one command that returns to the overview from every main screen.</summary>
public class HomeTabTests
{
    private static string Tmp() => Path.Combine(Path.GetTempPath(), "sa-" + Guid.NewGuid().ToString("N"), "store.json");

    [Fact] public void Home_closes_settings()
    {
        using var repo = new JsonStore(Tmp()); var vm = new MainViewModel(repo, new NotImplementedLauncher());
        vm.OpenSettingsCommand.Execute(null);
        Assert.True(vm.InSettings);
        Assert.True(vm.GoHomeCommand.CanExecute(null));
        vm.GoHomeCommand.Execute(null);
        Assert.False(vm.InSettings);
        Assert.True(vm.InOverview);
    }

    [Fact] public void Home_closes_the_global_environment_screen()
    {
        using var repo = new JsonStore(Tmp()); var vm = new MainViewModel(repo, new NotImplementedLauncher());
        vm.OpenGlobalEnvCommand.Execute(null);
        Assert.True(vm.InGlobalEnv);
        vm.GoHomeCommand.Execute(null);
        Assert.False(vm.InGlobalEnv);
        Assert.True(vm.InOverview);
    }

    [Fact] public void Home_closes_the_all_items_screen()
    {
        using var repo = new JsonStore(Tmp()); var vm = new MainViewModel(repo, new NotImplementedLauncher());
        vm.OpenAllItemsCommand.Execute(null);
        Assert.True(vm.InAllItems);
        vm.GoHomeCommand.Execute(null);
        Assert.False(vm.InAllItems);
        Assert.True(vm.InOverview);
    }

    [Fact] public void Home_on_the_overview_changes_nothing()
    {
        using var repo = new JsonStore(Tmp()); var vm = new MainViewModel(repo, new NotImplementedLauncher());
        Assert.True(vm.InOverview);
        vm.GoHomeCommand.Execute(null);
        Assert.True(vm.InOverview);
        Assert.False(vm.InSettings);
        Assert.False(vm.InDetails);
    }
}
