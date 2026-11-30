using StartApp.Core;
namespace StartApp.Presentation;

/// <summary>Settings: where popup messages appear (the notification card and the "open the browser?" question).</summary>
public sealed partial class MainViewModel
{
    public string PopupPosition => Array.IndexOf(Catalog.PopupPositions, _current.PopupPosition) >= 0 ? _current.PopupPosition : "BottomRight";
    public int PopupPositionIndex
    {
        get => Array.IndexOf(Catalog.PopupPositions, PopupPosition);
        set
        {
            if (value < 0 || value >= Catalog.PopupPositions.Length || value == PopupPositionIndex || ReadOnly) return;
            try { var saved = _repo.Mutate(c => c.SetPopupPosition(Catalog.PopupPositions[value])); _current.PopupPosition = saved.PopupPosition; }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException or InvalidOperationException or StoreLockedException or StoreCorruptException) { ShowToast("ההגדרה לא נשמרה.", true, e.Message); }
            Raise(nameof(PopupPositionIndex)); Raise(nameof(PopupPosition));
        }
    }
}
