using System.Net.Http;
using System.IO;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using StartApp.App;
using StartApp.Presentation;
using StartApp.Storage.Json;

// Separate test executable, NOT compiled into the product or added to the solution.
// Renders the product XAML using WPF, synthetic source and fresh synthetic store.
// No real browser/network call, App.OnStartup or real LOCALAPPDATA is used.
internal static class Program
{
    private sealed class SyntheticSource(Func<CancellationToken, Task<ApprovedUpdate?>> read) : IApprovedUpdateSource
    { public Task<ApprovedUpdate?> ReadAsync(CancellationToken token) => read(token); }
    private static readonly ApprovedUpdate Patch = new("1.0.1", new string('a', 40), new string('b', 64));
    private static readonly List<object> Evidence = new();
    [STAThread]
    private static int Main(string[] args)
    {
        if (!OperatingSystem.IsWindows() || args.Length != 1) return 2;
        var output = Path.GetFullPath(args[0]);
        // Refuse reuse, never delete anything. The caller must choose a NEW folder.
        if (Directory.Exists(output) || File.Exists(output)) return 3;
        Directory.CreateDirectory(output);
        var appAssembly=typeof(MainWindow).Assembly;
        var metadata=appAssembly.GetCustomAttributesData().Where(a=>a.AttributeType.FullName=="System.Reflection.AssemblyMetadataAttribute" && a.ConstructorArguments.Count==2 && a.ConstructorArguments[0].Value as string=="StartAppSourceCommit").ToArray();
        var info=appAssembly.GetCustomAttributesData().Single(a=>a.AttributeType.FullName=="System.Reflection.AssemblyInformationalVersionAttribute").ConstructorArguments[0].Value as string;
        if(metadata.Length!=1 || metadata[0].ConstructorArguments[1].Value is not string loadedSource || InstalledBuildIdentity.Parse(info,loadedSource) is null)throw new Exception("Loaded App assembly identity invalid");
        var loadedPath=appAssembly.Location;
        Evidence.Add(new{state="loaded-App-identity",sourceCommit=loadedSource,informationalVersion=info,appAssemblySha256=Convert.ToHexStringLower(System.Security.Cryptography.SHA256.HashData(File.ReadAllBytes(loadedPath))),assemblyName=appAssembly.GetName().Name,assemblyFile=Path.GetFileName(loadedPath),identitySource="actual loaded App assembly reflection and its on-disk bytes",scope="synthetic controlled native test only; no production activation"});
        // Construct the actual default factory without starting any command/event.
        // Inspect its selected source; no ReadAsync, startup or browser call here.
        using (var defaultUpdates = UpdateComposition.Create())
        {
            var sourceField = typeof(UpdateViewModel).GetField("_source", System.Reflection.BindingFlags.Instance | System.Reflection.BindingFlags.NonPublic)
                ?? throw new Exception("Default composition source field unavailable");
            if (sourceField.GetValue(defaultUpdates) is not MainBetaNoticeSource || defaultUpdates.InstalledVersionDisplay != "גרסה מותקנת: 0.1.0-proto.2")
                throw new Exception("Stamped default Create must select actual-identity MAIN source");
            Evidence.Add(new { state="default-factory-source-selection", factory="UpdateComposition.Create", selectedSource="MainBetaNoticeSource", installedVersion=defaultUpdates.InstalledVersionDisplay, scope="construction and source type only; no commands, startup, HTTP or browser execution" });
        }
        var app = new Application();
        // Harness: bare Application + the shared resource dictionary. Do NOT construct StartApp.App.App: its Startup wiring (OnStartup, real adapters, real store) fires on Run().
        app.Resources.MergedDictionaries.Add(new ResourceDictionary { Source = new System.Uri("pack://application:,,,/StartApp.App;component/SharedResources.xaml") });
        // Explicitly isolated root for fixtures. Production default composition is
        // now live-read capable and must not run against public APIs in this test.
        var window = new MainWindow(new UpdateViewModel(new InactiveUpdateSource(),null,_=>throw new Exception("Unexpected fixture browser"))) { Width = 900, Height = 560 };
        using var store = new JsonStore(Path.Combine(output, "synthetic-store", "store.json"));
        window.DataContext = new MainViewModel(store, new NotImplementedLauncher());
        window.ContentRendered += async (_, _) =>
        {
            try
            {
                // Update state now lives in SettingsView, not in a home header row.
                // Keep home captures, and verify each injected state in the actual settings view below.
                foreach (var width in new[] { 900, 720 })
                {
                    window.Width = width;
                    await window.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ContextIdle);
                    Capture(window, output, $"{width}-inactive");
                    CaptureSettings(window, window.Updates, output, $"{width}-settings-inactive", width);
                    var opened = new List<string>();
                    using var available = new UpdateViewModel(new SyntheticSource(_ => Task.FromResult<ApprovedUpdate?>(Patch)), "1.0.0", uri => opened.Add(uri.AbsoluteUri));

                    await available.CheckAsync();
                    await window.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ContextIdle);
                    Capture(window, output, $"{width}-available");
                    CaptureSettings(window, available, output, $"{width}-settings-available", width);
                    CapturePopup(window, available, output, $"{width}-startup-popup", width);
                    available.DownloadCommand.Execute(null);
                    if (opened.Count != 1 || opened[0] != UpdateViewModel.OfficialWebsite) throw new Exception("Synthetic handoff target mismatch");
                    var betaOpened = new List<string>();
                    using var beta = new UpdateViewModel(new SyntheticSource(_ => Task.FromResult<ApprovedUpdate?>(new("0.2.0-beta.1", new string('a',40), new string('b',64)))),
                        "0.1.0-proto.2", uri => betaOpened.Add(uri.AbsoluteUri), revalidateBeforeDownload: true);
                    int betaNotices = 0; beta.StartupUpdateAvailable += () => betaNotices++;
                    await beta.CheckOnStartupOnceAsync(); await beta.CheckOnStartupOnceAsync();
                    if (betaNotices != 1 || !beta.UpdateAvailable || !beta.Status.Contains("בטא")) throw new Exception("Beta startup notice missing");
                    CaptureSettings(window, beta, output, $"{width}-beta-settings", width);
                    CapturePopup(window, beta, output, $"{width}-beta-startup-popup", width);
                    if (betaOpened.Count != 0) throw new Exception("Beta notice opened browser without explicit click");
                    beta.DownloadCommand.Execute(null); await beta.CurrentCheck;
                    if (betaOpened.Count != 1 || betaOpened[0] != UpdateViewModel.OfficialWebsite) throw new Exception("Beta handoff mismatch");
                    using var failure = new UpdateViewModel(new SyntheticSource(_ => throw new HttpRequestException("synthetic")), "1.0.0", _ => throw new Exception("Unexpected browser call"));
                    await failure.CheckAsync();
                    await window.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ContextIdle);
                    Capture(window, output, $"{width}-failure");
                    CaptureSettings(window, failure, output, $"{width}-settings-failure", width);
                    var gate = new TaskCompletionSource<ApprovedUpdate?>();
                    using var busy = new UpdateViewModel(new SyntheticSource(_ => gate.Task), "1.0.0", _ => throw new Exception("Unexpected browser call"));
                    var pending = busy.CheckAsync();
                    await window.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ContextIdle);
                    Capture(window, output, $"{width}-busy");
                    CaptureSettings(window, busy, output, $"{width}-settings-busy", width);
                    gate.SetResult(null); await pending;

                }
                await CaptureCaptureHoverFrames(window, output);
                await CaptureProductionEventPath(window, output);
                await CaptureMainNoticeEventPath(window, output);
                File.WriteAllText(Path.Combine(output, "capture-evidence.json"), JsonSerializer.Serialize(Evidence, new JsonSerializerOptions { WriteIndented = true }));
                app.Shutdown(0);
            }
            catch (Exception ex) { Console.Error.WriteLine(ex); File.WriteAllText(Path.Combine(output, "capture-error.txt"), ex.ToString()); app.Shutdown(1); }
        };
        return app.Run(window);
    }
    private static async Task CaptureCaptureHoverFrames(MainWindow window, string output)
    {
        // Sample the product's own period, not a historical animation duration.
        // Compare only the icon, with the same dispatcher boundary for both endpoints.
        window.Width = 900;
        await window.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ContextIdle);
        var icon = Descendants(window).OfType<CaptureHoverIcon>().Single();
        var period = CaptureHoverMotion.LoopSeconds;
        var hashes = new Dictionary<string, string>();
        foreach (var fraction in new[] { 0.0, 0.25, 0.5, 0.75 })
        {
            var t = fraction * period;
            icon.RenderFrameAt(t);
            await window.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ContextIdle);
            var name = $"900-capture-hover-t{(int)Math.Round(t * 1000):0000}";
            Capture(window, output, name);
            hashes[name] = RenderHash(window, icon);
        }
        icon.RenderFrameAt(period);
        await window.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ContextIdle);
        var looped = RenderHash(window, icon);
        icon.RenderFrameAt(0);
        await window.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ContextIdle);
        var reset = RenderHash(window, icon);
        if (hashes.Values.Distinct().Count() != 4) throw new Exception("Hover animation frames do not move");
        if (looped != reset || reset != hashes.Values.First()) throw new Exception("Hover animation frame changed after loop wrap");
        Evidence.Add(new { state = "900-capture-hover-frames", frames = hashes, loopSeconds = period, seamless = "one complete product period renders identical icon pixels to frame zero", comparison = "exact icon-region pixel hashes; same dispatcher flush for every frame", driving = "CaptureHoverIcon.RenderFrameAt exact-time hook; no mouse or real hover" });
    }
    private static string RenderHash(Window window, FrameworkElement icon)
    {
        window.UpdateLayout();
        var width = checked((int)Math.Ceiling(window.ActualWidth)); var height = checked((int)Math.Ceiling(window.ActualHeight));
        var bitmap = new RenderTargetBitmap(width, height, 96, 96, PixelFormats.Pbgra32);
        bitmap.Render(window);
        var bounds = icon.TransformToAncestor(window).TransformBounds(new Rect(icon.RenderSize));
        var x = checked((int)Math.Floor(bounds.Left)); var y = checked((int)Math.Floor(bounds.Top));
        var right = checked((int)Math.Ceiling(bounds.Right)); var bottom = checked((int)Math.Ceiling(bounds.Bottom));
        if (x < 0 || y < 0 || right > width || bottom > height || right <= x || bottom <= y)
            throw new Exception("Hover icon is outside the capture");
        var region = new CroppedBitmap(bitmap, new Int32Rect(x, y, right - x, bottom - y));
        var pixels = new byte[checked(region.PixelWidth * region.PixelHeight * 4)];
        region.CopyPixels(pixels, checked(region.PixelWidth * 4), 0);
        return Convert.ToHexStringLower(System.Security.Cryptography.SHA256.HashData(pixels));
    }
    private sealed class CatalogHandler(byte[] body) : HttpMessageHandler
    {
        public int Calls;
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
        {
            Calls++;
            if (request.RequestUri!.AbsoluteUri != "https://my-sochen.github.io/Start-app/synthetic-beta-notice.json") throw new Exception("Wrong source");
            var response = new HttpResponseMessage(System.Net.HttpStatusCode.OK) { RequestMessage = request, Content = new ByteArrayContent(body) };
            response.Content.Headers.ContentType = new("application/json"); return Task.FromResult(response);
        }
    }
    private static async Task CaptureProductionEventPath(Window owner, string output)
    {
        // Exact real composition reads actual App identity. Handler supplies bytes only, never a real request.
        var now = DateTimeOffset.UtcNow;
        var doc = new { schema=1, revision=1, channel="beta-notice", generated_utc=now.AddMinutes(-1).ToString("yyyy-MM-ddTHH:mm:ssZ"), expires_utc=now.AddHours(1).ToString("yyyy-MM-ddTHH:mm:ssZ"), releases=new[] {new {version="0.2.0-beta.1", tag="v0.2.0-beta.1", commit=new string('a',40), release_id=1, asset_id=2, asset="CTW-Launcher-Setup-0.2.0-beta.1.exe", size=10, sha256=new string('b',64), layout="installer-v1", approval_record_id="synthetic-not-approval"}}};
        foreach (var width in new[] {900,720})
        {
            var handler = new CatalogHandler(JsonSerializer.SerializeToUtf8Bytes(doc)); var opened = new List<string>();
            var updates = UpdateComposition.CreateWithTransport(new("https://my-sochen.github.io/Start-app/synthetic-beta-notice.json"), handler, uri=>opened.Add(uri.AbsoluteUri), ()=>now);
            if (updates.InstalledVersionDisplay != "גרסה מותקנת: 0.1.0-proto.2") throw new Exception("Actual App identity not composed");
            using var store = new JsonStore(Path.Combine(output,"event-store-"+width,"store.json"));
            var actual = new MainWindow(updates) { Owner=owner, Width=width, Height=560, DataContext=new MainViewModel(store,new NotImplementedLauncher()) };
            actual.Show();
            var deadline=DateTime.UtcNow.AddSeconds(5); UpdateAvailableWindow[] notices=[];
            do {await actual.Dispatcher.InvokeAsync(()=>{},DispatcherPriority.ContextIdle);notices=actual.OwnedWindows.OfType<UpdateAvailableWindow>().ToArray();if(notices.Length==1)break;await Task.Delay(25);}while(DateTime.UtcNow<deadline);
            if(notices.Length!=1||handler.Calls!=1||opened.Count!=0||!updates.UpdateAvailable)throw new Exception("Real Loaded/source/event/popup chain failed");
            if(updates.Status != "גרסת בטא זמינה 0.2.0-beta.1. ההורדה תיפתח באתר הרשמי; ההתקנה ידנית.")throw new Exception("Exact isolated offered beta version missing");
            var popup=notices.Single();CheckVersionInlines(popup);Capture(popup,output,width+"-event-beta-popup");CaptureSettings(actual,updates,output,width+"-event-beta-settings",width);
            await updates.CheckOnStartupOnceAsync();
            if(handler.Calls!=1||actual.OwnedWindows.OfType<UpdateAvailableWindow>().Count()!=1)throw new Exception("Duplicate startup discovery/popup");
            popup.Close();await actual.Dispatcher.InvokeAsync(()=>{},DispatcherPriority.ContextIdle);
            if(!updates.UpdateAvailable||opened.Count!=0)throw new Exception("Dismissal affected optional offer");
            updates.DownloadCommand.Execute(null);await updates.CurrentCheck;
            if(handler.Calls!=2||opened.Count!=1||opened.Single()!=UpdateViewModel.OfficialWebsite)throw new Exception("Event path explicit click/revalidation failed");
            Evidence.Add(new {state=width+"-production-event-path", handler.Calls, popupCreatedBy="MainWindow.Loaded -> real stamped composition -> BetaNoticeSource HTTP/schema -> startup event -> owned actual popup", network="synthetic handler only", publication="none", explicitBrowserSinkCalls=opened.Count});
            actual.Close();
        }
    }
    private sealed class MainNoticeHandler : HttpMessageHandler
    {
        private readonly Dictionary<string,string> _routes=JsonSerializer.Deserialize<Dictionary<string,string>>(File.ReadAllText(Path.Combine(AppContext.BaseDirectory,"main-notice.fixture.json")))!;
        public readonly List<string> Requests=[];
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request,CancellationToken token)
        {
            token.ThrowIfCancellationRequested();
            const string root="https://api.github.com/repos/my-sochen/Start-app";
            if(request.RequestUri is null || !request.RequestUri.AbsoluteUri.StartsWith(root+"/",StringComparison.Ordinal) || request.Headers.Authorization is not null)throw new Exception("Unexpected MAIN notice request");
            var path=request.RequestUri.AbsoluteUri[root.Length..];Requests.Add(path);
            var response=new HttpResponseMessage(System.Net.HttpStatusCode.OK){RequestMessage=request,Content=new StringContent(_routes[path],System.Text.Encoding.UTF8,"application/json")};return Task.FromResult(response);
        }
    }
    private static async Task CaptureMainNoticeEventPath(Window owner,string output)
    {
        foreach(var width in new[]{900,720})
        {
            var handler=new MainNoticeHandler();var opened=new List<string>();
            var updates=UpdateComposition.CreateWithMainNoticeTransport(handler,u=>opened.Add(u.AbsoluteUri),()=>new DateTimeOffset(2026,11,18,9,0,0,TimeSpan.Zero));
            if(updates.InstalledVersionDisplay!="גרסה מותקנת: 0.1.0-proto.2")throw new Exception("Actual combined App identity missing");
            using var store=new JsonStore(Path.Combine(output,"main-notice-store-"+width,"store.json"));
            var actual=new MainWindow(updates){Owner=owner,Width=width,Height=560,DataContext=new MainViewModel(store,new NotImplementedLauncher())};actual.Show();
            var deadline=DateTime.UtcNow.AddSeconds(5);UpdateAvailableWindow[] notices=[];
            do{await actual.Dispatcher.InvokeAsync(()=>{},DispatcherPriority.ContextIdle);notices=actual.OwnedWindows.OfType<UpdateAvailableWindow>().ToArray();if(notices.Length==1)break;await Task.Delay(25);}while(DateTime.UtcNow<deadline);
            if(notices.Length!=1 || handler.Requests.Count!=11 || opened.Count!=0 || !updates.UpdateAvailable)throw new Exception("MAIN notice Loaded/source/popup chain failed");
            var popup=notices.Single();CheckVersionInlines(popup);Capture(popup,output,width+"-main-notice-popup");CaptureSettings(actual,updates,output,width+"-main-notice-settings",width);
            await updates.CheckOnStartupOnceAsync();if(handler.Requests.Count!=11 || actual.OwnedWindows.OfType<UpdateAvailableWindow>().Count()!=1)throw new Exception("MAIN notice duplicate startup");
            popup.Close();updates.DownloadCommand.Execute(null);await updates.CurrentCheck;
            if(handler.Requests.Count!=22 || opened.Count!=1 || opened.Single()!=UpdateViewModel.OfficialWebsite)throw new Exception("MAIN notice explicit recheck/site handoff");
            Evidence.Add(new{state=width+"-main-notice-event-path",requests=handler.Requests.ToArray(),startupReads=11,clickReads=11,explicitBrowserSinkCalls=opened.Count,publication="none",network="fixed synthetic API transcript only",chain="MainWindow.Loaded -> actual stamped App factory -> MainBetaNoticeSource tree/blob/publication/asset/tag/ref -> owned popup -> explicit site sink"});
            actual.Close();
        }
    }
    private static void CheckVersionInlines(Window window)
    {
        var probe=new VersionDisplayText {FlowDirection=FlowDirection.RightToLeft,DisplayText="גרסת בטא זמינה 0.2.0-beta.1. ההתקנה ידנית."};
        if(probe.Inlines.OfType<System.Windows.Documents.Run>().Count(r=>r.Text=="0.2.0-beta.1"&&r.FlowDirection==FlowDirection.LeftToRight)!=1)throw new Exception("LTR inline before sentence period missing");
        probe.DisplayText="אין כרגע גרסה מאושרת";
        if(string.Concat(probe.Inlines.OfType<System.Windows.Documents.Run>().Select(r=>r.Text))!=probe.DisplayText||probe.Inlines.OfType<System.Windows.Documents.Run>().Any(r=>r.ReadLocalValue(System.Windows.Documents.Inline.FlowDirectionProperty)!=DependencyProperty.UnsetValue))throw new Exception("Old version inline retained after status changed");
        var displays=Descendants(window).OfType<VersionDisplayText>().ToArray();
        if(displays.Length==0)throw new Exception("No version display controls");
        foreach(var block in displays)
        {
            var runs=block.Inlines.OfType<System.Windows.Documents.Run>().ToArray();
            if(string.Concat(runs.Select(r=>r.Text))!=block.DisplayText)throw new Exception("Version display changed original text");
            foreach(var token in new[]{"0.1.0-proto.2","0.2.0-beta.1"}.Where(block.DisplayText.Contains))
                if(runs.Count(r=>r.Text==token&&r.FlowDirection==FlowDirection.LeftToRight)!=1)throw new Exception("Exact LTR version inline missing");
        }
    }
    private static void CapturePopup(Window owner, UpdateViewModel updates, string output, string name, int width)
    {
        var popup = new UpdateAvailableWindow(updates) { Owner = owner, Width = width == 900 ? 560 : 460 };
        popup.Show(); popup.UpdateLayout();
        var buttons = Descendants(popup).OfType<Button>().ToArray();
        if (!buttons.Any(b => ReferenceEquals(b.Command, updates.DownloadCommand) && b.IsEnabled))
            throw new Exception("Popup official update button missing or disabled");
        if (!buttons.Any(b => b.Content as string == "לא עכשיו")) throw new Exception("Popup dismissal missing");
        CheckVersionInlines(popup);Capture(popup, output, name); popup.Close();
        if (!updates.UpdateAvailable) throw new Exception("Popup dismissal changed update state");
    }
    private static void CaptureSettings(Window owner, UpdateViewModel updates, string output, string name, int width)
    {
        // Actual settings screen XAML (the in-window הגדרות view), shared synthetic VM,
        // hosted standalone for the capture. Production embeds the same view as an overlay.
        var host = new Window { Owner = owner, Width = width, Height = 560, WindowStartupLocation = WindowStartupLocation.CenterOwner };
        host.Content = new SettingsView { DataContext = updates };
        host.Show(); host.UpdateLayout();
        var buttons = Descendants(host).OfType<Button>().Where(b => b.Content is string text && text == "בדוק עדכונים").ToArray();
        if (buttons.Length != 1) throw new Exception("Settings must own exactly one manual check");
        var topBar = ((Grid)((Border)owner.Content).Child).Children.OfType<Border>().Single(b => Grid.GetRow(b) == 0 && Grid.GetRowSpan(b) == 1);
        if (Descendants(topBar).OfType<Button>().Any(b => b.Content is string text && text == "בדוק עדכונים"))
            throw new Exception("Manual check must not remain in main top bar");
        if (!Descendants(host).OfType<TextBlock>().Any(t => t.Text == "עדכונים"))
            throw new Exception("Updates group header missing");
        if (!Descendants(host).OfType<TextBlock>().Any(t => t.Text == updates.VersionValueDisplay))
            throw new Exception("Installed version value missing");
        Capture(host, output, name); host.Close();
    }
    private static IEnumerable<DependencyObject> Descendants(DependencyObject root)
    {
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(root); i++)
        { var child = VisualTreeHelper.GetChild(root, i); yield return child; foreach (var next in Descendants(child)) yield return next; }
    }
    private static void Capture(Window window, string output, string name)
    {
        window.UpdateLayout();
        // Render the window visual root, not its margin/RTL-transformed child.
        // The root includes the actual opaque window background and preserves
        // inherited RTL transforms, avoiding clipped/mirrored child-only renders.
        var width = checked((int)Math.Ceiling(window.ActualWidth)); var height = checked((int)Math.Ceiling(window.ActualHeight));
        var popup = window is UpdateAvailableWindow;
        // The popup sizes to content, unlike the main window. Its content is the
        // lower bound, not a stale screenshot height from the former fixed layout.
        if (popup)
        {
            if (window.Content is not FrameworkElement content) throw new Exception("Popup content missing");
            content.Measure(new Size(Math.Max(0, width), double.PositiveInfinity));
            if (height + 1 < content.DesiredSize.Height || content.ActualHeight + 1 < content.DesiredSize.Height)
                throw new Exception("Popup content is clipped vertically");
            foreach (var element in Descendants(content).OfType<FrameworkElement>().Where(e => e.IsVisible && (e is Button || e is TextBlock)))
            {
                var bounds = element.TransformToAncestor(window).TransformBounds(new Rect(element.RenderSize));
                if (bounds.Left < -1 || bounds.Top < -1 || bounds.Right > width + 1 || bounds.Bottom > height + 1)
                    throw new Exception("Popup visible text or control is outside the capture");
            }
        }
        if (width < (popup ? 460 : 720) || height < (popup ? 1 : 400))
            throw new Exception($"Invalid window render bounds: {width}x{height}");
        var bitmap = new RenderTargetBitmap(width, height, 96, 96, PixelFormats.Pbgra32);
        bitmap.Render(window);
        // Window.ActualWidth/Height include nonclient space not painted by WPF.
        // Find every painted pixel. Only discard wholly transparent TRAILING
        // rows/columns, never content, leading space or a partly painted strip.
        var pixels = new byte[checked(width * height * 4)];
        bitmap.CopyPixels(pixels, checked(width * 4), 0);
        var paintedWidth = 0; var paintedHeight = 0;
        for (var y = 0; y < height; y++)
            for (var x = 0; x < width; x++)
                if (pixels[(y * width + x) * 4 + 3] != 0)
                { paintedWidth = Math.Max(paintedWidth, x + 1); paintedHeight = Math.Max(paintedHeight, y + 1); }
        // Refuse empty/implausible captures rather than hide a rendering failure.
        if (paintedWidth < width - 40 || paintedHeight < height - 80 || paintedWidth == 0 || paintedHeight == 0)
            throw new Exception($"Unexpected painted bounds: {paintedWidth}x{paintedHeight} within {width}x{height}");
        var painted = new CroppedBitmap(bitmap, new Int32Rect(0, 0, paintedWidth, paintedHeight));
        var encoder = new PngBitmapEncoder(); encoder.Frames.Add(BitmapFrame.Create(painted));
        using (var stream = File.Create(Path.Combine(output, name + ".png"))) encoder.Save(stream);
        var buttons = Descendants(window).OfType<Button>().Where(b => b.Content is string s && (s == "בדוק עדכונים" || s == "פתח הורדה רשמית" || s == "עדכון - פתח הורדה רשמית" || s == "עדכן עכשיו" || s == "לא עכשיו")).Select(b => new { text = b.Content, enabled = b.IsEnabled, visible = b.IsVisible, width = b.ActualWidth }).ToArray();
        Evidence.Add(new { state = name, requestedWindowWidth = window.Width, actualWindowWidth = window.ActualWidth, minimumWindowWidth = window.MinWidth, width, height, paintedWidth, paintedHeight, buttons, rendering = "Actual WPF window visual root at 96dpi; only wholly transparent trailing nonclient strips omitted; native titlebar/taskbar not captured; synthetic update source and browser sink" });
    }
}
