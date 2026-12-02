using StartApp.Presentation;
using Xunit;

/// <summary>Help menu (approved 29.11): one online-guide link; the target is a real page of the project site.</summary>
public class OnlineGuideTests
{
    [Fact] public void Guide_link_is_an_https_page_of_the_project_site()
    {
        Assert.True(Uri.TryCreate(OnlineGuide.Url, UriKind.Absolute, out var uri));
        Assert.Equal("https", uri!.Scheme);
        Assert.Equal("my-sochen.github.io", uri.Host);
        Assert.EndsWith("/Start-app/docs.html", uri.AbsolutePath);
    }

    [Fact] public void Guide_menu_label_is_hebrew()
    {
        Assert.Equal("מדריך מקוון", OnlineGuide.MenuLabel);
    }
}
