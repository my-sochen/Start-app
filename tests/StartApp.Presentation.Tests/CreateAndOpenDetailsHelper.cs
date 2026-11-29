using StartApp.Presentation;

/// <summary>Since 2026-11-29 creating an environment returns to the main screen. Tests that continue inside the new
/// environment's details open it the way a user does (its card); a refused create leaves the screen as it was.</summary>
public static class CreateAndOpenDetailsHelper
{
    public static void CreateAndOpenDetails(this MainViewModel vm)
    {
        var before = vm.Selected;
        vm.CreateWorkspaceCommand.Execute(null);
        if (!ReferenceEquals(vm.Selected, before) && vm.Selected is not null) vm.OpenDetailsCommand.Execute(vm.Selected);
    }
}
