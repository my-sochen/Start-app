using StartApp.Core;
using StartApp.Presentation;
using Xunit;

public class SiteSyncServiceTests
{
    private sealed class MemoryRepo : IStoreRepository
    {
        public Store Current = new();
        public Store Load() => Current;
        public Store Mutate(Action<Catalog> change) { change(new Catalog(Current)); return Current; }
        public void Dispose() { }
    }
    private sealed class FakeSession(Func<string, SiteLookup?> answer) : ISiteLookupSession
    {
        public List<string> Asked = new();
        public Task<SiteLookup?> Lookup(string address) { lock (Asked) Asked.Add(address); return Task.FromResult(answer(address)); }
        public ValueTask DisposeAsync() => ValueTask.CompletedTask;
    }
    private sealed class FakeEnv(DefaultBrowser browser, FakeSession? session) : ISiteSyncEnvironment
    {
        public DefaultBrowser DefaultBrowser => browser;
        public bool StartedBrowser; public bool Running;
        public bool BrowserRunning => Running;
        public HashSet<string> Files = new();
        public Task<ISiteLookupSession?> Connect(bool start) { StartedBrowser |= start; return Task.FromResult<ISiteLookupSession?>(session); }
        public string? SaveIcon(byte[] bytes, string? mime) { var f = "icon" + Files.Count + ".png"; Files.Add(f); return f; }
        public bool IconExists(string file) => Files.Contains(file);
    }
    private static SiteLookup Good(string a, string? og, string? title) => new(a, true, 200, title, og, new byte[] { 1 }, "image/png", a);
    private static readonly DateTime Now = new(2026, 12, 1, 0, 0, 0, DateTimeKind.Utc);

    private static (MemoryRepo repo, Item link, Item file) Seed(string name = "https://github.com/")
    {
        var repo = new MemoryRepo();
        var link = new Item("l1", ItemType.Link, name, "https://github.com/");
        var file = new Item("f1", ItemType.File, "notes", @"C:\notes.txt");
        repo.Current.Items[link.Id] = link; repo.Current.Items[file.Id] = file;
        return (repo, link, file);
    }

    [Fact]
    public async Task SyncsOnlyLinksAndStoresNameAndIcon()
    {
        var (repo, _, _) = Seed();
        var session = new FakeSession(a => Good(a, "GitHub", "GitHub · Change is constant"));
        var env = new FakeEnv(DefaultBrowser.Edge, session);
        var report = await new SiteSyncService(repo, env, () => Now).Sync(null, false, false);
        Assert.Equal(SiteSyncState.Done, report.State); Assert.Equal(1, report.Synced);
        Assert.Equal(new[] { "https://github.com/" }, session.Asked);
        Assert.Equal("GitHub", repo.Current.SiteSync["l1"].Name);
        Assert.NotNull(repo.Current.SiteSync["l1"].IconFile);
        Assert.Equal(Now, repo.Current.SiteSync["l1"].SyncedAtUtc);
    }

    [Fact]
    public async Task AutomaticNameIsReplacedButUserNameIsKept()
    {
        var (repo, _, _) = Seed("https://github.com/");           // name equals the address: automatic
        var env = new FakeEnv(DefaultBrowser.Edge, new FakeSession(a => Good(a, "GitHub", null)));
        await new SiteSyncService(repo, env, () => Now).Sync(null, true, false);
        Assert.Equal("GitHub", repo.Current.Items["l1"].Name);

        repo.Current.Items["l1"] = repo.Current.Items["l1"] with { Name = "My code place" };   // the user typed this
        await new SiteSyncService(repo, env, () => Now).Sync(null, true, false);
        Assert.Equal("My code place", repo.Current.Items["l1"].Name);
        Assert.Equal("GitHub", repo.Current.SiteSync["l1"].Name);
    }

    [Fact]
    public async Task UnreachableSiteKeepsAddressAndGlobe()
    {
        var (repo, _, _) = Seed();
        var env = new FakeEnv(DefaultBrowser.Edge, new FakeSession(a => new SiteLookup(a, false, null, null, null, null, null, null)));
        var report = await new SiteSyncService(repo, env, () => Now).Sync(null, false, false);
        Assert.Equal(1, report.Unreachable);
        Assert.Equal("https://github.com/", repo.Current.Items["l1"].Name);
        Assert.Null(repo.Current.SiteSync["l1"].IconFile); Assert.False(repo.Current.SiteSync["l1"].Reachable);
    }

