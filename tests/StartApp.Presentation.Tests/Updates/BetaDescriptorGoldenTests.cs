using System.Text;
using StartApp.Presentation;
namespace StartApp.Presentation.Tests;
// The golden file is produced by .github/release/build_beta_descriptor.py (its Python test
// asserts byte equality). Here the SAME bytes go through the app's own descriptor parser, so a
// descriptor the tool emits cannot be one the app rejects.
public sealed class BetaDescriptorGoldenTests
{
    private static readonly DateTimeOffset Now=new(2026,12,2,9,0,0,TimeSpan.Zero);
    private static byte[] Golden()
    {
        var dir=new DirectoryInfo(AppContext.BaseDirectory);
        while(dir is not null && !File.Exists(Path.Combine(dir.FullName,".github","release","tests","golden","approved-beta-notice.golden.json")))dir=dir.Parent;
        Assert.NotNull(dir);
        return File.ReadAllBytes(Path.Combine(dir!.FullName,".github","release","tests","golden","approved-beta-notice.golden.json"));
    }
    [Fact]public void Tool_golden_output_passes_the_app_descriptor_parser()
    {
        var release=MainBetaNoticeSource.ParseDescriptor(Golden(),Now);
        Assert.NotNull(release);
        Assert.Equal("installer-v1",release!.Layout);
        Assert.Equal("CTW-Launcher-Setup-0.2.0-beta.2.exe",release.Asset);
        Assert.Equal("0.2.0-beta.2",release.Version);
    }
    [Fact]public void Golden_with_prototype_layout_or_zip_name_is_rejected_by_the_app()
    {
        var text=Encoding.UTF8.GetString(Golden());
        Assert.ThrowsAny<InvalidDataException>(()=>MainBetaNoticeSource.ParseDescriptor(Encoding.UTF8.GetBytes(text.Replace("installer-v1","portable-v1")),Now));
        Assert.ThrowsAny<InvalidDataException>(()=>MainBetaNoticeSource.ParseDescriptor(Encoding.UTF8.GetBytes(text.Replace("CTW-Launcher-Setup-0.2.0-beta.2.exe","StartApp-win-x64.zip")),Now));
        Assert.ThrowsAny<InvalidDataException>(()=>MainBetaNoticeSource.ParseDescriptor(Encoding.UTF8.GetBytes(text.Replace("CTW-Launcher-Setup-0.2.0-beta.2.exe","CTW-Launcher-Setup-0.2.0-beta.3.exe")),Now));
    }
}
