namespace StartApp.Presentation;

/// <summary>Owns resource-picker visibility, tab, chosen environment and search draft.
/// No commands, bindings or view access.</summary>
public sealed class ResourcePickerSession
{
    public bool IsOpen { get; set; }
    /// <summary>0 = סביבות (default), 1 = הרשימה המלאה.</summary>
    public int Tab { get; set; }
    /// <summary>The environment whose items are shown on the סביבות tab; null shows the environment list.</summary>
    public string? EnvironmentId { get; set; }
    public string Search { get; set; } = "";
}
