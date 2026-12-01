using StartApp.Presentation;
using StartApp.Storage.Json;
using Xunit;

public class ExtensionStatusTests
{
    [Fact] public void Connected_message_only_when_the_extension_answers()
    {
        Assert.Equal("התוסף מחובר ופעיל.", MainViewModel.ExtensionStatusMessage(true, true));
        Assert.Contains("לא מחובר", MainViewModel.ExtensionStatusMessage(false, true));
    }
    [Fact] public void Not_connected_message_names_both_reasons_and_says_the_extension_is_optional()
    {
        var m = MainViewModel.ExtensionStatusMessage(false, true);
        Assert.Contains("הדפדפן סגור", m); Assert.Contains("לא מותקן", m); Assert.Contains("אופציונלי", m);
    }
    [Fact] public async Task Install_button_stays_off_until_a_store_page_exists_and_status_says_unavailable_without_sync()
    {
        var path = Path.Combine(Path.GetTempPath(), "ext-status-" + Guid.NewGuid(), "store.json");
        using var repo = new JsonStore(path); var vm = new MainViewModel(repo, new NotImplementedLauncher());
        Assert.Equal(MainViewModel.ExtensionStoreUrl.Length > 0, vm.ExtensionInstallAvailable);
        await vm.RefreshExtensionStatus();
        Assert.Equal(MainViewModel.ExtensionStatusMessage(false, false), vm.ExtensionStatusText);
    }
}
