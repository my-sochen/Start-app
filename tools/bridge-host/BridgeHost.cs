// Start-app browser bridge host. Started by the browser when the extension connects (native messaging, stdio).
// Relays length-prefixed JSON frames between the browser (stdin/stdout) and the Start-app app (named pipe, current user only).
// The pipe exists only while the extension is connected, so "pipe present" means "extension available".
// Kept to C# 5 so it compiles with the csc.exe that ships with Windows.
//
// Trust boundary: the pipe ACL allows only the current Windows user, so every process of the same user can
// connect and speak on it. The app and this host both trust whatever a same-user process sends; the host
// adds no authentication on top. The browser side is different: only the one extension origin named in the
// registered manifest can start this host, and (when built with an expected origin) this host also checks
// the origin argument Edge passes and exits on a mismatch.
using System;
using System.IO;
using System.IO.Pipes;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Threading;

static class BridgeHost
{
    const string PipeName = "startapp-sitebridge";
    // Browser -> host. Our own conservative cap; the browsers allow far more (64 MiB in Chromium).
    const int MaxFrame = 4 * 1024 * 1024;
    // Host -> browser. Chromium refuses single messages above 1 MB from a native messaging host,
    // so a larger app reply would kill the connection. Dropped instead, so the session survives.
    const int MaxPipeToBrowser = 1024 * 1024;
    static readonly object Gate = new object();
    static NamedPipeServerStream Client;
    static void Log(string m) { try { var f = Environment.GetEnvironmentVariable("STARTAPP_HOST_LOG"); if (!string.IsNullOrEmpty(f)) lock (Gate) { File.AppendAllText(f, DateTime.Now.ToString("HH:mm:ss.fff") + " " + m + "\r\n"); } } catch { } }

    static void Main()
    {
        Log("host start");
        // Edge passes the caller's origin as the first argument. When the build bakes in the one allowed
        // origin (store ID builds), refuse to run for anyone else. Local test builds bake in nothing.
        if (BridgeHostConfig.ExpectedOrigin.Length > 0)
        {
            var allowed = false;
            foreach (var a in Environment.GetCommandLineArgs()) if (a == BridgeHostConfig.ExpectedOrigin) allowed = true;
            if (!allowed) { Log("origin argument missing or not allowed, exiting"); return; }
        }
        var stdin = Console.OpenStandardInput();
        var stdout = Console.OpenStandardOutput();
        var pipeThread = new Thread(() => ServePipe(stdout)) { IsBackground = true };
        pipeThread.Start();
        try
        {
            while (true)
            {
                var frame = ReadFrame(stdin); Log("browser->host " + (frame == null ? "null" : frame.Length + " bytes"));
                if (frame == null) break;                // browser closed or extension reloaded
                NamedPipeServerStream c; lock (Gate) { c = Client; }
                if (c != null)
                {
                    Log("host->pipe write start");
                    try { WriteFramePipe(c, frame); Log("host->pipe write done"); }
                    catch (Exception e) { Log("host->pipe write error " + e.Message); DropClient(c); }
                }
                else Log("no pipe client for reply");
            }
        }
        catch (IOException) { }
    }

    // A timed-out or failed pipe write leaves the client in an unknown position; keeping it would let a
    // later write interleave with the partial frame. Drop it: the app reconnects on its next request.
    static void DropClient(NamedPipeServerStream c)
    {
        lock (Gate) { if (ReferenceEquals(Client, c)) Client = null; }
        try { c.Dispose(); } catch { }
    }

    static void ServePipe(Stream browserOut)
    {
        var security = new PipeSecurity();
        security.AddAccessRule(new PipeAccessRule(WindowsIdentity.GetCurrent().User, PipeAccessRights.ReadWrite, AccessControlType.Allow));
        while (true)
        {
            NamedPipeServerStream server;
            try
            {
                // A second host instance (another browser profile) finds the name taken. Wait for the
                // first to release it instead of crashing, so either profile's browser keeps a working host.
                server = new NamedPipeServerStream(PipeName, PipeDirection.InOut, 1, PipeTransmissionMode.Byte, PipeOptions.Asynchronous, 65536, 65536, security);
            }
            catch (IOException e) { Log("pipe name busy, retrying (" + e.Message + ")"); Thread.Sleep(1000); continue; }
            // Windows reports a busy single-instance pipe name as access denied on the second server.
            catch (UnauthorizedAccessException e) { Log("pipe name busy, retrying (" + e.Message + ")"); Thread.Sleep(1000); continue; }
            using (server)
            {
                Log("pipe waiting"); server.WaitForConnection(); Log("pipe client connected");
                lock (Gate) { Client = server; }
                try
                {
                    while (true)
                    {
                        var frame = ReadFrame(server); Log("pipe->host " + (frame == null ? "null" : frame.Length + " bytes"));
                        if (frame == null) break;
                        if (frame.Length > MaxPipeToBrowser) { Log("pipe->browser frame " + frame.Length + " bytes over the 1 MB browser limit, dropped"); continue; }
                        lock (browserOut) { WriteFrame(browserOut, frame); }
                    }
                }
                catch (Exception e) { Log("pipe loop error " + e.Message); }
                finally { lock (Gate) { Client = null; } }
            }
        }
    }

    static void WriteFramePipe(Stream s, byte[] body)
    {
        var all = new byte[4 + body.Length];
        Array.Copy(BitConverter.GetBytes(body.Length), 0, all, 0, 4);
        Array.Copy(body, 0, all, 4, body.Length);
        var t = s.WriteAsync(all, 0, all.Length);
        if (!t.Wait(5000)) throw new IOException("write timeout");
    }

    static byte[] ReadFrame(Stream s)
    {
        var head = new byte[4];
        if (!ReadFull(s, head, 4)) return null;
        int n = BitConverter.ToInt32(head, 0);
        if (n <= 0 || n > MaxFrame) return null;
        var body = new byte[n];
        return ReadFull(s, body, n) ? body : null;
    }

    static void WriteFrame(Stream s, byte[] body)
    {
        s.Write(BitConverter.GetBytes(body.Length), 0, 4);
        s.Write(body, 0, body.Length);
        s.Flush();
    }

    static bool ReadFull(Stream s, byte[] buf, int n)
    {
        int o = 0;
        while (o < n) { int r = s.Read(buf, o, n - o); if (r <= 0) return false; o += r; }
        return true;
    }
}
