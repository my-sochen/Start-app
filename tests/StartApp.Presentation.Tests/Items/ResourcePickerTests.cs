using StartApp.Core;
using StartApp.Presentation;
using StartApp.Storage.Json;
using Xunit;

/// <summary>בחר מסביבות קיימות (design ledger): two tabs, סביבות (default) and הרשימה המלאה; an environment's items and the full list are split
/// into programs, sites and everything else; search works in both tabs; clicking an item card adds it to the current environment at once and
/// the window stays open; items the current environment already has are marked as added.</summary>
public class ResourcePickerTests
{
    private static string Tmp() => Path.Combine(Path.GetTempPath(), "sa-" + Guid.NewGuid().ToString("N"), "store.json");

    private static MainViewModel Vm(JsonStore repo, string name = "w")
    {
        var vm = new MainViewModel(repo, new NotImplementedLauncher());
        vm.NewName = name; vm.CreateAndOpenDetails();
        return vm;
    }
    private static void AddLink(MainViewModel vm, string url, string name)
    { vm.NewItemType = ItemType.Link; vm.NewTarget = url; vm.NewItemName = name; vm.AddItemCommand.Execute(null); }

    /// <summary>Two environments: "src" holds a site, a program and a file; "dst" (current) is empty.</summary>
    private static (MainViewModel vm, string srcId) Seeded(JsonStore repo)
    {
        var vm = Vm(repo, "src");
        var srcId = vm.Selected!.Id;
        AddLink(vm, "https://example.com/", "my local name");
        vm.NewItemType = ItemType.Program; vm.NewTarget = "C:\\Apps\\tool.exe"; vm.AddItemCommand.Execute(null);
        vm.NewItemType = ItemType.File; vm.NewTarget = "C:\\a.txt"; vm.AddItemCommand.Execute(null);
        vm.NewName = "dst"; vm.CreateAndOpenDetails();
        return (vm, srcId);
    }

    [Fact] public void Opens_on_the_environments_tab_listing_other_environments_only()
    {
        using var repo = new JsonStore(Tmp());
        var (vm, srcId) = Seeded(repo);
        vm.OpenPickerCommand.Execute(null);
        Assert.True(vm.PickerOpen); Assert.Equal(0, vm.PickerTab); Assert.True(vm.PickerShowsEnvironments);
        var env = Assert.Single(vm.PickerEnvironments);
        Assert.Equal(srcId, env.Id); Assert.Equal("src", env.Name); Assert.Equal(3, env.ItemCount);
    }

    [Fact] public void Clicking_an_environment_shows_its_items_split_programs_sites_files_folders_with_the_environments_own_names()
    {
        using var repo = new JsonStore(Tmp());
        var (vm, _) = Seeded(repo);
        vm.OpenPickerCommand.Execute(null);
        vm.PickEnvironmentCommand.Execute(vm.PickerEnvironments.Single());
        Assert.True(vm.PickerInEnvironment); Assert.Equal("src", vm.PickerEnvironmentName);
        Assert.Equal(new[] { "תוכנות", "אתרים", "קבצים" }, vm.PickerSections.Select(s => s.Title));
        Assert.Equal("my local name", vm.PickerSections[1].Rows.Single().Name); // inside an environment the row shows that environment's own name
        vm.PickerBackCommand.Execute(null);
        Assert.True(vm.PickerShowsEnvironments); Assert.False(vm.PickerBackCommand.CanExecute(null));
    }

    [Fact] public void Full_list_tab_shows_every_item_in_the_same_split()
    {
        using var repo = new JsonStore(Tmp());
        var (vm, _) = Seeded(repo);
        vm.OpenPickerCommand.Execute(null);
        vm.PickerTabCommand.Execute("1");
        Assert.Equal(1, vm.PickerTab); Assert.True(vm.PickerShowsItems);
        Assert.Equal(3, vm.PickerSections.Sum(s => s.Rows.Count));
        vm.PickerTabCommand.Execute("0");
        Assert.True(vm.PickerShowsEnvironments);
    }

