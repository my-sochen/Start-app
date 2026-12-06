using StartApp.Core;

namespace StartApp.Presentation;

/// <summary>Owns new-workspace form values, exact dirty state and detached card preview.
/// No repository, commands, binding notifications or navigation access.</summary>
/// <summary>An item added on the create screen. It is written to the catalog only when the environment is created.</summary>
public sealed record StagedCreateItem(ItemType Type, string Target, string Name, string Description, LaunchConfig? Launch = null);

public sealed class WorkspaceCreateDraft
{
    public List<StagedCreateItem> Items { get; } = new();
    public string Name { get; set; } = "";
    public string Description { get; set; } = "";
    public string Category { get; set; } = Workspace.DefaultCategory;
    public string? AdvancedColorToRemember { get; set; }
    public string Color { get; set; } = "";
    public string ImagePath { get; set; } = "";
    /// <summary>Create-in-steps position (1 details, 2 card design, 3 items) and the "set as default" choice made in step 1.</summary>
    public int Step { get; set; } = 1;
    public bool MakeDefault { get; set; }
    public bool IsDirty => Name.Length > 0 || Description.Length > 0 || Category != Workspace.DefaultCategory || Color.Length > 0 || ImagePath.Length > 0 || MakeDefault || Items.Count > 0;
    public Workspace Preview => new()
    {
        Name = string.IsNullOrWhiteSpace(Name) ? "פרויקט חדש" : Name,
        Category = Category,
        Color = string.IsNullOrWhiteSpace(Color) ? WorkspaceColors.Default : Color,
        ImagePath = ImagePath
    };
}