    [Fact]
    public async Task RestartRuleSkipsRecentlySyncedAndRetriesOldOnes()
    {
        var (repo, _, _) = Seed();
        var session = new FakeSession(a => Good(a, "GitHub", null));
        var env = new FakeEnv(DefaultBrowser.Edge, session);
        await new SiteSyncService(repo, env, () => Now).Sync(null, false, false);
        session.Asked.Clear();
        var r1 = await new SiteSyncService(repo, env, () => Now.AddDays(14)).Sync(null, false, false);
        Assert.Equal(1, r1.Skipped); Assert.Empty(session.Asked);
        var r2 = await new SiteSyncService(repo, env, () => Now.AddDays(16)).Sync(null, false, false);
        Assert.Equal(1, r2.Synced); Assert.Single(session.Asked);
    }

    [Fact]
    public async Task ManualSyncIgnoresTheFifteenDayRule()
    {
        var (repo, _, _) = Seed();
        var session = new FakeSession(a => Good(a, "GitHub", null));
        var env = new FakeEnv(DefaultBrowser.Edge, session);
        await new SiteSyncService(repo, env, () => Now).Sync(null, false, false);
        session.Asked.Clear();
        await new SiteSyncService(repo, env, () => Now.AddDays(1)).Sync(new[] { "l1" }, true, false);
        Assert.Single(session.Asked);
    }

    [Fact]
    public void SiteWithNoIconIsAlwaysDue()
    {
        var (repo, _, _) = Seed();
        repo.Current.SiteSync["l1"] = new SiteSyncRecord { Name = "GitHub", IconFile = null, SyncedAtUtc = Now, Reachable = true };
        var svc = new SiteSyncService(repo, new FakeEnv(DefaultBrowser.Edge, null), () => Now);
        Assert.Equal(new[] { "l1" }, svc.DueItemIds(repo.Current));
    }

    [Fact]
    public async Task OtherDefaultBrowserLeavesTheGenericIcon()
    {
        var (repo, _, _) = Seed();
        var report = await new SiteSyncService(repo, new FakeEnv(DefaultBrowser.Other, new FakeSession(_ => null)), () => Now).Sync(null, false, true);
        Assert.Equal(SiteSyncState.NoSupportedBrowser, report.State);
        Assert.Empty(repo.Current.SiteSync);
    }

    [Fact]
    public async Task ClosedBrowserGivesTheOpenBrowserNotice()
    {
        var (repo, _, _) = Seed();
        var env = new FakeEnv(DefaultBrowser.Edge, null);
        var report = await new SiteSyncService(repo, env, () => Now).Sync(null, false, false);
        Assert.Equal(SiteSyncState.BrowserClosed, report.State); Assert.False(env.StartedBrowser);
        await new SiteSyncService(repo, env, () => Now).Sync(null, false, true);
        Assert.True(env.StartedBrowser);
    }

    [Fact]
    public async Task ChangedAddressWhileSyncingIsNotOverwritten()
    {
        var (repo, _, _) = Seed();
        var session = new FakeSession(a => { repo.Current.Items["l1"] = repo.Current.Items["l1"] with { Target = "https://other.example/" }; return Good(a, "GitHub", null); });
        await new SiteSyncService(repo, new FakeEnv(DefaultBrowser.Edge, session), () => Now).Sync(null, true, false);
        Assert.False(repo.Current.SiteSync.ContainsKey("l1"));
    }

    [Fact]
    public async Task Browser_open_without_the_extension_is_reported_as_missing_extension_not_closed()
    {
        var (repo, _, _) = Seed();
        var report = await new SiteSyncService(repo, new FakeEnv(DefaultBrowser.Edge, null) { Running = true }, () => Now).Sync(null, true, false);
        Assert.Equal(SiteSyncState.ExtensionMissing, report.State);
        Assert.Empty(repo.Current.SiteSync);
    }
    [Fact]
    public async Task A_browser_we_just_started_that_has_no_extension_is_missing_extension()
    {
        var (repo, _, _) = Seed();
        var env = new FakeEnv(DefaultBrowser.Edge, null);
        var report = await new SiteSyncService(repo, env, () => Now).Sync(null, true, true);
        Assert.Equal(SiteSyncState.ExtensionMissing, report.State); Assert.True(env.StartedBrowser);
    }
}
