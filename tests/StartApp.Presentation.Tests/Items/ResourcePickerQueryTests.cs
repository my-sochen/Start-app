using System.Text.Json;
using StartApp.Core;
using StartApp.Presentation;

public class ResourcePickerQueryTests
{
    private static Store Fixture()
    {
        var s = new Store();
        s.Items.Add("b", new("b", ItemType.Link, "Beta", "https://same.example/"));
        s.Items.Add("a", new("a", ItemType.Link, "Alpha", "https://alpha.example/"));
        s.Items.Add("case", new("case", ItemType.Link, "alpha", "https://case.example/"));
        s.Items.Add("f", new("f", ItemType.File, "File", @"C:\file.txt"));
        s.Items.Add("p", new("p", ItemType.Program, "Prog", @"C:\p.exe"));
        s.Workspaces.Add(new() { Id="w1", Name="One", Items=new() { new("b", Name:"Local name"), new("b"), new("a") } });
        s.Workspaces.Add(new() { Id="w2", Name="Two", Items=new() { new("b"), new("f") } });
        s.Workspaces.Add(new() { Id="w3", Name="Three", Items=new() });
        return s;
    }

    [Fact] public void Full_list_reads_original_names_and_counts_workspaces_not_duplicate_instances()
    {
        var rows = ResourcePickerQuery.Items(Fixture(), null, "w3", "").ToArray();
        Assert.Equal("b", rows[0].ItemId);
        Assert.Equal("Beta", rows[0].Name);
        Assert.Equal(2, rows[0].Usage);
        Assert.Equal(5, rows.Length);
    }

    [Fact] public void An_environment_lists_only_its_own_items_once_each()
    {
        var rows = ResourcePickerQuery.Items(Fixture(), "w1", "w3", "").ToArray();
        Assert.Equal(new[] { "b", "a" }, rows.Select(x => x.ItemId));
    }

    [Theory]
    [InlineData("BETA", "b")]
    [InlineData("SAME.EXAMPLE", "b")]
    [InlineData("case.example", "case")]
    public void Searches_names_and_targets_case_insensitively(string query, string id)
    {
        Assert.Equal(id, Assert.Single(ResourcePickerQuery.Items(Fixture(), null, "w3", query)).ItemId);
    }

    [Fact] public void Items_the_current_environment_already_has_are_marked_added()
    {
        var rows = ResourcePickerQuery.Items(Fixture(), null, "w1", "").ToDictionary(r => r.ItemId);
        Assert.True(rows["b"].Added); Assert.True(rows["a"].Added);
        Assert.False(rows["f"].Added); Assert.False(rows["p"].Added);
    }

    [Fact] public void Environments_exclude_the_current_one_filter_by_name_and_count_distinct_items()
    {
        var all = ResourcePickerQuery.Environments(Fixture(), "w3", "").ToArray();
        Assert.Equal(new[] { "One", "Two" }, all.Select(e => e.Name));
        Assert.Equal(2, all[0].ItemCount); // b appears twice, counted once
        Assert.Equal("Two", Assert.Single(ResourcePickerQuery.Environments(Fixture(), "w3", "tw")).Name);
        Assert.DoesNotContain(ResourcePickerQuery.Environments(Fixture(), "w1", ""), e => e.Id == "w1");
    }

    [Fact] public void Sections_are_programs_then_sites_then_files_and_folders_and_empty_ones_are_left_out()
    {
        var sections = ResourcePickerQuery.Sections(ResourcePickerQuery.Items(Fixture(), null, "w3", ""));
        Assert.Equal(new[] { "תוכנות", "אתרים", "קבצים ותיקיות" }, sections.Select(s => s.Title));
        var onlyFile = ResourcePickerQuery.Sections(ResourcePickerQuery.Items(Fixture(), "w2", "w3", "file"));
        Assert.Equal("קבצים ותיקיות", Assert.Single(onlyFile).Title);
    }

    [Fact] public void Reading_leaves_the_entire_store_unchanged()
    {
        var s = Fixture(); var before = JsonSerializer.Serialize(s);
        _ = ResourcePickerQuery.Items(s, null, "w1", "").ToArray(); _ = ResourcePickerQuery.Environments(s, "w1", "").ToArray();
        Assert.Equal(before, JsonSerializer.Serialize(s));
    }
}
