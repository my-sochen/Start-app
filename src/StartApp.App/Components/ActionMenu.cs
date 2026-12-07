using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;

namespace StartApp.App;

/// <summary>One owner-bound action-menu component for caption dropdowns and contextual rows.
/// Existing WPF styles own arrows/checkmarks; callers supply entries and actions.
/// Row and button anchoring remain distinct policies to preserve existing behavior.</summary>
internal sealed class ActionMenu
{
    private readonly Window _owner;
    internal ActionMenu(Window owner) => _owner=owner;
    /// <summary>Dropdown anchored at the button it came from (approved 22.11): top-left under the button's
    /// bottom-left like the approved menu mocks, flipping above the button or clamping inside the window when
    /// it would otherwise overflow. Programmatic IsOpen opens used the MousePoint default before, so a
    /// keyboard/UIA open detached the menu to the cursor instead of the button.</summary>
    /// <summary>True when the context menu was asked for by a mouse right-click (keyboard opens report -1).</summary>
    internal static bool FromMouse(ContextMenuEventArgs e) => e.CursorLeft >= 0 && e.CursorTop >= 0;

    internal ContextMenu Anchor(FrameworkElement target, ContextMenu? existing = null, bool atMouse = false)
    {
        var menu = existing ?? new ContextMenu();
        menu.PlacementTarget = target;
        // Native placement is flow-direction aware (the custom callback mirrored x inside RTL menus and sent the
        // capture menu 550 px from its button): directly under the control, flipping above it when there is no room.
        menu.CustomPopupPlacementCallback = null;
        menu.Placement = atMouse ? System.Windows.Controls.Primitives.PlacementMode.MousePoint : System.Windows.Controls.Primitives.PlacementMode.Bottom;
        menu.HorizontalOffset = 0; menu.VerticalOffset = atMouse ? 0 : 2;
        if (atMouse) menu.Resources["atMouse"] = true; else menu.Resources.Remove("atMouse");
        menu.RemoveHandler(MenuItem.SubmenuOpenedEvent, new RoutedEventHandler(OnAnchoredSubmenuOpened));
        menu.AddHandler(MenuItem.SubmenuOpenedEvent, new RoutedEventHandler(OnAnchoredSubmenuOpened));
        menu.MaxHeight = Math.Max(120, _owner.ActualHeight - 16);
        menu.MaxWidth = Math.Max(120, _owner.ActualWidth - 16);
        menu.Opened -= OnAnchoredMenuOpened; menu.Opened += OnAnchoredMenuOpened;
        return menu;
    }

    /// <summary>Every submenu opens flush against its own row, on the side its arrow points to (left in the RTL menus),
    /// top-aligned with the row (the popup's 4+1 px frame is offset away). WPF flips it to the other side only when the
    /// screen has no room.</summary>
    private static void ResetSubmenuOffsets(object? sender, EventArgs e) { if (sender is System.Windows.Controls.Primitives.Popup p) { p.VerticalOffset = -5; } }

    private static void OnAnchoredMenuOpened(object? sender, RoutedEventArgs e)
    {
        if (sender is not ContextMenu { PlacementTarget: FrameworkElement target } menu || Window.GetWindow(target) is not { } owner) return;
        var atMouse = menu.Resources.Contains("atMouse");
        menu.VerticalOffset = atMouse ? 0 : 2; menu.HorizontalOffset = 0;
        Fit(owner, menu, atMouse ? null : target, v => menu.VerticalOffset += v, h => menu.HorizontalOffset += h, atMouse);
    }

