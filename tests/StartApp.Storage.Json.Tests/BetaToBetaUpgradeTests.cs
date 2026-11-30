using StartApp.Core;
using StartApp.Storage.Json;
using Xunit;

/// <summary>Beta-to-beta upgrade: a store file written by the first beta must open in every later beta with all of the user's data.
/// BetaStore below is a frozen copy of what the first beta writes (same fields, same values, never regenerated from the code).
/// When a beta changes the file format, add a new frozen copy and keep this one: users of that beta must still upgrade.</summary>
public class BetaToBetaUpgradeTests
{
    // Frozen: schema 7, one workspace with an alias ("name" on the membership) and an original name (on the item).
    const string BetaStore =
        "{\"schemaVersion\":7,\"keepRunningInTray\":true," +
        "\"items\":{" +
        "\"it_site\":{\"id\":\"it_site\",\"type\":\"link\",\"name\":\"example.com\",\"target\":\"https://example.com/\"}," +
        "\"it_file\":{\"id\":\"it_file\",\"type\":\"file\",\"name\":\"notes.txt\",\"target\":\"C:\\\\Users\\\\u\\\\notes.txt\"}}," +
        "\"workspaces\":[{\"id\":\"ws_work\",\"name\":\"Work\",\"description\":\"daily set\",\"category\":\"Study\",\"createdAt\":\"2026-11-01T08:00:00Z\",\"launchCount\":4,\"color\":\"#315CC5\"," +
        "\"items\":[{\"itemId\":\"it_site\",\"id\":\"mi_1\",\"name\":\"My bank\"},{\"itemId\":\"it_file\",\"id\":\"mi_2\"}]}," +
        "{\"id\":\"ws_empty\",\"name\":\"Empty\",\"items\":[]}]," +
        "\"globalItems\":[],\"captureWhitelist\":[],\"captureBlacklist\":[]," +
        "\"customCategories\":[\"Study\"],\"advancedColorHistory\":[\"#AABBCC\"],\"defaultWorkspaceId\":\"ws_work\"}";

    static string NewPath() => Path.Combine(Path.GetTempPath(), "beta-upgrade-" + Guid.NewGuid().ToString("N"), "store.json");

    static void AssertBetaData(Store s)
    {
        Assert.Equal(new[] { "Work", "Empty" }, s.Workspaces.Select(w => w.Name).ToArray());
        var work = s.Workspaces[0];
        Assert.Equal("daily set", work.Description); Assert.Equal("Study", work.Category); Assert.Equal("#315CC5", work.Color); Assert.Equal(4, work.LaunchCount);
        Assert.Equal(2, work.Items.Count);
        var site = work.Items.Single(m => m.Id == "mi_1");
        Assert.Equal("My bank", site.Name);                                  // the user's alias survives
        Assert.Equal("example.com", s.Items[site.ItemId].Name);               // the original name survives beside it
        Assert.Equal("https://example.com/", s.Items[site.ItemId].Target);
        Assert.Null(work.Items.Single(m => m.Id == "mi_2").Name);             // no alias stays no alias
        Assert.Equal("notes.txt", s.Items["it_file"].Name);
        Assert.Empty(s.Workspaces[1].Items);
        Assert.True(s.KeepRunningInTray); Assert.Equal("ws_work", s.DefaultWorkspaceId);
        Assert.Equal(new[] { "Study" }, s.CustomCategories.ToArray()); Assert.Equal(new[] { "#AABBCC" }, s.AdvancedColorHistory.ToArray());
    }

    [Fact] public void A_beta_store_opens_with_all_workspaces_aliases_and_settings_and_the_file_is_not_touched_by_reading()
    {
        var path = NewPath(); Directory.CreateDirectory(Path.GetDirectoryName(path)!); File.WriteAllText(path, BetaStore);
        using var repo = new JsonStore(path);
        AssertBetaData(repo.Load());
        Assert.Equal(BetaStore, File.ReadAllText(path));
    }

    [Fact] public void Editing_in_a_later_beta_keeps_everything_and_a_second_open_still_matches()
    {
        var path = NewPath(); Directory.CreateDirectory(Path.GetDirectoryName(path)!); File.WriteAllText(path, BetaStore);
        using (var repo = new JsonStore(path)) { repo.Mutate(c => c.CreateWorkspace("Added later")); }
        using (var reopened = new JsonStore(path))
        {
            var s = reopened.Load();
            Assert.Equal(3, s.Workspaces.Count); Assert.Equal("Added later", s.Workspaces[2].Name);
            Assert.Equal(JsonStore.SupportedSchema, s.SchemaVersion);
            AssertBetaData(new Store { Items = s.Items, Workspaces = s.Workspaces.Take(2).ToList(), KeepRunningInTray = s.KeepRunningInTray, DefaultWorkspaceId = s.DefaultWorkspaceId, CustomCategories = s.CustomCategories, AdvancedColorHistory = s.AdvancedColorHistory });
        }
    }
}
