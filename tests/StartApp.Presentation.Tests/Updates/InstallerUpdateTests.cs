using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Nodes;
using StartApp.Presentation;

namespace StartApp.Presentation.Tests;

public class InstallerUpdateTests
{
    private const string Version = "0.2.0-beta.2";
    private static readonly string Name = "CTW-Launcher-Setup-" + Version + ".exe";
    private static readonly DateTimeOffset Now = new(2026, 11, 18, 0, 0, 0, TimeSpan.Zero);
    private static readonly byte[] Exe = [0x4D, 0x5A, 1, 2, 3, 4, 5, 6];

    private sealed class Transport(byte[] bytes) : IUpdatePackageTransport
    {
        public string? Path;
        public Task DownloadAsync(ApprovedUpdate update, string destinationPath, IProgress<int>? progress, CancellationToken cancellationToken)
        { Path = destinationPath; File.WriteAllBytes(destinationPath, bytes); progress?.Report(100); return Task.CompletedTask; }
    }

    private static ApprovedUpdate Offer(byte[] bytes, string? sha = null, long? size = null, string? layout = InstallerUpdateStager.Layout) =>
        new(Version, new string('a', 40), sha ?? Convert.ToHexStringLower(SHA256.HashData(bytes)), $"1/2/{size ?? bytes.LongLength}/3", layout);

    private static string Root() => Path.Combine(Path.GetTempPath(), "ctw-installer-test-" + Guid.NewGuid().ToString("N"));

    [Fact] public async Task Verified_installer_is_staged_with_the_expected_name()
    {
        var root = Root();
        try
        {
            var staged = await InstallerUpdateStager.StageAsync(Offer(Exe), new Transport(Exe), root, null, CancellationToken.None);
            Assert.Equal(Version, staged.Version);
            Assert.Equal(Name, Path.GetFileName(staged.InstallerPath));
            Assert.Equal(Exe, File.ReadAllBytes(staged.InstallerPath));
        }
        finally { if (Directory.Exists(root)) Directory.Delete(root, true); }
    }

    [Fact] public async Task Wrong_hash_wrong_size_and_not_an_exe_are_rejected_and_cleaned_up()
    {
        var root = Root();
        try
        {
            await Assert.ThrowsAsync<UpdatePackageVerificationException>(() => InstallerUpdateStager.StageAsync(Offer(Exe, sha: new string('0', 64)), new Transport(Exe), root, null, CancellationToken.None));
            await Assert.ThrowsAsync<UpdatePackageVerificationException>(() => InstallerUpdateStager.StageAsync(Offer(Exe, size: Exe.Length + 1), new Transport(Exe), root, null, CancellationToken.None));
            var notExe = Encoding.ASCII.GetBytes("PK-not-an-exe");
            await Assert.ThrowsAsync<UpdatePackageVerificationException>(() => InstallerUpdateStager.StageAsync(Offer(notExe), new Transport(notExe), root, null, CancellationToken.None));
            Assert.Empty(Directory.GetDirectories(root));
        }
        finally { if (Directory.Exists(root)) Directory.Delete(root, true); }
    }

    [Fact] public async Task Only_beta_installer_offers_are_accepted()
    {
        var root = Root();
        await Assert.ThrowsAsync<UpdatePackageVerificationException>(() => InstallerUpdateStager.StageAsync(Offer(Exe, layout: null), new Transport(Exe), root, null, CancellationToken.None));
        var proto = Offer(Exe) with { Version = "0.2.0-proto.2" };
        var spy = new Transport(Exe);
        await Assert.ThrowsAsync<UpdatePackageVerificationException>(() => InstallerUpdateStager.StageAsync(proto, spy, root, null, CancellationToken.None));
        Assert.Null(spy.Path); // refused before any download
        Assert.False(Directory.Exists(root) && Directory.GetDirectories(root).Length > 0);
    }

    [Fact] public async Task Installer_changed_after_verification_is_not_started()
    {
        var root = Root();
        try
        {
            var staged = await InstallerUpdateStager.StageAsync(Offer(Exe), new Transport(Exe), root, null, CancellationToken.None);
            Assert.NotNull(staged.Sha256);
            File.WriteAllBytes(staged.InstallerPath, [0x4D, 0x5A, 9, 9, 9]);
            Assert.Throws<InvalidOperationException>(() => InstallerUpdateLauncher.Launch(staged, false, false));
        }
        finally { if (Directory.Exists(root)) Directory.Delete(root, true); }
    }

