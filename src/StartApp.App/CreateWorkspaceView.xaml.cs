using System.Windows;
using System.Windows.Controls;

namespace StartApp.App;

public partial class CreateWorkspaceView : UserControl
{
    public CreateWorkspaceView() => InitializeComponent();
    public void FocusName() => NameInput.Focus();
}
