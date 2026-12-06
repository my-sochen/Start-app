using StartApp.Presentation;
public class NotOpenedWordingTests
{
    [Fact] public void OneItemUsesSingularForm() => Assert.Equal("פריט אחד לא נפתח", MainViewModel.NotOpenedText(1));
    [Theory][InlineData(2)][InlineData(3)][InlineData(11)] public void SeveralItemsUsePluralForm(int n) => Assert.Equal($"{n} לא נפתחו", MainViewModel.NotOpenedText(n));
}
