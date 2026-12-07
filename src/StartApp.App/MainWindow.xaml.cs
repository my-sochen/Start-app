using System.ComponentModel;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using Microsoft.Win32;
using StartApp.Presentation;
namespace StartApp.App;
public partial class MainWindow : Window
{
    public UpdateViewModel Updates { get; }
    private readonly WindowUpdateSession<UpdateAvailableWindow> _updateWindow = new();
    private readonly WindowSessionSubscriptions _sessionSubscriptions;
    private readonly DialogFocusSession<System.Windows.IInputElement> _defaultDialogFocus;
    private readonly DialogFocusSession<System.Windows.IInputElement> _deleteWorkspaceFocus;
    private MainViewModel? _hooked => _sessionSubscriptions.Current;
    public MainWindow() : this(UpdateComposition.Create()) { }
    internal MainWindow(UpdateViewModel updates)
    {
        Updates = updates ?? throw new ArgumentNullException(nameof(updates));
        _sessionSubscriptions = new(OnFocusAddRequested, OnCopyAddressRequested, OnAppCloseApproved, OnPickImageRequested, OnPickCreateImageRequested, OnViewOptionChanged);
        _defaultDialogFocus = new(
            () => System.Windows.Input.Keyboard.FocusedElement,
            () => System.Windows.Input.InputManager.Current.MostRecentInputDevice is System.Windows.Input.KeyboardDevice,
            keyboard => { if (keyboard) DefaultConfirmPrimaryButton.Focus(); else DefaultConfirmOverlay.Focus(); },
            (element, keyboard) =>
            {
                if (element is not UIElement { IsVisible: true, IsEnabled: true } target) return;
                if (!keyboard && target is Control control) control.FocusVisualStyle = null;
                target.Focus();
            });
        // Same keyboard/mouse focus handling as the default-env confirm; a destructive confirm starts on Cancel.
        _deleteWorkspaceFocus = new(
            () => System.Windows.Input.Keyboard.FocusedElement,
            () => System.Windows.Input.InputManager.Current.MostRecentInputDevice is System.Windows.Input.KeyboardDevice,
            keyboard => { if (keyboard) DeleteWorkspaceCancelButton.Focus(); else DeleteWorkspaceOverlay.Focus(); },
            (element, keyboard) =>
            {
                if (element is not UIElement { IsVisible: true, IsEnabled: true } target) return;
                if (!keyboard && target is Control control) control.FocusVisualStyle = null;
                target.Focus();
            });
        InitializeComponent();
        Updates.StartupUpdateAvailable += ShowStartupUpdate;
        Updates.StagedUpdateReady += OnStagedUpdateReady;
        Updates.InstallerUpdateReady += OnInstallerUpdateReady;
        DataContextChanged += (_, _) => Hook();
        Loaded += async (_, _) => { Hook(); InitializeTray(); await Updates.CheckOnStartupOnceAsync(); };
        Closed += (_, _) => { _tray?.Dispose(); _tray = null; Detach(); Updates.StartupUpdateAvailable -= ShowStartupUpdate; Updates.StagedUpdateReady -= OnStagedUpdateReady; Updates.InstallerUpdateReady -= OnInstallerUpdateReady; Updates.Dispose(); };
    }
    // Beta installer-only update: run the verified installer silently (per-user, keeps the user's shortcut and
    // start-up choices), then close; the installer closes any leftover instance and relaunches the app.
    private void OnInstallerUpdateReady(StagedInstaller staged)
    {
        try { InstallerUpdateLauncher.Launch(staged, InstallerUpdateLauncher.CurrentDesktopShortcut(), InstallerUpdateLauncher.CurrentStartup()); _updateWindow.ApproveClose(); Close(); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or InvalidOperationException or System.ComponentModel.Win32Exception)
        { Updates.NotifyApplyFailed(); }
    }
    // Phase 2: the verified package is staged - launch the apply helper and close for the swap.
    private void OnStagedUpdateReady(StagedUpdate staged)
    {
        try { UpdateApplyLauncher.Launch(staged); _updateWindow.ApproveClose(); Close(); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or InvalidOperationException or System.ComponentModel.Win32Exception)
        { Updates.NotifyApplyFailed(); }
    }
    private void ShowStartupUpdate()
    {
        // Non-modal: dismissing or ignoring an optional update never blocks work.
        _updateWindow.ShowStartup(IsLoaded,
            () => new UpdateAvailableWindow(Updates) { Owner = this },
            (window, closed) => window.Closed += (_, _) => closed(),
            window => window.Show());
    }
    // Attach at most once per view model: DataContext assignment and Loaded both reach here, and a
    // re-assigned DataContext must not keep the old view model's subscriptions alive (double subscription
    // made one upload click queue two sequential OpenFileDialogs).
    private void Hook() => _sessionSubscriptions.Replace(DataContext as MainViewModel);
    private void Detach() => _sessionSubscriptions.Dispose();
    private void MinimizeWindow_Click(object sender, RoutedEventArgs e) => SystemCommands.MinimizeWindow(this);
    private void ToggleMaximizeWindow_Click(object sender, RoutedEventArgs e)
    {
        if (WindowState == WindowState.Maximized) SystemCommands.RestoreWindow(this);
        else SystemCommands.MaximizeWindow(this);
    }
    private void CloseWindow_Click(object sender, RoutedEventArgs e) => Close();
    protected override void OnStateChanged(EventArgs e)
    {
        base.OnStateChanged(e);
        if (MaximizeWindowButton is not null)
        {
            MaximizeGlyph.Visibility = WindowState == WindowState.Maximized ? Visibility.Collapsed : Visibility.Visible;
            RestoreGlyph.Visibility = WindowState == WindowState.Maximized ? Visibility.Visible : Visibility.Collapsed;
            System.Windows.Automation.AutomationProperties.SetName(MaximizeWindowButton,
                WindowState == WindowState.Maximized ? "Restore window" : "Maximize window");
        }
    }
    private void OnFocusAddRequested()
    {
        if (DataContext is MainViewModel vm && vm.CardAddSession is { } session)
        {
            try { new CardAddWindow(session) { Owner = this }.ShowDialog(); }
            finally { vm.FinishCardAdd(); }
        }
        else DetailsView.FocusAddForm();
    }
    private void OnCopyAddressRequested(string a) => Clipboard.SetText(a);
    private void OnAppCloseApproved() { _updateWindow.ApproveClose(); Close(); }
    private void OnPickImageRequested()
    {
        var dlg = new OpenFileDialog { Title = "העלה תמונה", Filter = "Images|*.png;*.jpg;*.jpeg;*.bmp;*.gif|All files|*.*" };
        if (dlg.ShowDialog(this) == true && DataContext is MainViewModel vm) vm.DesignImagePath = dlg.FileName;
    }
    private void OnPickCreateImageRequested()
    {
        var dlg = new OpenFileDialog { Title = "העלה תמונה", Filter = "Images|*.png;*.jpg;*.jpeg;*.bmp;*.gif|All files|*.*" };
        if (dlg.ShowDialog(this) == true && DataContext is MainViewModel vm) vm.NewWorkspaceImagePath = dlg.FileName;
    }
    protected override void OnClosing(CancelEventArgs e)
    {
        if (!_updateWindow.CloseApproved && !_trayExitRequested && _tray is { CanHide: true } && DataContext is MainViewModel { KeepRunningInTray: true })
        {
            e.Cancel = true; Hide(); // Preserve all drafts and running work. Explicit tray Exit still uses the normal guard.
        }
        else if (!_updateWindow.CloseApproved && DataContext is MainViewModel vm && !vm.RequestAppClose()) e.Cancel = true;
        base.OnClosing(e);
    }
    // Capture dropdown (לכידה): anchored under its button at the window's left edge, so it opens downward and stays inside the window.
    private void HelpMenu_Click(object sender, RoutedEventArgs e)
        {
            if (sender is Button b && b.ContextMenu is { } m)
            {
                NewAnchoredMenu(b, m).IsOpen = true;
            }
        }

