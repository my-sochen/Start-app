using System.Collections.Concurrent;
using System.IO.Pipes;
using System.Text;
using System.Text.Json;
using StartApp.Core;
namespace StartApp.Platform.Windows;

/// <summary>One connection to the CTW Launcher browser extension through its local helper (named pipe, current user only).
/// The pipe exists only while the browser with the extension is running, so Connect failing means "open the browser".</summary>
public sealed class SiteBridgeSession : IAsyncDisposable
{
    public const string PipeName = "startapp-sitebridge";
    private readonly NamedPipeClientStream _pipe;
    private readonly ConcurrentDictionary<int, TaskCompletionSource<JsonElement>> _pending = new();
    private readonly SemaphoreSlim _write = new(1, 1);
    private readonly CancellationTokenSource _stop = new();
    private int _nextId;
    private Task _reader = Task.CompletedTask;

    private SiteBridgeSession(NamedPipeClientStream pipe) { _pipe = pipe; }

    public static async Task<SiteBridgeSession?> TryConnect(int timeoutMs = 500, string pipeName = PipeName)
    {
        var pipe = new NamedPipeClientStream(".", pipeName, PipeDirection.InOut, PipeOptions.Asynchronous);
        try { await pipe.ConnectAsync(timeoutMs); }
        catch (Exception e) when (e is TimeoutException or IOException or UnauthorizedAccessException) { await pipe.DisposeAsync(); return null; }
        var s = new SiteBridgeSession(pipe);
        s._reader = Task.Run(s.ReadLoop);
        return s;
    }

    public async Task<bool> Ping(int timeoutMs = 3000) => (await Ask(new { cmd = "ping" }, timeoutMs)) is { } r && r.TryGetProperty("ok", out var ok) && ok.GetBoolean();

    /// <summary>All open tabs of the browser with the extension (all windows), or null when the extension did not answer.</summary>
    public async Task<IReadOnlyList<BrowserTabInfo>?> Tabs(int timeoutMs = 8000)
    {
        var r = await Ask(new { cmd = "tabs" }, timeoutMs);
        if (r is not { } resp || !resp.TryGetProperty("ok", out var ok) || ok.ValueKind != JsonValueKind.True || !resp.TryGetProperty("tabs", out var arr) || arr.ValueKind != JsonValueKind.Array) return null;
        var list = new List<BrowserTabInfo>();
        foreach (var t in arr.EnumerateArray())
        {
            var url = Str(t, "url") ?? "";
            var win = t.TryGetProperty("windowId", out var w) && w.ValueKind == JsonValueKind.Number ? w.GetInt32() : 0;
            var inc = t.TryGetProperty("incognito", out var i) && i.ValueKind == JsonValueKind.True;
            list.Add(new BrowserTabInfo(win, url, inc));
        }
        return list;
    }

    public async Task<SiteLookup?> Lookup(string address, int timeoutMs = 20000)
    {
        var r = await Ask(new { cmd = "lookup", url = address }, timeoutMs);
        if (r is not { } resp || !resp.TryGetProperty("result", out var x)) return null;
        byte[]? icon = null;
        if (Str(x, "iconBase64") is { Length: > 0 } b64) { try { icon = Convert.FromBase64String(b64); } catch (FormatException) { } }
        return new SiteLookup(address, x.TryGetProperty("reachable", out var rc) && rc.ValueKind == JsonValueKind.True,
            x.TryGetProperty("status", out var st) && st.ValueKind == JsonValueKind.Number ? st.GetInt32() : null,
            Str(x, "title"), Str(x, "siteName"), icon, Str(x, "iconMime"), Str(x, "finalUrl"));
    }

    private static string? Str(JsonElement e, string name) => e.TryGetProperty(name, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;

    private async Task<JsonElement?> Ask(object request, int timeoutMs)
    {
        var id = Interlocked.Increment(ref _nextId);
        var tcs = new TaskCompletionSource<JsonElement>(TaskCreationOptions.RunContinuationsAsynchronously);
        _pending[id] = tcs;
        try
        {
            var json = JsonSerializer.SerializeToUtf8Bytes(request);
            using var doc = JsonDocument.Parse(json);
            var withId = new Dictionary<string, object?> { ["id"] = id };
            foreach (var p in doc.RootElement.EnumerateObject()) withId[p.Name] = p.Value.Clone();
            var body = JsonSerializer.SerializeToUtf8Bytes(withId);
            await _write.WaitAsync();
            try
            {
                await _pipe.WriteAsync(BitConverter.GetBytes(body.Length));
                await _pipe.WriteAsync(body);
                await _pipe.FlushAsync();
            }
            finally { _write.Release(); }
            return await Task.WhenAny(tcs.Task, Task.Delay(timeoutMs)) == tcs.Task ? await tcs.Task : null;
        }
        catch (Exception e) when (e is IOException or ObjectDisposedException or InvalidOperationException) { return null; }
        finally { _pending.TryRemove(id, out _); }
    }

    private async Task ReadLoop()
    {
        var head = new byte[4];
        try
        {
            while (!_stop.IsCancellationRequested)
            {
                if (!await ReadExact(head, 4)) break;
                var n = BitConverter.ToInt32(head, 0);
                if (n <= 0 || n > 8 * 1024 * 1024) break;
                var body = new byte[n];
                if (!await ReadExact(body, n)) break;
                using var doc = JsonDocument.Parse(body);
                var root = doc.RootElement.Clone();
                if (root.TryGetProperty("id", out var idEl) && idEl.ValueKind == JsonValueKind.Number && _pending.TryGetValue(idEl.GetInt32(), out var tcs)) tcs.TrySetResult(root);
            }
        }
        catch (Exception e) when (e is IOException or ObjectDisposedException or JsonException or OperationCanceledException) { }
        foreach (var t in _pending.Values) t.TrySetCanceled();
    }

    private async Task<bool> ReadExact(byte[] buf, int n)
    {
        var o = 0;
        while (o < n) { var r = await _pipe.ReadAsync(buf.AsMemory(o, n - o), _stop.Token); if (r <= 0) return false; o += r; }
        return true;
    }

    public async ValueTask DisposeAsync() { _stop.Cancel(); await _pipe.DisposeAsync(); try { await _reader; } catch { } }
}
