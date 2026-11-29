using StartApp.Presentation;

public class ResourcePickerSessionTests
{
    [Fact] public void Closed_by_default_on_the_environments_tab_with_no_environment_and_empty_search()
    {
        var s = new ResourcePickerSession();
        Assert.False(s.IsOpen); Assert.Equal(0, s.Tab); Assert.Null(s.EnvironmentId); Assert.Equal("", s.Search);
    }
    [Fact] public void Sessions_keep_independent_state()
    {
        var a = new ResourcePickerSession { IsOpen = true, Tab = 1, Search = "x", EnvironmentId = "w1" };
        var b = new ResourcePickerSession { IsOpen = true };
        Assert.Equal(1, a.Tab); Assert.Equal(0, b.Tab); Assert.Null(b.EnvironmentId); Assert.Equal("", b.Search);
    }
}