    [Fact] public void Search_works_in_both_tabs()
    {
        using var repo = new JsonStore(Tmp());
        var (vm, _) = Seeded(repo);
        vm.OpenPickerCommand.Execute(null);
        vm.PickerSearch = "nothing";
        Assert.Empty(vm.PickerEnvironments); Assert.True(vm.PickerEmpty);
        vm.PickerSearch = "SR";
        Assert.Single(vm.PickerEnvironments);
        vm.PickerTabCommand.Execute("1");
        vm.PickerSearch = "tool";
        Assert.Equal("tool.exe", Assert.Single(Assert.Single(vm.PickerSections).Rows).Name);
        vm.PickerSearch = "example";
        Assert.Equal("example.com", Assert.Single(Assert.Single(vm.PickerSections).Rows).Name); // address matches too
    }

    [Fact] public void Clicking_an_item_adds_it_at_once_marks_it_added_and_keeps_the_window_open()
    {
        using var repo = new JsonStore(Tmp());
        var (vm, _) = Seeded(repo);
        vm.OpenPickerCommand.Execute(null);
        vm.PickerTabCommand.Execute("1");
        var row = vm.PickerSections.SelectMany(s => s.Rows).Single(r => r.Name == "example.com");
        Assert.True(vm.PickResourceCommand.CanExecute(row));
        vm.PickResourceCommand.Execute(row);
        Assert.True(vm.PickerOpen);
        Assert.Equal("example.com", vm.Items.Single().Name);
        Assert.True(vm.PickerSections.SelectMany(s => s.Rows).Single(r => r.Name == "example.com").Added);
        Assert.False(vm.PickResourceCommand.CanExecute(vm.PickerSections.SelectMany(s => s.Rows).Single(r => r.Name == "example.com")));
        vm.PickResourceCommand.Execute(vm.PickerSections.SelectMany(s => s.Rows).Single(r => r.Name == "tool.exe"));
        Assert.Equal(2, vm.Items.Count); // several in a row without reopening
    }

    [Fact] public void Picking_from_an_environment_copies_its_local_name_and_description()
    {
        using var repo = new JsonStore(Tmp());
        var vm = Vm(repo, "src");
        vm.NewItemType = ItemType.Link; vm.NewTarget = "https://example.com/"; vm.NewItemName = "local name"; vm.NewDescription = "local description"; vm.AddItemCommand.Execute(null);
        vm.NewName = "dst"; vm.CreateAndOpenDetails();
        vm.OpenPickerCommand.Execute(null);
        vm.PickEnvironmentCommand.Execute(vm.PickerEnvironments.Single());
        vm.PickResourceCommand.Execute(vm.PickerSections.SelectMany(s => s.Rows).Single());
        var mine = repo.Load().Workspaces.Single(w => w.Id == vm.Selected!.Id).Items.Single();
        Assert.Equal("local name", mine.Name);
        Assert.Equal("local description", mine.Description);
    }

    [Fact] public void An_item_added_here_gets_no_local_name_and_the_source_environment_keeps_its_own()
    {
        using var repo = new JsonStore(Tmp());
        var (vm, srcId) = Seeded(repo);
        vm.OpenPickerCommand.Execute(null);
        vm.PickerTabCommand.Execute("1");
        vm.PickResourceCommand.Execute(vm.PickerSections.SelectMany(s => s.Rows).Single(r => r.Name == "example.com"));
        var s = repo.Load();
        Assert.Equal("my local name", s.Workspaces.Single(w => w.Id == srcId).Items.First().Name);
        var mine = s.Workspaces.Single(w => w.Id == vm.Selected!.Id).Items.Single();
        Assert.Null(mine.Name);
    }

    [Fact] public void Reopening_starts_again_on_the_environments_tab_with_an_empty_search()
    {
        using var repo = new JsonStore(Tmp());
        var (vm, _) = Seeded(repo);
        vm.OpenPickerCommand.Execute(null); vm.PickerTabCommand.Execute("1"); vm.PickerSearch = "x";
        vm.ClosePickerCommand.Execute(null);
        vm.OpenPickerCommand.Execute(null);
        Assert.Equal(0, vm.PickerTab); Assert.Equal("", vm.PickerSearch);
    }