        private void OnlineGuideMenuItem_Click(object sender, RoutedEventArgs e)
        {
            try { System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(StartApp.Presentation.OnlineGuide.Url) { UseShellExecute = true }); }
            catch (Exception ex) when (ex is System.ComponentModel.Win32Exception or InvalidOperationException or PlatformNotSupportedException)
            { System.Windows.MessageBox.Show(this, "לא ניתן לפתוח את המדריך. הכתובת:\n" + StartApp.Presentation.OnlineGuide.Url, "מדריך מקוון", MessageBoxButton.OK, MessageBoxImage.Information); }
        }

        private void NewWorkspaceFocus_Click(object sender, RoutedEventArgs e)
        {
            if (DataContext is not MainViewModel vm) return;
            vm.ShowCreateScreen();
            if (vm.InCreate) Dispatcher.BeginInvoke(new Action(() => CreateView.FocusName()));
        }

        // Right-click, Shift+F10 and the Menu key on a button that owns a menu open it under that button, like a click.
        private void ButtonMenu_Opening(object sender, ContextMenuEventArgs e)
        {
            if (sender is not Button { ContextMenu: { } menu } button) return;
            e.Handled = true;
            NewAnchoredMenu(button, menu, ActionMenu.FromMouse(e)).IsOpen = true;
        }

        private void CaptureMenu_Click(object sender, RoutedEventArgs e)
    {
        if (sender is Button { ContextMenu: { } menu } button)
        {
            NewAnchoredMenu(button, menu).IsOpen = true;
        }
    }
    internal void CaptionTab_MouseDown(object sender, System.Windows.Input.MouseButtonEventArgs e)
    { if (sender is Control tab) tab.FocusVisualStyle = null; }
    internal void CaptionTab_KeyDown(object sender, System.Windows.Input.KeyEventArgs e)
    { if (sender is Control tab) tab.ClearValue(Control.FocusVisualStyleProperty); }
    internal void CaptionTab_LostKeyboardFocus(object sender, System.Windows.Input.KeyboardFocusChangedEventArgs e)
    { if (sender is Control tab) tab.ClearValue(Control.FocusVisualStyleProperty); }
    private void UpdateDeleteWorkspaceFocus() => _deleteWorkspaceFocus.Update(_hooked?.DeleteWorkspaceConfirmOpen == true);
    private void UpdateDefaultDialogFocus() => _defaultDialogFocus.Update(_hooked?.DefaultConfirmOpen == true);
    private void DefaultConfirm_KeyDown(object sender, System.Windows.Input.KeyEventArgs e)
    {
        if (e.Key != System.Windows.Input.Key.Escape || _hooked?.DefaultConfirmOpen != true) return;
        _hooked.CancelDefaultReplaceCommand.Execute(null); e.Handled = true;
    }
    private void DeleteWorkspace_KeyDown(object sender, System.Windows.Input.KeyEventArgs e)
    {
        if (e.Key != System.Windows.Input.Key.Escape || _hooked?.DeleteWorkspaceConfirmOpen != true) return;
        _hooked.CancelDeleteWorkspaceCommand.Execute(null); e.Handled = true;
    }
    /// <summary>Approved 29.11: a click anywhere on a card in cards view opens its details. The buttons inside
    /// the card (שגר, הצגת פרטים, the title) keep their own actions, and a disabled button never opens details.</summary>
    // A disabled button is not hit-testable, so the click would land on the card behind it. Compare the point with every button's bounds.
    private static bool ClickIsOverAnyButton(FrameworkElement card, System.Windows.Input.MouseButtonEventArgs e)
    {
        var stack = new Stack<DependencyObject>();
        stack.Push(card);
        while (stack.Count > 0)
        {
            var node = stack.Pop();
            for (var i = 0; i < System.Windows.Media.VisualTreeHelper.GetChildrenCount(node); i++)
            {
                var child = System.Windows.Media.VisualTreeHelper.GetChild(node, i);
                if (child is System.Windows.Controls.Primitives.ButtonBase { IsVisible: true } button)
                {
                    var pos = e.GetPosition(button);
                    if (pos.X >= 0 && pos.Y >= 0 && pos.X <= button.ActualWidth && pos.Y <= button.ActualHeight) return true;
                }
                stack.Push(child);
            }
        }
        return false;
    }

    private void Card_MouseLeftButtonUp(object sender, System.Windows.Input.MouseButtonEventArgs e)
    {
        if (sender is not FrameworkElement { DataContext: StartApp.Core.Workspace workspace } card || _hooked is not { } vm) return;
        if (ClickIsOverAnyButton(card, e)) return;
        for (var node = e.OriginalSource as DependencyObject; node is not null && !ReferenceEquals(node, card); node = node is System.Windows.Media.Visual ? System.Windows.Media.VisualTreeHelper.GetParent(node) : LogicalTreeHelper.GetParent(node))
            if (node is System.Windows.Controls.Primitives.ButtonBase) return;
        if (!vm.OpenDetailsCommand.CanExecute(workspace)) return;
        vm.OpenDetailsCommand.Execute(workspace);
        e.Handled = true;
    }
    internal void RowContextMenu_Opening(object sender, ContextMenuEventArgs e)
    {
        if (sender is not FrameworkElement { ContextMenu: { } menu } host) return;
        // TextBox keeps WPF's ordinary text-edit context menu, including Apps and Shift+F10.
        // The separately focusable row is the action-menu anchor for staged items.
        for (DependencyObject? source = e.OriginalSource as DependencyObject; source is not null && !ReferenceEquals(source, host);)
        {
            if (source is TextBox) return;
            source = source is System.Windows.Media.Visual or System.Windows.Media.Media3D.Visual3D
                ? System.Windows.Media.VisualTreeHelper.GetParent(source) : LogicalTreeHelper.GetParent(source);
        }
        if (host.DataContext is ItemRow detail && DataContext is MainViewModel viewModel && viewModel.AllItemFromDetail(detail) is { } allRow && FindItemActionButton(host) is { } anchor)
        { e.Handled = true; ShowItemActions(anchor, allRow, detail, ActionMenu.FromMouse(e)); return; }
        if (host.DataContext is StartApp.Core.Workspace ws && DataContext is MainViewModel vm2) FillCategorySubmenu(menu, ws, vm2);
        Menus.AnchorRow(host,menu,ActionMenu.FromMouse(e));

    }

    private static void CloseMenuOf(MenuItem item)
    {
        for (DependencyObject? d = item; d is not null; d = LogicalTreeHelper.GetParent(d) ?? System.Windows.Media.VisualTreeHelper.GetParent(d))
            if (d is ContextMenu cm) { cm.IsOpen = false; return; }
    }

    /// <summary>Card right-click: the categories as a submenu (current one ticked) with "+" last. A choice saves at once.</summary>
    private static void FillCategorySubmenu(ContextMenu menu, StartApp.Core.Workspace ws, MainViewModel vm)
    {
        foreach (var top in menu.Items.OfType<MenuItem>())
        {
            if (top.Tag as string != "workspace-category-submenu") continue;
            top.Items.Clear();
            // One scrolling list with a fixed "+" row under it, so "+" never needs scrolling to.
            var list = new StackPanel { FlowDirection = FlowDirection.RightToLeft };
            foreach (var name in vm.CategoryNamesForMenu)
            {
                var n = name;
                var item = new Button { Content = (n == ws.EffectiveCategory ? "✓  " : "") + n, HorizontalContentAlignment = HorizontalAlignment.Right, Padding = new Thickness(14, 7, 14, 7), MinWidth = 180, Background = System.Windows.Media.Brushes.Transparent, BorderThickness = new Thickness(0), Cursor = System.Windows.Input.Cursors.Hand, FontSize = 14 };
                System.Windows.Automation.AutomationProperties.SetName(item, "Category " + n);
                item.Click += (_, _) => { CloseMenuOf(top); vm.AssignCategoryToWorkspace(ws, n); };
                list.Children.Add(item);
            }
            var scroll = new ScrollViewer { Content = list, MaxHeight = 170, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
            System.Windows.Automation.AutomationProperties.SetName(scroll, "Category choices");
            var plus = new Button { Content = "+  קטגוריה חדשה", HorizontalContentAlignment = HorizontalAlignment.Right, Padding = new Thickness(14, 8, 14, 8), Foreground = new System.Windows.Media.SolidColorBrush(System.Windows.Media.Color.FromRgb(0x31, 0x5C, 0xC5)), Background = new System.Windows.Media.SolidColorBrush(System.Windows.Media.Color.FromRgb(0xF4, 0xF6, 0xFB)), BorderBrush = new System.Windows.Media.SolidColorBrush(System.Windows.Media.Color.FromRgb(0xE2, 0xE7, 0xF0)), BorderThickness = new Thickness(0, 1, 0, 0), FlowDirection = FlowDirection.RightToLeft, FontSize = 14, Cursor = System.Windows.Input.Cursors.Hand };
            System.Windows.Automation.AutomationProperties.SetName(plus, "Add category");
            plus.Click += (_, _) => { CloseMenuOf(top); if (vm.NewCategoryCommand.CanExecute(ws)) vm.NewCategoryCommand.Execute(ws); };
            var dock = new DockPanel { LastChildFill = true };
            DockPanel.SetDock(plus, Dock.Bottom); dock.Children.Add(plus); dock.Children.Add(scroll);
            top.Items.Add(new ContentControl { Content = dock, Focusable = false, IsTabStop = false });
        }
    }
}