    /// <summary>The popup is its own screen window, so WPF only keeps it on the screen. Keep it inside the app window too:
    /// a dropdown that would run past the bottom flips above its control, anything else is nudged back inside.</summary>
    private static void Fit(Window owner, FrameworkElement content, FrameworkElement? flipAround, Action<double> addV, Action<double> addH, bool atMouse = false)
    {
        content.Dispatcher.BeginInvoke(new Action(() =>
        {
            if (!content.IsVisible || content.ActualHeight <= 0) return;
            Rect Box()
            {
                var a = owner.PointFromScreen(content.PointToScreen(new Point(0, 0)));
                var b = owner.PointFromScreen(content.PointToScreen(new Point(content.ActualWidth, content.ActualHeight)));
                return new Rect(new Point(Math.Min(a.X, b.X), Math.Min(a.Y, b.Y)), new Point(Math.Max(a.X, b.X), Math.Max(a.Y, b.Y)));
            }
            var r = Box(); double H = owner.ActualHeight, W = owner.ActualWidth, dy = 0, dx = 0;
            if (r.Bottom > H - 8)
            {
                if (flipAround is not null)
                {
                    var t = owner.PointFromScreen(flipAround.PointToScreen(new Point(0, 0)));
                    var flipped = t.Y - 2 - r.Height;
                    dy = flipped >= 8 ? flipped - r.Top : (H - 8 - r.Bottom);
                }
                else if (atMouse && r.Top - r.Height >= 8) dy = -r.Height;   // like a native menu: opens upward from the click
                else dy = H - 8 - r.Bottom;
            }
            if (r.Top + dy < 8) dy = 8 - r.Top;
            if (r.Left < 8) dx = 8 - r.Left; else if (r.Right > W - 8) dx = W - 8 - r.Right;
            if (dy != 0) addV(dy);
            if (dx != 0)
            {
                addH(dx);   // WPF mirrors horizontal offsets inside RTL popups: undo and apply the other way when it got worse
                content.Dispatcher.BeginInvoke(new Action(() =>
                {
                    var n = Box();
                    if (Math.Abs(Math.Min(n.Left - 8, 0)) + Math.Abs(Math.Min(W - 8 - n.Right, 0)) > 0) addH(-2 * dx);
                }), System.Windows.Threading.DispatcherPriority.Background);
            }
        }), System.Windows.Threading.DispatcherPriority.Background);
    }

    internal static void OnAnchoredSubmenuOpened(object sender, RoutedEventArgs e)
    {
        if (e.OriginalSource is not MenuItem item || item.Template.FindName("PART_Popup", item) is not System.Windows.Controls.Primitives.Popup popup) return;
        popup.CustomPopupPlacementCallback = null;
        popup.PlacementTarget = item;
        // WPF mirrors Left/Right inside RTL elements, so Right on an RTL row lands on the physical left, where its arrow points.
        var rtl = item.FlowDirection == FlowDirection.RightToLeft;
        popup.Placement = rtl ? System.Windows.Controls.Primitives.PlacementMode.Right : System.Windows.Controls.Primitives.PlacementMode.Left;
        popup.HorizontalOffset = rtl ? -2 : 2; popup.VerticalOffset = -5;
        if (popup.Child is FrameworkElement child && Window.GetWindow(item) is { } owner)
        {
            popup.Closed -= ResetSubmenuOffsets; popup.Closed += ResetSubmenuOffsets;
            Fit(owner, child, null, v => popup.VerticalOffset += v, h => popup.HorizontalOffset += h);
        }
    }

