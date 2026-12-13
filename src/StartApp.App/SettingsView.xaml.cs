using System.ComponentModel;
using System.Windows;
using System.Windows.Controls;
using StartApp.Presentation;
namespace StartApp.App;
public partial class SettingsView : UserControl
{
    private void ChooseStartupWorkspace_Click(object sender, RoutedEventArgs e)
    {
        if (Window.GetWindow(this) is MainWindow window && window.DataContext is MainViewModel vm) window.ChooseStartupWorkspace(vm);
    }
    private void InstallExtension_Click(object sender, RoutedEventArgs e)
    {
        var url = MainViewModel.ExtensionStoreUrl; if (url.Length == 0) return;
        try { System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(url) { UseShellExecute = true }); }
        catch (Exception ex) when (ex is System.ComponentModel.Win32Exception or InvalidOperationException or PlatformNotSupportedException)
        { MessageBox.Show(Window.GetWindow(this), "לא ניתן לפתוח את הדפדפן. הכתובת:\n" + url, "התקנת התוסף", MessageBoxButton.OK, MessageBoxImage.Information); }
    }
    private System.Windows.Threading.DispatcherTimer? _extensionTimer;
    private void RefreshExtensionStatus()
    {
        if (Window.GetWindow(this)?.DataContext is MainViewModel vm && !vm.SiteSyncRunning) _ = vm.RefreshExtensionStatus();
    }
    // The browser can start or the extension can wake up while Settings is open, so the line re-checks every few seconds
    // (only while Settings is shown, and never during a sync).
    private void StartExtensionTimer()
    {
        _extensionTimer ??= new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromSeconds(4) };
        _extensionTimer.Tick -= ExtensionTimerTick; _extensionTimer.Tick += ExtensionTimerTick; _extensionTimer.Start();
    }
    private void ExtensionTimerTick(object? sender, EventArgs e) => RefreshExtensionStatus();
    private UpdateViewModel? _hooked;
    public SettingsView()
    {
        InitializeComponent();
        LayoutUpdated += (_, _) => FitToWorkArea();
        IsVisibleChanged += (_, _) => FitToWorkArea();
        DataContextChanged += (_, _) => { Detach(); Hook(); };
        Unloaded += (_, _) => { Detach(); _extensionTimer?.Stop(); };
        Loaded += (_, _) => { Hook(); RefreshExtensionStatus(); StartExtensionTimer(); };
    }
    private void FitToWorkArea()
    {
        if (!IsVisible || Window.GetWindow(this) is not { WindowState: WindowState.Maximized } window ||
            System.Windows.PresentationSource.FromVisual(this)?.CompositionTarget is not { } target)
        {
            if (SettingsLayout.Margin.Top != 0 || SettingsLayout.Margin.Bottom != 0) SettingsLayout.Margin = new Thickness();
            return;
        }

        // The borderless maximized surface can extend behind the taskbar. Clip the settings layout to
        // the monitor's usable work area, not the full window, so its scroller can display the last row.
        var handle = new System.Windows.Interop.WindowInteropHelper(window).Handle;
        if (handle == IntPtr.Zero || ActualHeight <= 0) return;
        var work = System.Windows.Forms.Screen.FromHandle(handle).WorkingArea;
        var top = PointToScreen(new Point(0, 0)).Y;
        var bottom = PointToScreen(new Point(0, ActualHeight)).Y;
        var fromDevice = target.TransformFromDevice;
        var topInset = Math.Ceiling(Math.Max(0, work.Top - top) * fromDevice.M22);
        var bottomInset = Math.Ceiling(Math.Max(0, bottom - work.Bottom) * fromDevice.M22);
        var inset = new Thickness(0, topInset, 0, bottomInset);
        if (SettingsLayout.Margin != inset) SettingsLayout.Margin = inset;
    }
    private void Hook()
    {
        if (_hooked is not null || DataContext is not UpdateViewModel vm) { Apply(); return; }
        _hooked = vm;
        vm.PropertyChanged += OnUpdatesChanged;
        Apply();
    }
    private void Detach()
    {
        if (_hooked is null) return;
        _hooked.PropertyChanged -= OnUpdatesChanged;
        _hooked = null;
    }
    private void OnUpdatesChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName is nameof(UpdateViewModel.UpdateAvailable) or nameof(UpdateViewModel.IsUpToDate) or nameof(UpdateViewModel.Status)) Apply();
    }
    // Two approved notice/action states: routine (up to date, manual check) and
    // update available (עדכן עכשיו primary + בדוק שוב secondary).
    private void Apply()
    {
        var available = (DataContext as UpdateViewModel)?.UpdateAvailable == true;
        UpToDateNotice.Visibility = (DataContext as UpdateViewModel)?.IsUpToDate == true ? Visibility.Visible : Visibility.Collapsed;
        var vm = DataContext as UpdateViewModel;
        UncheckedNotice.Visibility = !available && vm?.IsUpToDate != true ? Visibility.Visible : Visibility.Collapsed;
        var readyToCheck = vm?.CheckCommand.CanExecute(null) == true && vm.Status == "בדיקת עדכונים זמינה לפי בקשה.";
        var checkUnavailable = vm is not null && !vm.IsBusy && !vm.CheckCommand.CanExecute(null);
        StatusLine.Visibility = UncheckedNotice.Visibility == Visibility.Visible && !checkUnavailable ? Visibility.Collapsed : Visibility.Visible;
        UncheckedText.Text = readyToCheck
            ? "עדיין לא נבדקו עדכונים בהפעלה זו. לחיצה על \"בדוק עדכונים\" תבדוק עכשיו."
            : checkUnavailable ? "עדיין לא נבדקו עדכונים בהפעלה זו." : vm?.Status ?? "טרם נבדק";
        UpdateNotice.Visibility = available ? Visibility.Visible : Visibility.Collapsed;
        CheckButton.Visibility = available ? Visibility.Collapsed : Visibility.Visible;
        UpdateNowButton.Visibility = available ? Visibility.Visible : Visibility.Collapsed;
        RecheckButton.Visibility = available ? Visibility.Visible : Visibility.Collapsed;
    }
}
