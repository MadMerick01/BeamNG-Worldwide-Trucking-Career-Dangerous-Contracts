using System.Diagnostics;
using System.Net.Http;
using LibVLCSharp.Shared;
using Microsoft.Win32;

namespace CabRadio;

internal static class Program
{
    [STAThread]
    private static int Main(string[] args)
    {
        ApplicationConfiguration.Initialize();
        bool test = args is ["--self-test"];
        using var mutex = new Mutex(true, @"Local\WorldwideTrucking.CabRadio", out bool first);
        if (!first) return 0;
        try
        {
            Core.Initialize();
            using var vlc = new LibVLC("--no-video", "--no-media-library", "--network-caching=1200", "--quiet");
            using var player = new MediaPlayer(vlc);
            if (test) return SmokeTest.Run(vlc, player);
            using var radio = new RadioTray(new Receiver(vlc, player));
            Application.Run(radio);
            return 0;
        }
        catch (Exception ex)
        {
            if (test)
            {
                File.WriteAllText("test-error.txt", ex.ToString());
                return 10;
            }
            MessageBox.Show("Extract the full Cab Radio folder before starting.\n" + ex.Message,
                "Worldwide Trucking Radio", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}

// The local server cannot supply URLs,
// filenames or VLC options. Browser radio remains a separate player.
internal sealed record Controls(int Version, bool? Power, int? Volume,
    double? Latitude = null, double? Longitude = null, int Serial = 0, string? Action = null, bool Follow = true)
{
    public bool Valid => Version == 1 && Power.HasValue && Volume is >= 0 and <= 100;
}

internal sealed class Receiver(LibVLC vlc, MediaPlayer player)
{
    private static readonly Uri Station = new("https://stream.radioparadise.com/mp3-128");
    private bool requested, failed;
    private StationInput? input;
    private Uri? active;
    private long started;
    private int volume = -1;

    public string Status => !requested ? "off" : failed ? "error" :
        player.State == VLCState.Playing ? "playing" : "tuning";

    private void Stop()
    {
        input?.Cancel();
        if (requested) player.Stop();
        input?.Dispose();
        input = null;
        active = null;
        requested = failed = false;
        volume = -1;
    }

    public void Apply(Controls? controls, Uri? testSource = null, Uri? local = null)
    {
        if (controls is not { Valid: true, Power: true }) { Stop(); return; }
        if (requested && active != local) Stop();
        if (!requested)
        {
            requested = true;
            started = Stopwatch.GetTimestamp();
            active = local;
            if (local != null) input = new StationInput(local);
            using var media = input == null ? new Media(vlc, testSource ?? Station) : new Media(vlc, input);

            failed = !player.Play(media);
        }
        if (failed) return;
        var state = player.State;
        if (state is VLCState.Error or VLCState.Ended ||
            (state != VLCState.Playing && Stopwatch.GetElapsedTime(started).TotalSeconds > 20))
        {
            input?.Cancel();
            player.Stop();
            failed = true;
            return;
        }
        if (state == VLCState.Playing) started = Stopwatch.GetTimestamp();
        int target = controls.Volume!.Value;
        if (target != volume || player.Volume != target)
        {
            player.Volume = target;
            volume = target;
        }
    }
}

internal sealed class RadioTray : ApplicationContext
{
    private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    private const string Name = "Worldwide Trucking Radio";
    private readonly Receiver radio;
    private readonly LocalRadio band = new();
    private readonly HttpClient http = new(new HttpClientHandler { AllowAutoRedirect = false, UseProxy = false })
    {
        BaseAddress = new Uri("http://127.0.0.1:47170/cab-radio/v1/"),
        Timeout = TimeSpan.FromMilliseconds(1500),
        MaxResponseContentBufferSize = 1024
    };
    private readonly System.Windows.Forms.Timer timer = new() { Interval = 250 };
    private readonly ContextMenuStrip menu = new();
    private readonly NotifyIcon tray = new() { Icon = SystemIcons.Application };
    private long lastContact;
    private bool closing;

    public RadioTray(Receiver radio)
    {
        this.radio = radio;
        http.DefaultRequestHeaders.Add("X-Cab-Radio", "1");
        tray.Text = Name + " · Waiting for BeamNG";
        menu.Items.Add("Dispatch → Radio → Enable cab radio").Enabled = false;
        var startup = new ToolStripMenuItem("Start with Windows");
        using (var key = Registry.CurrentUser.OpenSubKey(RunKey))
            startup.Checked = key?.GetValue(Name) as string == Command;
        startup.Click += (_, _) =>
        {
            try
            {
                using var key = Registry.CurrentUser.CreateSubKey(RunKey);
                if (startup.Checked) key.DeleteValue(Name, false);
                else key.SetValue(Name, Command);
                startup.Checked = !startup.Checked;
            }
            catch (Exception ex) { MessageBox.Show(ex.Message, Name); }
        };
        menu.Items.Add(startup);
        menu.Items.Add("Exit", null, (_, _) => ExitThread());
        tray.ContextMenuStrip = menu;
        tray.Visible = true;
        timer.Tick += Poll;
        timer.Start();
    }

    private static string Command => $"\"{Application.ExecutablePath}\"";

    private async void Poll(object? sender, EventArgs e)
    {
        timer.Stop(); // Never queue overlapping requests.
        try
        {
            var bytes = await http.GetByteArrayAsync(band.Report(radio.Status));
            if (closing) return;
            var controls = System.Text.Json.JsonSerializer.Deserialize<Controls>(bytes,
                System.Text.Json.JsonSerializerOptions.Web);
            if (controls?.Valid != true) throw new InvalidDataException();
            lastContact = Stopwatch.GetTimestamp();
            band.Update(controls, radio.Status);
            radio.Apply(band.Waiting ? null : controls, local: band.Source);
            tray.Text = Name + " · " + radio.Status;
            timer.Interval = 300;
        }
        catch (Exception ex) when (ex is HttpRequestException or OperationCanceledException
            or System.Text.Json.JsonException or InvalidDataException)
        {
            if (closing) return;
            if (ex is HttpRequestException { StatusCode: System.Net.HttpStatusCode.NotFound } ||
                lastContact == 0 || Stopwatch.GetElapsedTime(lastContact).TotalSeconds >= 4)
            {
                band.Stop();
                radio.Apply(null);
                tray.Text = Name + " · Waiting for BeamNG";
                timer.Interval = 2000;
            }
        }
        finally { if (!closing) timer.Start(); }
    }

    protected override void ExitThreadCore()
    {
        closing = true;
        timer.Dispose();
        band.Stop();
        http.Dispose();
        tray.Dispose();
        menu.Dispose();
        radio.Apply(null);
        base.ExitThreadCore();
    }
}
