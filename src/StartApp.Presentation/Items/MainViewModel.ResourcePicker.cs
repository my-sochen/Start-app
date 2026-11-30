using System.Windows.Input;
using System.Collections.ObjectModel;
using StartApp.Core;

namespace StartApp.Presentation;

public sealed partial class MainViewModel
{
    /// <summary>בחר מסביבות קיימות in the add form: opens the existing-resource picker (settled Nov 11).</summary>
    public ICommand OpenPickerCommand { get; private set; } = null!;
    /// <summary>The two tabs: "0" סביבות (default), "1" הרשימה המלאה.</summary>
    public ICommand PickerTabCommand { get; private set; } = null!;
    /// <summary>Clicking an environment on the סביבות tab shows its items.</summary>
    public ICommand PickEnvironmentCommand { get; private set; } = null!;
    /// <summary>Back from an environment's items to the environment list.</summary>
    public ICommand PickerBackCommand { get; private set; } = null!;
    /// <summary>Clicking an item card adds it to the current environment at once; the picker stays open (per the design ledger).</summary>
    public ICommand PickResourceCommand { get; private set; } = null!;
    public ICommand ClosePickerCommand { get; private set; } = null!;

    private void InitResourcePickerCommands()
    {
        OpenPickerCommand = Cmd(_ => OpenPicker(), _ => InCreate || (InDetails && Selected != null && !ReadOnly));
        PickerTabCommand = Cmd(p => { _resourcePicker.Tab = p?.ToString() == "1" ? 1 : 0; _resourcePicker.EnvironmentId = null; Raise(nameof(PickerTab)); RefreshPicker(); }, p => PickerOpen);
        PickEnvironmentCommand = Cmd(p => { _resourcePicker.EnvironmentId = ((PickerEnvironment)p!).Id; RefreshPicker(); }, p => PickerOpen && p is PickerEnvironment);
        PickerBackCommand = Cmd(_ => { _resourcePicker.EnvironmentId = null; RefreshPicker(); }, _ => PickerOpen && _resourcePicker.EnvironmentId != null);
        PickResourceCommand = Cmd(p => PickResource((PickerRow)p!), p => p is PickerRow r && !r.Added && !ReadOnly && (Selected != null || InCreate));
        ClosePickerCommand = Cmd(_ => PickerOpen = false, _ => PickerOpen);
    }

    // ---- existing-resource picker (בחר מסביבות קיימות, per the design ledger): two tabs, סביבות (default)
    // and הרשימה המלאה. An environment's items and the full list are split into programs, sites and everything else. Search works in
    // both tabs. Clicking an item card adds it to the current environment immediately and the window stays open; items the
    // current environment already has are marked as added. ----
    /// <summary>One resource in the picker. Name is the catalog item's original name; Usage is the number of workspaces containing the same address.</summary>
    public sealed record PickerRow(string ItemId, string Name, string Target, int Usage, ItemType Type, bool Added, string? Description = null);
    public sealed record PickerEnvironment(string Id, string Name, int ItemCount);
    public sealed record PickerSection(string Title, IReadOnlyList<PickerRow> Rows);
    private readonly ResourcePickerSession _resourcePicker = new();
    public ObservableCollection<PickerEnvironment> PickerEnvironments { get; } = new();
    public ObservableCollection<PickerSection> PickerSections { get; } = new();
    public bool PickerOpen { get => _resourcePicker.IsOpen; private set { if (_resourcePicker.IsOpen != value) { _resourcePicker.IsOpen = value; Raise(nameof(PickerOpen)); } RaiseCommands(); } }
    /// <summary>0 = סביבות, 1 = הרשימה המלאה.</summary>
    public int PickerTab => _resourcePicker.Tab;
    /// <summary>True on the סביבות tab while no environment is chosen: the list of environments is shown.</summary>
    public bool PickerShowsEnvironments => PickerTab == 0 && _resourcePicker.EnvironmentId == null;
    /// <summary>True while items are listed (full list, or inside a chosen environment).</summary>
    public bool PickerShowsItems => !PickerShowsEnvironments;
    public bool PickerInEnvironment => PickerTab == 0 && _resourcePicker.EnvironmentId != null;
    public string PickerEnvironmentName => _current.Workspaces.FirstOrDefault(w => w.Id == _resourcePicker.EnvironmentId)?.Name ?? "";
    public bool PickerEmpty => PickerShowsEnvironments ? PickerEnvironments.Count == 0 : PickerSections.Count == 0;
    public string PickerSearch { get => _resourcePicker.Search; set { var search = value ?? ""; if (_resourcePicker.Search != search) { _resourcePicker.Search = search; Raise(nameof(PickerSearch)); } RefreshPicker(); } }
    private void RefreshPicker()
    {
        PickerEnvironments.Clear(); PickerSections.Clear();
        if (PickerOpen)
        {
            var wsId = InCreate ? "" : Selected?.Id ?? "";
            if (PickerShowsEnvironments)
                foreach (var e in ResourcePickerQuery.Environments(_current, wsId, _resourcePicker.Search))
                    PickerEnvironments.Add(new PickerEnvironment(e.Id, e.Name, e.ItemCount));
            else
            {
                var rows = ResourcePickerQuery.Items(_current, _resourcePicker.EnvironmentId, wsId, _resourcePicker.Search);
                foreach (var (title, list) in ResourcePickerQuery.Sections(rows))
                    PickerSections.Add(new PickerSection(title, list.Select(r => new PickerRow(r.ItemId, r.Name, r.Target, r.Usage, r.Type, r.Added || StagedInCreate(r.Type, r.Target), r.Description)).ToList()));
            }
        }
        Raise(nameof(PickerShowsEnvironments)); Raise(nameof(PickerShowsItems)); Raise(nameof(PickerInEnvironment));
        Raise(nameof(PickerEnvironmentName)); Raise(nameof(PickerEmpty)); RaiseCommands();
    }
    private void OpenPicker() { _resourcePicker.Tab = 0; _resourcePicker.EnvironmentId = null; _resourcePicker.Search = ""; Raise(nameof(PickerSearch)); Raise(nameof(PickerTab)); PickerOpen = true; RefreshPicker(); }
    /// <summary>While the create screen is open, "added" means already staged in the environment being created.</summary>
    private bool StagedInCreate(ItemType type, string target) => InCreate && _workspaceCreate.Items.Any(i => i.Type == type && i.Target == target);
    private void PickResource(PickerRow row)
    {
        if (InCreate)
        {
            // Create screen: the item is staged with the environment (saved when צור סביבה succeeds), with the same local name and description rules as below.
            var fromEnvC = _resourcePicker.EnvironmentId != null;
            var localNameC = fromEnvC && _current.Items.TryGetValue(row.ItemId, out var origC) && row.Name != origC.Name ? row.Name : "";
            AddCreateItem(new StagedCreateItem(row.Type, row.Target, localNameC, fromEnvC ? row.Description ?? "" : ""));
            Status = "Added to the new environment from an existing resource";
            RefreshPicker();
            return;
        }
        var wsId = Selected!.Id;
        // From a chosen environment the local name and description come along; from the full list the original item is added.
        var fromEnv = _resourcePicker.EnvironmentId != null;
        var localName = fromEnv && _current.Items.TryGetValue(row.ItemId, out var orig) && row.Name != orig.Name ? row.Name : null;
        if (Apply(c => c.AddToWorkspace(wsId, row.ItemId, null, localName, fromEnv ? row.Description : null)))
            Status = "Added to the environment from an existing resource";
        RefreshPicker();
    }

}
