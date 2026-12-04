using System.Windows;
using System.Windows.Controls;
using System.Windows.Data;
using System.Windows.Input;

namespace StartApp.App;

/// <summary>Shared category selection plus the existing manager, used by workspace drafts and capture.</summary>
public sealed class CategoryPicker : StackPanel
{
    public static readonly DependencyProperty SelectedCategoryProperty = DependencyProperty.Register(
        nameof(SelectedCategory), typeof(string), typeof(CategoryPicker), new FrameworkPropertyMetadata("", FrameworkPropertyMetadataOptions.BindsTwoWayByDefault));
    public string SelectedCategory { get => (string)GetValue(SelectedCategoryProperty); set => SetValue(SelectedCategoryProperty, value); }
    public static readonly DependencyProperty TargetProperty = DependencyProperty.Register(nameof(Target), typeof(string), typeof(CategoryPicker), new PropertyMetadata("create"));
    public string Target { get => (string)GetValue(TargetProperty); set => SetValue(TargetProperty, value); }

    public CategoryPicker()
    {
        var select = new ComboBox { HorizontalAlignment = HorizontalAlignment.Stretch };
        select.SetResourceReference(StyleProperty, "DetailsCombo");
        select.SetBinding(System.Windows.Controls.Primitives.Selector.SelectedItemProperty, new Binding(nameof(SelectedCategory)) { Source = this, Mode = BindingMode.TwoWay });
        System.Windows.Automation.AutomationProperties.SetName(select, "Workspace category");
        Children.Add(select);
        // The last row is "+": it opens the add-category popup and the new category is selected on save.
        var plus = new ComboBoxItem { Content = "+  קטגוריה חדשה", Tag = "new-category" };
        System.Windows.Automation.AutomationProperties.SetName(plus, "Add category");
        void Bind()
        {
            if (DataContext is not StartApp.Presentation.MainViewModel vm0 || select.ItemsSource is not null) return;
            var all = new CompositeCollection { new CollectionContainer { Collection = vm0.CategoryChoices }, plus };
            select.ItemsSource = all;
        }
        DataContextChanged += (_, _) => Bind();
        Loaded += (_, _) => Bind();
        var restoring = false;
        select.SelectionChanged += (_, e) =>
        {
            if (restoring || e.AddedItems.Count != 1 || e.AddedItems[0] is not ComboBoxItem) return;
            restoring = true;
            try { select.SelectedItem = e.RemovedItems.Count == 1 ? e.RemovedItems[0] : null; }
            finally { restoring = false; }
            if (DataContext is StartApp.Presentation.MainViewModel vm && vm.NewCategoryCommand.CanExecute(Target)) vm.NewCategoryCommand.Execute(Target);
        };
    }
}
