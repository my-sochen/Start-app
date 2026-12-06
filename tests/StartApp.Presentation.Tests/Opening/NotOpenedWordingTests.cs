using StartApp.Presentation;
public class NotOpenedWordingTests
{
    [Fact] public void OneItemUsesSingularForm() => Assert.Equal("פריט אחד לא נפתח", MainViewModel.NotOpenedText(1));
    [Theory][InlineData(2)][InlineData(3)][InlineData(11)] public void SeveralItemsUsePluralForm(int n) => Assert.Equal($"{n} לא נפתחו", MainViewModel.NotOpenedText(n));
    [Theory][InlineData(1,"נשלחה בקשת פתיחה לפריט אחד")][InlineData(2,"נשלחה בקשת פתיחה ל-2 פריטים")][InlineData(0,"נשלחה בקשת פתיחה ל-0 פריטים")]
    public void SentCountUsesSingularOnlyForOne(int sent, string expected) => Assert.Equal(expected, MainViewModel.OpenRequestSentText(sent));
    [Theory][InlineData(1,4,"נשלחה בקשת פתיחה לפריט אחד מתוך 4 פריטים")][InlineData(3,4,"נשלחה בקשת פתיחה ל-3 מתוך 4 פריטים")][InlineData(0,1,"נשלחה בקשת פתיחה ל-0 מתוך פריט אחד")][InlineData(1,1,"נשלחה בקשת פתיחה לפריט אחד מתוך פריט אחד")]
    public void SentOfTotalUsesSingularForOneOnEitherSide(int sent, int total, string expected) => Assert.Equal(expected, MainViewModel.OpenRequestSentOfText(sent, total));
}
