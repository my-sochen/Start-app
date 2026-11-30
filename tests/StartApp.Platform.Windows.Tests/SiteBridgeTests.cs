using StartApp.Core;
using System.IO.Pipes;
using System.Text;
using System.Text.Json;
using StartApp.Platform.Windows;
using Xunit;
public class SiteBridgeTests
{
    private static async Task Serve(string name, Func<JsonElement, object> reply, CancellationToken ct)
    {
        await using var server = new NamedPipeServerStream(name, PipeDirection.InOut, 1, PipeTransmissionMode.Byte, PipeOptions.Asynchronous);
        await server.WaitForConnectionAsync(ct);
        var head = new byte[4];
        while (!ct.IsCancellationRequested)
        {
            if (await server.ReadAsync(head, ct) < 4) break;
            var body = new byte[BitConverter.ToInt32(head, 0)]; var o = 0;
            while (o < body.Length) o += await server.ReadAsync(body.AsMemory(o), ct);
            using var doc = JsonDocument.Parse(body);
            var resp = JsonSerializer.SerializeToUtf8Bytes(reply(doc.RootElement.Clone()));
            await server.WriteAsync(BitConverter.GetBytes(resp.Length), ct); await server.WriteAsync(resp, ct); await server.FlushAsync(ct);
        }
    }

    [Fact]
    public async Task NoBrowserMeansNoConnection() => Assert.Null(await SiteBridgeSession.TryConnect(200, "startapp-sitebridge-test-none-" + Guid.NewGuid().ToString("N")));

    [Fact]
    public async Task PingAndLookupAnswerEvenWhenRepliesInterleave()
    {
        var name = "startapp-sitebridge-test-" + Guid.NewGuid().ToString("N");
        using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(20));
        var server = Serve(name, req =>
        {
            var id = req.GetProperty("id").GetInt32();
            return req.GetProperty("cmd").GetString() == "ping"
                ? new { id, ok = true }
                : (object)new { id, ok = true, result = new { reachable = true, status = 200, title = "Example | Shop", siteName = (string?)null, iconBase64 = Convert.ToBase64String(new byte[] { 1, 2, 3 }), iconMime = "image/png", finalUrl = "https://example.com/" } };
        }, cts.Token);
        await using var s = await SiteBridgeSession.TryConnect(2000, name);
        Assert.NotNull(s);
        Assert.True(await s!.Ping());
        var l = await s.Lookup("https://example.com/");
        Assert.NotNull(l);
        Assert.True(l!.IsGoodPage);
        Assert.Equal("Example", l.Name);
        Assert.Equal(new byte[] { 1, 2, 3 }, l.Icon);
        cts.Cancel();
        try { await server; } catch (OperationCanceledException) { }
    }

    [Fact]
    public void ErrorAndBotCheckPagesDoNotGiveANameOrTrustTheTitle()
    {
        var bot = new SiteLookup("https://www.gov.il/", true, 403, "Just a moment...", null, new byte[] { 1 }, "image/png", null);
        Assert.False(bot.IsGoodPage); Assert.Equal("gov.il", bot.Name);
        var missing = new SiteLookup("https://example.com/x", true, 404, "Example Domain", null, null, null, null);
        Assert.Equal("example.com", missing.Name);
        var down = new SiteLookup("https://nope.invalid/", false, null, null, null, null, null, null);
        Assert.False(down.IsGoodPage);
    }
}
