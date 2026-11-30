// CTW Launcher browser bridge host (POC). Started by the browser when the extension connects (native messaging, stdio).
// Relays length-prefixed JSON frames between the browser (stdin/stdout) and the CTW Launcher app (named pipe, current user only).
// The pipe exists only while the extension is connected, so "pipe present" means "extension available".
// Kept to C# 5 so it compiles with the csc.exe that ships with Windows.
using System;
using System.IO;
using System.IO.Pipes;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Threading;

static class BridgeHost
{
    const string PipeName = "startapp-sitebridge";
    const int MaxFrame = 4 * 1024 * 1024;
    static readonly object Gate = new object();
    static NamedPipeServerStream Client;
    static void Log(string m) { try { var f = Environment.GetEnvironmentVariable("STARTAPP_HOST_LOG"); if (!string.IsNullOrEmpty(f)) lock (Gate) { File.AppendAllText(f, DateTime.Now.ToString("HH:mm:ss.fff") + " " + m + "\r\n"); } } catch { } }

    static void Main()
    {
        Log("host start");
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
                if (c != null) { Log("host->pipe write start"); try { WriteFramePipe(c, frame); Log("host->pipe write done"); } catch (Exception e) { Log("host->pipe write error " + e.Message); } } else Log("no pipe client for reply");
            }
        }
        catch (IOException) { }
    }

    static void ServePipe(Stream browserOut)
    {
        var security = new PipeSecurity();
        security.AddAccessRule(new PipeAccessRule(WindowsIdentity.GetCurrent().User, PipeAccessRights.ReadWrite, AccessControlType.Allow));
        while (true)
        {
            using (var server = new NamedPipeServerStream(PipeName, PipeDirection.InOut, 1, PipeTransmissionMode.Byte, PipeOptions.Asynchronous, 65536, 65536, security))
            {
                Log("pipe waiting"); server.WaitForConnection(); Log("pipe client connected");
                lock (Gate) { Client = server; }
                try
                {
                    while (true)
                    {
                        var frame = ReadFrame(server); Log("pipe->host " + (frame == null ? "null" : frame.Length + " bytes"));
                        if (frame == null) break;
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