    [Fact] public void Address_existing_only_in_another_workspace_adds_without_a_duplicate_warning()
    {
        using var repo = new JsonStore(Tmp());
        var vm = Vm(repo);
        AddLink(vm, "https://example.com/", "");
        vm.NewName = "w2"; vm.CreateAndOpenDetails();
        vm.NewItemType = ItemType.Link; vm.NewTarget = "https://example.com/"; vm.AddItemCommand.Execute(null);
        Assert.False(vm.DuplicatePending); // the warning is only for the current workspace
        Assert.Single(vm.Items);
    }
}

/// <summary>לכידה (settled Nov 12 07:14-07:45): the list is a snapshot of what the scan reported, read-only; adds to a new workspace (checked by default)
/// or to an existing one side by side, staged until שמור; duplicates warn per drag or once for a group; X resets, חזור keeps the snapshot.</summary>
public class CaptureViewModelTests
{
    private static string Tmp() => Path.Combine(Path.GetTempPath(), "sa-" + Guid.NewGuid().ToString("N"), "store.json");
    private sealed class FakeCapturer : IOpenItemCapturer
    {
        public List<CapturedItem> Items = new()
        {
            new(ItemType.Program, "Notepad", "C:\\Windows\\notepad.exe"),
            new(ItemType.Folder, "proj", "D:\\proj"),
            new(ItemType.Link, "example.com", "https://example.com/"),
        };
        public int Scans;
        public CaptureScan Scan() { Scans++; return new(Items.ToList(), new[] { "Files: not detected" }); }
    }
    private static (MainViewModel vm, FakeCapturer cap, JsonStore repo) Make(Action<MainViewModel>? setup = null)
    {
        var repo = new JsonStore(Tmp()); var cap = new FakeCapturer();
        var vm = new MainViewModel(repo, new NotImplementedLauncher(), capturer: cap) { ScanMinVisible = TimeSpan.Zero };
        setup?.Invoke(vm);
        return (vm, cap, repo);
    }
    /// <summary>The scan runs in the background now; wait for it before reading the capture rows.</summary>
    private static void ScanDone(MainViewModel vm)
    {
        Assert.NotNull(vm.CurrentScan);
        Assert.True(vm.CurrentScan!.Wait(TimeSpan.FromSeconds(15)), "scan did not finish");
        vm.CurrentScan!.GetAwaiter().GetResult();
        Assert.False(vm.IsScanning);
    }
    private static void Ws(MainViewModel vm, string name) { vm.NewName = name; vm.CreateAndOpenDetails(); vm.BackCommand.Execute(null); }
    private static Workspace Find(MainViewModel vm, string name) => vm.Workspaces.Single(w => w.Name == name);
    private static int Saved(JsonStore repo, string ws) => repo.Load().Workspaces.Single(w => w.Name == ws).Items.Count;

    [Fact] public void New_workspace_capture_scans_shows_rows_all_checked_and_creates_only_checked_items()
    {
        var (vm, cap, repo) = Make(); using var _ = repo;
        vm.CaptureNewCommand.Execute(null); ScanDone(vm);
        Assert.True(vm.IsCaptureNew); Assert.Equal(1, cap.Scans);
        Assert.Equal(3, vm.CaptureRows.Count); Assert.All(vm.CaptureRows, r => Assert.True(r.IsChecked));
        Assert.Contains("Files: not detected", vm.CaptureNotes);
        vm.CaptureRows.Single(r => r.Name == "proj").IsChecked = false;
        vm.NewName = "from capture";
        vm.CaptureCreateCommand.Execute(null);
        Assert.False(vm.CaptureOpen); Assert.True(vm.InDetails);
        var w = repo.Load(); var ws = w.Workspaces.Single();
        Assert.Equal(2, ws.Items.Count);
        Assert.Equal(new[] { "C:\\Windows\\notepad.exe", "https://example.com/" }.OrderBy(x => x, StringComparer.Ordinal), ws.Items.Select(m => w.Items[m.ItemId].Target).OrderBy(x => x, StringComparer.Ordinal));
        Assert.Empty(vm.CaptureRows);
    }

