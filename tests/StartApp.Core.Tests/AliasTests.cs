using StartApp.Core;
using Xunit;
namespace StartApp.Core.Tests;

public class AliasTests
{
    [Fact] public void Alias_is_the_instance_name_and_the_original_name_stays_on_the_item()
    {
        var c = new Catalog(new Store()); var w = c.CreateWorkspace("w");
        var it = c.GetOrAddItem(ItemType.Link, "example.com", "https://example.com/"); var m = c.AddToWorkspace(w.Id, it.Id);
        c.UpdateInstance(w.Id, m.Id!, "my site", null);
        var saved = c.Store.Workspaces.Single().Items.Single();
        Assert.Equal("my site", saved.Name); Assert.Equal("example.com", c.Store.Items[saved.ItemId].Name);
    }
    [Fact] public void Changing_a_site_address_gives_a_domain_name_and_keeps_the_alias()
    {
        var c = new Catalog(new Store()); var w = c.CreateWorkspace("w");
        var it = c.GetOrAddItem(ItemType.Link, "Old Title", "https://old.example/"); var m = c.AddToWorkspace(w.Id, it.Id, null, "mine");
        var n = c.ReplaceTargetLocal(w.Id, m.Id!, "https://www.new.example/page");
        Assert.Equal("new.example", n.Name); Assert.Equal("mine", c.Store.Workspaces.Single().Items.Single().Name);
    }
    [Fact] public void Changing_a_file_address_gives_the_file_name_and_keeps_the_alias()
    {
        var c = new Catalog(new Store()); var w = c.CreateWorkspace("w");
        var it = c.GetOrAddItem(ItemType.File, "a.txt", "C:\\a.txt"); var m = c.AddToWorkspace(w.Id, it.Id, null, "notes");
        var n = c.ReplaceTargetLocal(w.Id, m.Id!, "C:\\docs\\b.txt");
        Assert.Equal("b.txt", n.Name); Assert.Equal("notes", c.Store.Workspaces.Single().Items.Single().Name);
    }
    [Fact] public void Blank_alias_means_no_alias_and_a_name_equal_to_the_original_is_not_an_alias()
    {
        var c = new Catalog(new Store()); var w = c.CreateWorkspace("w");
        var it = c.GetOrAddItem(ItemType.Link, "example.com", "https://example.com/"); var m = c.AddToWorkspace(w.Id, it.Id, null, "mine");
        c.UpdateInstance(w.Id, m.Id!, "   ", null); Assert.Null(c.Store.Workspaces.Single().Items.Single().Name);
        c.UpdateInstance(w.Id, m.Id!, "example.com", null); Assert.Null(c.Store.Workspaces.Single().Items.Single().Name);
        var m2 = c.AddToWorkspace(w.Id, it.Id, null, "example.com"); Assert.Null(c.Store.Workspaces.Single().Items.Single(x => x.Id == m2.Id).Name);
    }
    [Fact] public void Copying_an_item_with_an_alias_to_another_workspace_keeps_the_alias_and_without_alias_adds_none()
    {
        var c = new Catalog(new Store()); var a = c.CreateWorkspace("a"); var b = c.CreateWorkspace("b");
        var it = c.GetOrAddItem(ItemType.Link, "example.com", "https://example.com/"); var m = c.AddToWorkspace(a.Id, it.Id, null, "mine"); var n = c.AddToWorkspace(a.Id, it.Id);
        var c1 = c.AddToWorkspace(b.Id, it.Id, null, m.Name); var c2 = c.AddToWorkspace(b.Id, it.Id, null, n.Name ?? it.Name);
        Assert.Equal("mine", c1.Name); Assert.Null(c2.Name);
    }
    [Fact] public void An_alias_equal_to_the_new_automatic_name_after_an_address_change_is_dropped()
    {
        var c = new Catalog(new Store()); var w = c.CreateWorkspace("w");
        var it = c.GetOrAddItem(ItemType.Link, "old.example", "https://old.example/"); var m = c.AddToWorkspace(w.Id, it.Id, null, "new.example");
        c.ReplaceTargetLocal(w.Id, m.Id!, "https://new.example/");
        Assert.Null(c.Store.Workspaces.Single().Items.Single().Name);
    }
    [Fact] public void Alias_only_update_keeps_the_local_description_when_the_caller_passes_it()
    {
        var c = new Catalog(new Store()); var w = c.CreateWorkspace("w");
        var it = c.GetOrAddItem(ItemType.Link, "example.com", "https://example.com/"); var m = c.AddToWorkspace(w.Id, it.Id, null, null, "my note");
        c.UpdateInstance(w.Id, m.Id!, "alias", c.Store.Workspaces.Single().Items.Single().Description);
        var saved = c.Store.Workspaces.Single().Items.Single(); Assert.Equal("alias", saved.Name); Assert.Equal("my note", saved.Description);
    }
}
