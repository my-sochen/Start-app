using StartApp.Core;
using Xunit;
public class ExtensionTabCaptureTests
{
    private static BrowserTabInfo T(int w, string url, bool inc = false) => new(w, url, inc);
    [Fact] public void KeepsOnlyRealSitesAndNamesThemByHost()
    {
        var items = ExtensionTabCapture.Build(new[] { T(1, "https://www.ynet.co.il/home"), T(1, "edge://newtab/"), T(1, "file:///C:/a.txt"), T(1, "https://github.com/") }, "C:\\Edge\\msedge.exe", true);
        Assert.Equal(new[] { "www.ynet.co.il", "github.com" }, items.Select(i => i.Name));
        Assert.All(items, i => { Assert.Equal(ItemType.Link, i.Type); Assert.Equal("C:\\Edge\\msedge.exe", i.Browser); });
    }
    [Fact] public void SameAddressTwiceInOneWindowIsOnce_ButOncePerWindow()
    {
        var items = ExtensionTabCapture.Build(new[] { T(1, "https://a.example.com/x"), T(1, "https://a.example.com/x"), T(2, "https://a.example.com/x") }, null, true);
        Assert.Equal(2, items.Count);
    }
    [Fact] public void PrivateWindowsAreSkipped() => Assert.Empty(ExtensionTabCapture.Build(new[] { T(3, "https://secret.example.com/", true) }, null, true));
    [Fact] public void EmptyListGivesNothing() => Assert.Empty(ExtensionTabCapture.Build(Array.Empty<BrowserTabInfo>(), null, false));
}