    [Fact] public void Create_needs_a_name_and_a_typed_name_then_X_asks_before_discarding()
    {
        var (vm, _, repo) = Make(); using var _ = repo;
        vm.CaptureNewCommand.Execute(null); ScanDone(vm);
        Assert.False(vm.CaptureCreateCommand.CanExecute(null));
        vm.NewName = "typed";
        vm.CaptureCloseCommand.Execute(null);
        Assert.True(vm.UnsavedOpen); Assert.True(vm.UnsavedForCapture); Assert.True(vm.CaptureOpen);
        vm.CloseUnsavedCommand.Execute(null);               // the dialog's X: back to the capture screen, nothing lost
        Assert.True(vm.CaptureOpen); Assert.Equal("typed", vm.NewName); Assert.Equal(3, vm.CaptureRows.Count);
        vm.CaptureCloseCommand.Execute(null); vm.ExitWithoutSavingCommand.Execute(null);
        Assert.False(vm.CaptureOpen); Assert.Empty(repo.Load().Workspaces); Assert.Equal("", vm.NewName);
    }

    [Fact] public void Existing_mode_staging_is_not_saved_until_Save_and_the_capture_list_stays_open()
    {
        var (vm, _, repo) = Make(v => { Ws(v, "A"); }); using var _ = repo;
        vm.CaptureExistingCommand.Execute(null); ScanDone(vm);
        Assert.True(vm.IsCapturePick); Assert.All(vm.CaptureRows, r => Assert.False(r.IsChecked));
        vm.CapturePickWorkspaceCommand.Execute(Find(vm, "A"));
        Assert.True(vm.IsCaptureSide);
        Assert.Equal("הוסף הכל ←", vm.CaptureAddLabel);
        vm.CaptureAddCommand.Execute(null);
        Assert.Equal(3, vm.StagedRows.Count); Assert.Equal(0, Saved(repo, "A")); Assert.True(vm.CaptureDirty);
        vm.CaptureSaveCommand.Execute(null);
        Assert.Equal(3, Saved(repo, "A")); Assert.Empty(vm.StagedRows);
        Assert.Equal(3, vm.CaptureRows.Count); Assert.True(vm.IsCaptureSide); Assert.Equal(3, vm.CaptureWorkspaceItems.Count);
        Assert.False(vm.CaptureDirty);
    }

    [Fact] public void Add_button_becomes_add_selected_and_adds_only_the_ticked_rows()
    {
        var (vm, _, repo) = Make(v => Ws(v, "A")); using var _ = repo;
        vm.CaptureExistingCommand.Execute(null); ScanDone(vm); vm.CapturePickWorkspaceCommand.Execute(Find(vm, "A"));
        vm.CaptureRows[0].IsChecked = true; vm.CaptureRows[2].IsChecked = true;
        Assert.Equal("הוסף 2 נבחרים ←", vm.CaptureAddLabel);
        vm.CaptureAddCommand.Execute(null);
        Assert.Equal(new[] { "Notepad", "example.com" }, vm.StagedRows.Select(s => s.OriginalName).ToArray());
        vm.CaptureRows[0].IsChecked = false; vm.CaptureRows[2].IsChecked = false;
        Assert.Equal("הוסף הכל ←", vm.CaptureAddLabel);
    }

