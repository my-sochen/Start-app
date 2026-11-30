using StartApp.Core;
using Xunit;
public class SiteSyncTests
{
    [Theory]
    [InlineData("GitHub", "GitHub · Change is constant", "https://github.com/", "GitHub")]
    [InlineData(null, "ynet - חדשות, כלכלה, ספורט", "https://www.ynet.co.il/", "ynet")]
    [InlineData(null, "Dropbox: Secure cloud storage, file sharing", "https://www.dropbox.com/", "Dropbox")]
    [InlineData(null, "Wikipedia, the free encyclopedia", "https://en.wikipedia.org/", "Wikipedia, the free encyclopedia")]
    [InlineData(null, "Google", "https://www.google.com/", "Google")]
    [InlineData("", "", "https://www.reddit.com/", "reddit.com")]
    [InlineData(null, null, "https://www.booking.com/", "booking.com")]
    [InlineData(null, "Just a moment...", "https://stackoverflow.com/", "stackoverflow.com")]
    [InlineData("Just a moment...", "Just a moment...", "https://www.gov.il/", "gov.il")]
    [InlineData(null, "וואלה חדשות. ספורט. סלבס. אוכל - עדכונים ודיווחים שוטפים", "https://www.walla.co.il/", "וואלה חדשות. ספורט. סלבס. אוכל")]
    [InlineData(null, "A very long single phrase title without any separator at all in it", "https://www.example.org/x", "example.org")]
    public void NameFollowsApprovedRule(string? og, string? title, string address, string expected) => Assert.Equal(expected, SiteNaming.Choose(og, title, address));

    [Fact] public void OgNameBeatsTitle() => Assert.Equal("Notion", SiteNaming.Choose("Notion", "A shared brain | Notion", "https://www.notion.so/"));
    [Fact] public void BotCheckNameIsNotAcceptable() { Assert.False(SiteNaming.IsAcceptable("Just a moment...")); Assert.False(SiteNaming.IsAcceptable("  ")); Assert.True(SiteNaming.IsAcceptable("Google")); }

    [Theory]
    [InlineData(false, true, 1, true)]
    [InlineData(true, false, 1, true)]
    [InlineData(true, true, 14, false)]
    [InlineData(true, true, 16, true)]
    public void SyncRules(bool hasIcon, bool hasName, int daysAgo, bool expected)
    {
        var now = new DateTime(2026, 12, 1, 0, 0, 0, DateTimeKind.Utc);
        Assert.Equal(expected, SiteSyncPolicy.NeedsSync(hasIcon, hasName, now.AddDays(-daysAgo), now));
    }
    [Fact] public void NeverSyncedNeedsSync() => Assert.True(SiteSyncPolicy.NeedsSync(true, true, null, DateTime.UtcNow));

    [Theory]
    [InlineData(@"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe", DefaultBrowser.Edge)]
    [InlineData(@"C:\Program Files\Google\Chrome\Application\CHROME.EXE", DefaultBrowser.Chrome)]
    [InlineData(@"C:\Program Files\Mozilla Firefox\firefox.exe", DefaultBrowser.Other)]
    [InlineData("", DefaultBrowser.None)]
    public void DefaultBrowserIsResolvedFromExecutable(string path, DefaultBrowser expected) => Assert.Equal(expected, DefaultBrowserPolicy.FromExecutable(path));
    [Fact] public void OnlyChromeAndEdgeCanSync() { Assert.True(DefaultBrowserPolicy.CanSync(DefaultBrowser.Edge)); Assert.True(DefaultBrowserPolicy.CanSync(DefaultBrowser.Chrome)); Assert.False(DefaultBrowserPolicy.CanSync(DefaultBrowser.Other)); Assert.False(DefaultBrowserPolicy.CanSync(DefaultBrowser.None)); }
}

public class BrowserPromptSettingTests
{
    [Fact] public void The_question_is_on_by_default_for_all_three_cases_and_each_case_switches_alone()
    {
        var c = new Catalog(new Store());
        Assert.True(c.Store.AskBeforeBrowserSyncAll && c.Store.AskBeforeBrowserSyncSite && c.Store.AskBeforeBrowserAtLaunch);
        c.SetBrowserPrompt("site", false);
        Assert.True(c.Store.AskBeforeBrowserSyncAll); Assert.False(c.Store.AskBeforeBrowserSyncSite); Assert.True(c.Store.AskBeforeBrowserAtLaunch);
        Assert.Throws<ArgumentException>(() => c.SetBrowserPrompt("other", false));
    }
}
