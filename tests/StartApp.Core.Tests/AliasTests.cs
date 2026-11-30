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
}