    [Fact] public void Dragging_a_duplicate_warns_for_that_drag_and_confirm_adds_a_second_instance()
    {
        var (vm, _, repo) = Make(v => { Ws(v, "A"); v.OpenDetailsCommand.Execute(Find(v, "A")); v.NewItemType = ItemType.Folder; v.NewTarget = "D:\\proj"; v.AddItemCommand.Execute(null); v.BackCommand.Execute(null); }); using var _ = repo;
        vm.CaptureExistingCommand.Execute(null); ScanDone(vm); vm.CapturePickWorkspaceCommand.Execute(Find(vm, "A"));
        vm.CaptureDropCommand.Execute(vm.CaptureRows.Single(r => r.Name == "Notepad"));
        Assert.Single(vm.StagedRows); Assert.False(vm.CaptureDupSinglePending);          // new address: no warning
        vm.CaptureDropCommand.Execute(vm.CaptureRows.Single(r => r.Name == "proj"));
        Assert.True(vm.CaptureDupSinglePending); Assert.Single(vm.StagedRows);           // already saved in the workspace: warning, not added yet
        vm.CancelCaptureDupSingleCommand.Execute(null);
        Assert.False(vm.CaptureDupSinglePending); Assert.Single(vm.StagedRows);
        vm.CaptureDropCommand.Execute(vm.CaptureRows.Single(r => r.Name == "proj"));
        vm.ConfirmCaptureDupSingleCommand.Execute(null);
        Assert.Equal(2, vm.StagedRows.Count);
        vm.CaptureDropCommand.Execute(vm.CaptureRows.Single(r => r.Name == "Notepad"));  // already staged counts as a duplicate too
        Assert.True(vm.CaptureDupSinglePending);
    }

    [Fact] public void Adding_several_shows_one_grouped_duplicate_dialog_and_adds_only_the_ticked_duplicates()
    {
        var (vm, _, repo) = Make(v => { Ws(v, "A"); v.OpenDetailsCommand.Execute(Find(v, "A"));
            v.NewItemType = ItemType.Folder; v.NewTarget = "D:\\proj"; v.AddItemCommand.Execute(null);
            v.NewItemType = ItemType.Link; v.NewTarget = "https://example.com/"; v.AddItemCommand.Execute(null); v.BackCommand.Execute(null); }); using var _ = repo;
        vm.CaptureExistingCommand.Execute(null); ScanDone(vm); vm.CapturePickWorkspaceCommand.Execute(Find(vm, "A"));
        vm.CaptureAddCommand.Execute(null);
        Assert.Single(vm.StagedRows); Assert.Equal("Notepad", vm.StagedRows[0].OriginalName);      // the non-duplicate is staged at once
        Assert.True(vm.CaptureDupGroupPending); Assert.Equal(2, vm.CaptureDupChoices.Count);          // ONE dialog listing both duplicates
        Assert.All(vm.CaptureDupChoices, c => Assert.False(c.IsChecked));
        vm.CaptureDupChoices.Single(c => c.Row.Name == "proj").IsChecked = true;
        vm.ConfirmCaptureDupGroupCommand.Execute(null);
        Assert.False(vm.CaptureDupGroupPending);
        Assert.Equal(new[] { "Notepad", "proj" }, vm.StagedRows.Select(s => s.OriginalName).ToArray());
    }

    [Fact] public void Back_keeps_the_snapshot_and_lets_you_add_to_another_workspace_after_the_unsaved_dialog()
    {
        var (vm, cap, repo) = Make(v => { Ws(v, "A"); Ws(v, "B"); }); using var _ = repo;
        vm.CaptureExistingCommand.Execute(null); ScanDone(vm); vm.CapturePickWorkspaceCommand.Execute(Find(vm, "A"));
        vm.CaptureRows[0].IsChecked = true; vm.CaptureAddCommand.Execute(null);
        vm.CaptureBackCommand.Execute(null);
        Assert.True(vm.UnsavedOpen); Assert.True(vm.IsCaptureSide);
        vm.SaveAndExitCommand.Execute(null);                                   // שמור וצא: saves A then returns to the workspace search
        Assert.Equal(1, Saved(repo, "A")); Assert.True(vm.IsCapturePick);
        Assert.Equal(3, vm.CaptureRows.Count); Assert.Equal(1, cap.Scans);     // same snapshot, no rescan
        vm.CapturePickWorkspaceCommand.Execute(Find(vm, "B"));
        vm.CaptureRows[0].IsChecked = true; vm.CaptureAddCommand.Execute(null); vm.CaptureSaveCommand.Execute(null);
        Assert.Equal(1, Saved(repo, "B"));                                      // the same capture fed several workspaces
        var s = repo.Load(); Assert.NotEqual(s.Workspaces[0].Items[0].Id, s.Workspaces[1].Items[0].Id);  // independent instances
    }

