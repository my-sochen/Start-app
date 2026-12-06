using System.IO;
using System.Windows;
using System.Windows.Controls;
using Microsoft.Win32;
using StartApp.Presentation;
namespace StartApp.App;
public partial class ManualAddForm : StackPanel
{
    public ManualAddForm() => InitializeComponent();

    /// <summary>When true, the name field and the open-with field share one row, like the item edit window. Default keeps the stacked layout.</summary>
    public static readonly DependencyProperty CompactNameRowProperty = DependencyProperty.Register(
        nameof(CompactNameRow), typeof(bool), typeof(ManualAddForm), new PropertyMetadata(false));
    public bool CompactNameRow { get => (bool)GetValue(CompactNameRowProperty); set => SetValue(CompactNameRowProperty, value); }

    public void FocusTarget() => TargetBox.Focus();

    /// <summary>עיון: the standard Windows file or folder dialog. The picked path goes into the target field.</summary>
    private void OnBrowse(object sender, RoutedEventArgs e)
    {
        if (DataContext is not MainViewModel vm) return;
        var req = vm.CreateBrowseRequest();
        var owner = Window.GetWindow(this);
        var dir = InitialDirectory(req.InitialPath);
        if (req.Type == StartApp.Core.ItemType.Folder)
        {
            var dlg = new OpenFolderDialog { Title = req.Title };
            if (dir != null) dlg.InitialDirectory = dir;
            if (dlg.ShowDialog(owner) == true) vm.ApplyBrowsedPath(dlg.FolderName);
        }
        else
        {
            var dlg = new OpenFileDialog { Title = req.Title, Filter = req.Filter, CheckFileExists = true };
            if (dir != null) dlg.InitialDirectory = dir;
            if (dlg.ShowDialog(owner) == true) vm.ApplyBrowsedPath(dlg.FileName);
        }
    }

    private static string? InitialDirectory(string typed)
    {
        try
        {
            if (string.IsNullOrWhiteSpace(typed) || !Path.IsPathRooted(typed)) return null;
            if (Directory.Exists(typed)) return typed;
            var parent = Path.GetDirectoryName(typed);
            return parent != null && Directory.Exists(parent) ? parent : null;
        }
        catch { return null; }
    }
}