    internal void AnchorRow(FrameworkElement host,ContextMenu menu,bool atMouse = false)
    {
        if (atMouse)
        {
            // Right-click: the menu opens at the click, inside the app window (same as a native menu).
            menu.PlacementTarget = host;
            menu.DataContext = host.DataContext;
            menu.RemoveHandler(MenuItem.SubmenuOpenedEvent, new RoutedEventHandler(OnAnchoredSubmenuOpened));
            menu.AddHandler(MenuItem.SubmenuOpenedEvent, new RoutedEventHandler(OnAnchoredSubmenuOpened));
            menu.CustomPopupPlacementCallback = null;
            menu.Placement = System.Windows.Controls.Primitives.PlacementMode.MousePoint;
            menu.HorizontalOffset = 0; menu.VerticalOffset = 0;
            menu.Resources["atMouse"] = true;
            menu.MaxHeight = Math.Max(0, _owner.ActualHeight - 16);
            menu.MaxWidth = Math.Max(0, _owner.ActualWidth - 16);
            menu.Opened -= OnAnchoredMenuOpened; menu.Opened += OnAnchoredMenuOpened;
            return;
        }
        menu.Resources.Remove("atMouse");
        // Keep row identity separate from window commands across the popup boundary.
        menu.PlacementTarget = host;
        menu.DataContext = host.DataContext;
        menu.RemoveHandler(MenuItem.SubmenuOpenedEvent, new RoutedEventHandler(OnAnchoredSubmenuOpened));
        menu.AddHandler(MenuItem.SubmenuOpenedEvent, new RoutedEventHandler(OnAnchoredSubmenuOpened));
        // Do not anchor below the whole expanded editor or a partly scrolled-out row.
        // Compute the final popup origin inside the owner, then express it relative to the host.
        var origin = host.TransformToAncestor(_owner).Transform(new Point(0, 0));
        // A just-materialized (virtualized) row can report ActualHeight 0 here; fall back to the 32 dip offset.
        var anchorY = WindowPopupPlacement.AnchorY(origin.Y, host.ActualHeight, _owner.ActualHeight);
        menu.MaxHeight = Math.Max(0, _owner.ActualHeight - 16);
        menu.MaxWidth = Math.Max(0, _owner.ActualWidth - 16);
        // ContextMenuService overrides PlacementTarget/Placement for keyboard and mouse opens, and for the
        // keyboard route e.Handled here does not cancel its open (measured 22.11: identical placement with
        // and without handling). So let whoever opened it finish, then re-place on the next dispatcher tick:
        // reopening with our anchored clamped Custom placement wins regardless of the open path (approved
        // 22.11: anchored at the source, never overflowing the window).
        var capturedMenu = menu;
        var capturedCallback = (System.Windows.Controls.Primitives.CustomPopupPlacementCallback)((popupSize, targetSize, _) =>
        {
            // popupSize at callback time can under-measure the final rendered height (measured 22.11: 173 vs
            // a final 187 UIA rect), so flip/clamp against an 18px-padded height - under-flipping overflows.
            var offset = WindowPopupPlacement.Offset(origin.X, origin.Y, targetSize.Width,
                popupSize.Width, popupSize.Height, anchorY, _owner.ActualWidth, _owner.ActualHeight);
            return new[] { new System.Windows.Controls.Primitives.CustomPopupPlacement(new Point(offset.X, offset.Y),
                System.Windows.Controls.Primitives.PopupPrimaryAxis.None) };
        });
        capturedMenu.Dispatcher.BeginInvoke(new System.Action(() =>
        {
            if (!capturedMenu.IsOpen) return;
            capturedMenu.PlacementTarget = host;
            capturedMenu.CustomPopupPlacementCallback = capturedCallback;
            capturedMenu.Placement = System.Windows.Controls.Primitives.PlacementMode.Custom;
            capturedMenu.IsOpen = false;
            capturedMenu.IsOpen = true;
        }), System.Windows.Threading.DispatcherPriority.Background);   // Input runs BEFORE the service's own posted open; Background runs after it
    }
    internal static MenuItem Command(string header,ICommand command)=>new(){Header=header,Command=command};
    internal static MenuItem Action(string header,Action action)
    {
        var item=new MenuItem{Header=header};item.Click+=(_,_)=>action();return item;
    }
    internal static MenuItem Choice(string header,bool selected,Action action,bool staysOpen=false)
    {
        var item=new MenuItem{Header=header,IsCheckable=true,IsChecked=selected,StaysOpenOnClick=staysOpen};
        item.Click+=(_,_)=>action();return item;
    }
}