    [Fact] public void Back_without_saving_discards_staging_but_keeps_earlier_saves()
    {
        var (vm, _, repo) = Make(v => { Ws(v, "A"); }); using var _ = repo;
        vm.CaptureExistingCommand.Execute(null); ScanDone(vm); vm.CapturePickWorkspaceCommand.Execute(Find(vm, "A"));
        vm.CaptureRows[0].IsChecked = true; vm.CaptureAddCommand.Execute(null); vm.CaptureSaveCommand.Execute(null);
        vm.CaptureRows[0].IsChecked = false; vm.CaptureRows[1].IsChecked = true; vm.CaptureAddCommand.Execute(null);
        vm.CaptureBackCommand.Execute(null); vm.ExitWithoutSavingCommand.Execute(null);
        Assert.True(vm.IsCapturePick); Assert.Equal(1, Saved(repo, "A")); Assert.Empty(vm.StagedRows);
    }

    [Fact] public void X_resets_the_snapshot_asks_when_unsaved_and_the_next_capture_scans_again()
    {
        var (vm, cap, repo) = Make(v => Ws(v, "A")); using var _ = repo;
        vm.CaptureExistingCommand.Execute(null); ScanDone(vm); vm.CapturePickWorkspaceCommand.Execute(Find(vm, "A"));
        vm.CaptureAddCommand.Execute(null);
        vm.CaptureCloseCommand.Execute(null);
        Assert.True(vm.UnsavedOpen); Assert.True(vm.CaptureOpen);
        vm.ExitWithoutSavingCommand.Execute(null);
        Assert.False(vm.CaptureOpen); Assert.Empty(vm.CaptureRows); Assert.Equal(0, Saved(repo, "A"));
        cap.Items = new() { new(ItemType.Program, "Calc", "C:\\Windows\\calc.exe") };
        vm.CaptureExistingCommand.Execute(null); ScanDone(vm);
        Assert.Equal(2, cap.Scans); Assert.Equal("Calc", vm.CaptureRows.Single().Name);
    }

    [Fact] public void Close_with_nothing_unsaved_closes_without_a_dialog()
    {
        var (vm, _, repo) = Make(v => Ws(v, "A")); using var _ = repo;
        vm.CaptureExistingCommand.Execute(null); ScanDone(vm); vm.CaptureCloseCommand.Execute(null);
        Assert.False(vm.UnsavedOpen); Assert.False(vm.CaptureOpen);
    }

    [Fact] public void Staged_item_edits_apply_to_the_new_instance_only_and_never_to_the_capture_row()
    {
        var (vm, _, repo) = Make(v => Ws(v, "A")); using var _ = repo;
        vm.CaptureExistingCommand.Execute(null); ScanDone(vm); vm.CapturePickWorkspaceCommand.Execute(Find(vm, "A"));
        vm.CaptureRows[1].IsChecked = true; vm.CaptureAddCommand.Execute(null);
        var st = vm.StagedRows.Single(); st.Name = "my project"; st.Description = "main folder";
        Assert.Equal("proj", vm.CaptureRows[1].Name);
        vm.CaptureSaveCommand.Execute(null);
        var s = repo.Load(); var m = s.Workspaces.Single().Items.Single();
        Assert.Equal("my project", m.Name); Assert.Equal("main folder", m.Description); Assert.Equal("proj", s.Items[m.ItemId].Name);
        vm.CaptureRows[1].IsChecked = true; vm.CaptureAddCommand.Execute(null);   // default details again, not the edited ones
        Assert.True(vm.CaptureDupGroupPending);
    }

