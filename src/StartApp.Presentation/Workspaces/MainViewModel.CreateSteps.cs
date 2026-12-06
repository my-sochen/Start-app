using System.Windows.Input;

namespace StartApp.Presentation;

/// <summary>New environment in three steps (2026-12-06): 1 name, description and "set as default"; 2 card design; 3 adding items.
/// The values stay in the one create draft; only the visible step changes. Editing an existing environment is not part of this.</summary>
public sealed partial class MainViewModel
{
    public ICommand CreateNextStepCommand { get; private set; } = null!;
    public ICommand CreateBackStepCommand { get; private set; } = null!;

    public int CreateStep
    {
        get => _workspaceCreate.Step;
        private set
        {
            if (_workspaceCreate.Step == value) return;
            _workspaceCreate.Step = value;
            Raise(nameof(CreateStep)); Raise(nameof(CreateStep1Visible)); Raise(nameof(CreateStep2Visible)); Raise(nameof(CreateStep3Visible));
            Raise(nameof(CreateStepTitle)); RaiseCommands();
        }
    }
    public bool CreateStep1Visible => CreateStep == 1;
    public bool CreateStep2Visible => CreateStep == 2;
    public bool CreateStep3Visible => CreateStep == 3;
    public string CreateStepTitle => CreateStep switch { 1 => "שלב 1 מתוך 3 · פרטי הסביבה", 2 => "שלב 2 מתוך 3 · עיצוב הכרטיס", _ => "שלב 3 מתוך 3 · הוספת אייטמים" };

    /// <summary>"הגדר כסביבת ברירת מחדל", chosen in step 1 and applied after the environment is created.</summary>
    public bool NewWorkspaceIsDefault
    {
        get => _workspaceCreate.MakeDefault;
        set { if (_workspaceCreate.MakeDefault != value) { _workspaceCreate.MakeDefault = value; Raise(nameof(NewWorkspaceIsDefault)); Raise(nameof(CreateDirty)); } }
    }

    private void InitCreateStepCommands()
    {
        CreateNextStepCommand = Cmd(_ => { if (CreateStep < 3) CreateStep++; }, _ => !ReadOnly && CreateStep < 3 && !string.IsNullOrWhiteSpace(NewName));
        CreateBackStepCommand = Cmd(_ => { if (CreateStep > 1) CreateStep--; }, _ => CreateStep > 1);
    }
}