    [Fact] public void Old_staged_installer_folders_are_removed_and_recent_ones_kept()
    {
        var root = Root(); Directory.CreateDirectory(root);
        try
        {
            var old = Directory.CreateDirectory(Path.Combine(root, "installer-old")); var recent = Directory.CreateDirectory(Path.Combine(root, "installer-recent")); var other = Directory.CreateDirectory(Path.Combine(root, "keep-me"));
            old.LastWriteTimeUtc = DateTime.UtcNow.AddDays(-3); other.LastWriteTimeUtc = DateTime.UtcNow.AddDays(-3);
            InstallerUpdateStager.CleanupOld(root, TimeSpan.FromDays(1));
            Assert.False(Directory.Exists(old.FullName)); Assert.True(Directory.Exists(recent.FullName)); Assert.True(Directory.Exists(other.FullName));
        }
        finally { if (Directory.Exists(root)) Directory.Delete(root, true); }
    }

    [Fact] public void Setup_arguments_are_silent_per_user_and_keep_the_users_choices()
    {
        var args = InstallerUpdateLauncher.BuildArguments(true, false, @"C:\x\setup.log");
        Assert.Contains("/VERYSILENT", args); Assert.Contains("/RELAUNCH=1", args); Assert.Contains("/NORESTART", args);
        Assert.Contains("/TASKS=\"desktopicon\"", args);
        Assert.Contains("/TASKS=\"desktopicon,startup\"", InstallerUpdateLauncher.BuildArguments(true, true, "l"));
        Assert.Contains("/TASKS=\"\"", InstallerUpdateLauncher.BuildArguments(false, false, "l"));
    }

    private static JsonObject Doc(string asset, string layout) => new()
    {
        ["schema"] = 1, ["revision"] = 1, ["channel"] = "beta-notice", ["generated_utc"] = "2026-11-17T23:00:00Z", ["expires_utc"] = "2026-11-18T01:00:00Z",
        ["releases"] = new JsonArray(new JsonObject {
            ["version"] = Version, ["tag"] = "v" + Version, ["commit"] = new string('a', 40), ["sha256"] = new string('b', 64),
            ["release_id"] = 1, ["asset_id"] = 2, ["size"] = 10, ["asset"] = asset, ["layout"] = layout, ["approval_record_id"] = "synthetic-not-approval" })
    };
    private static ValidatedCatalog Parse(JsonObject d, string channel) => ApprovedCatalogContract.Parse(Encoding.UTF8.GetBytes(d.ToJsonString()), Now, new(65536, 128, TimeSpan.FromDays(1), TimeSpan.FromDays(1)), null, channel);

    [Fact] public void Beta_notice_accepts_the_installer_record_but_the_prototype_catalog_never_does()
    {
        var release = Parse(Doc(Name, "installer-v1"), "beta-notice").Releases.Single();
        Assert.Equal((Name, "installer-v1"), (release.Asset, release.Layout));
        Assert.Throws<InvalidDataException>(() => Parse(Doc("StartApp-win-x64.zip", "portable-v1"), "prototype")); // beta version is not a prototype version
        var proto = Doc("CTW-Launcher-Setup-0.2.0-proto.2.exe", "installer-v1");
        var rec = proto["releases"]![0]!; rec["version"] = "0.2.0-proto.2"; rec["tag"] = "v0.2.0-proto.2";
        Assert.Throws<InvalidDataException>(() => Parse(proto, "prototype"));
    }

    [Theory]
    [InlineData("CTW-Launcher-Setup-0.2.0-beta.9.exe", "installer-v1")]   // wrong version in name
    [InlineData("StartApp-win-x64.zip", "installer-v1")]                   // zip with installer layout
    [InlineData("CTW-Launcher-Setup-0.2.0-beta.2.exe", "portable-v1")]     // installer with portable layout
    [InlineData("setup.exe", "installer-v1")]
    public void Crossed_or_misnamed_installer_records_are_rejected(string asset, string layout) =>
        Assert.Throws<InvalidDataException>(() => Parse(Doc(asset, layout), "beta-notice"));

    [Fact] public void Beta_notice_is_installer_only_so_a_zip_record_is_rejected() =>
        Assert.Throws<InvalidDataException>(() => Parse(Doc("StartApp-win-x64.zip", "portable-v1"), "beta-notice"));

    [Fact] public void Longest_valid_installer_name_fits_the_asset_limit()
    {
        var v = "999999999.999999999.999999999-beta.999999999";
        var d = Doc("CTW-Launcher-Setup-" + v + ".exe", "installer-v1");
        var rec = d["releases"]![0]!; rec["version"] = v; rec["tag"] = "v" + v;
        Assert.Single(Parse(d, "beta-notice").Releases);
    }
}