    [Fact] public void Invalid_staged_values_are_reported_and_nothing_is_saved()
    {
        var (vm, _, repo) = Make(v => Ws(v, "A")); using var _ = repo;
        vm.CaptureExistingCommand.Execute(null); ScanDone(vm); vm.CapturePickWorkspaceCommand.Execute(Find(vm, "A"));
        vm.CaptureRows[1].IsChecked = true; vm.CaptureAddCommand.Execute(null);
        vm.StagedRows.Single().OpenWith = "notepad";   // not an absolute path
        vm.CaptureSaveCommand.Execute(null);
        Assert.StartsWith("Not saved", vm.Status); Assert.Equal(0, Saved(repo, "A")); Assert.Single(vm.StagedRows);
    }

    [Fact] public void Add_from_open_in_details_goes_straight_to_the_current_workspace_and_Back_leads_to_the_search()
    {
        var (vm, _, repo) = Make(v => { Ws(v, "A"); v.OpenDetailsCommand.Execute(Find(v, "A")); }); using var _ = repo;
        Assert.True(vm.AddFromOpenCommand.CanExecute(null));
        vm.AddFromOpenCommand.Execute(null); ScanDone(vm);
        Assert.True(vm.IsCaptureSide); Assert.Equal("A", vm.CaptureWorkspaceName);
        vm.CaptureBackCommand.Execute(null);
        Assert.True(vm.IsCapturePick); Assert.Single(vm.CaptureWorkspaceResults);
    }

    [Fact] public void Workspace_search_filters_by_name()
    {
        var (vm, _, repo) = Make(v => { Ws(v, "alpha"); Ws(v, "beta"); }); using var _ = repo;
        vm.CaptureExistingCommand.Execute(null); ScanDone(vm);
        Assert.Equal(2, vm.CaptureWorkspaceResults.Count);
        vm.CaptureSearch = "bet"; Assert.Equal("beta", vm.CaptureWorkspaceResults.Single().Name);
    }

    [Fact] public void Capture_entries_are_not_available_while_read_only_or_already_open_and_without_a_detector_it_says_so()
    {
        var repo = new JsonStore(Tmp()); using var _ = repo;
        var vm = new MainViewModel(repo, new NotImplementedLauncher()) { ScanMinVisible = TimeSpan.Zero };
        vm.CaptureNewCommand.Execute(null); ScanDone(vm);
        Assert.True(vm.CaptureEmpty); Assert.Equal("Nothing open was detected", vm.Status); Assert.Single(vm.CaptureNotes);
        Assert.False(vm.CaptureNewCommand.CanExecute(null));
    }

    [Fact] public void On_the_create_screen_the_picker_stages_items_with_the_environments_own_name_and_saves_them_on_create()
    {
        using var repo = new JsonStore(Tmp());
        var (vm, _) = Seeded(repo);
        vm.ShowCreateScreen();
        Assert.True(vm.OpenPickerCommand.CanExecute(null));
        vm.OpenPickerCommand.Execute(null);
        var env = vm.PickerEnvironments.Single(e => e.Name == "src");
        vm.PickEnvironmentCommand.Execute(env);
        var row = vm.PickerSections.SelectMany(s => s.Rows).Single(r => r.Type == ItemType.Link);
        Assert.False(row.Added);
        vm.PickResourceCommand.Execute(row);
        var staged = Assert.Single(vm.CreateItems);
        Assert.Equal("my local name", staged.Name);
        Assert.Empty(vm.Workspaces.Where(w => w.Name == "fresh"));
        Assert.True(vm.PickerOpen);
        Assert.True(vm.PickerSections.SelectMany(s => s.Rows).Single(r => r.Type == ItemType.Link).Added);
        vm.ClosePickerCommand.Execute(null);
        vm.NewName = "fresh"; vm.CreateWorkspaceCommand.Execute(null);
        var ws = Assert.Single(repo.Load().Workspaces, w => w.Name == "fresh");
        var m = Assert.Single(ws.Items);
        Assert.Equal("my local name", m.Name);
    }
}
