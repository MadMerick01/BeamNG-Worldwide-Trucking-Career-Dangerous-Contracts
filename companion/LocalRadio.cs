using System.Net.Http;
using System.Text.Json;

namespace CabRadio;

internal sealed record PointOnEarth(double Lat, double Lon)
{
    public double Km(PointOnEarth other)
    {
        const double rad = Math.PI / 180;
        var a = Math.Pow(Math.Sin((Lat - other.Lat) * rad / 2), 2) +
            Math.Cos(Lat * rad) * Math.Cos(other.Lat * rad) * Math.Pow(Math.Sin((Lon - other.Lon) * rad / 2), 2);
        return 12742 * Math.Asin(Math.Sqrt(Math.Clamp(a, 0, 1)));
    }
}

internal sealed record Station(string Name, Uri Url, PointOnEarth At);

internal static class DirectorySearch
{
    private static readonly HttpClient Client = new(new HttpClientHandler { AllowAutoRedirect = false })
    {
        Timeout = TimeSpan.FromSeconds(6), MaxResponseContentBufferSize = 1024 * 1024
    };

    static DirectorySearch() => Client.DefaultRequestHeaders.UserAgent.ParseAdd("WorldwideTrucking-CabRadio/1.0");

    internal static Station[] Parse(string json, PointOnEarth here, int radius)
    {
        using var document = JsonDocument.Parse(json);
        var found = new List<Station>();
        foreach (var row in document.RootElement.EnumerateArray())
        {
            string Field(string key) => row.TryGetProperty(key, out var field) ? field.ToString().Trim() : "";
            var name = Field("name");
            var url = Field("url_resolved");
            if (url == "") url = Field("url");
            if (name.Length is 0 or > 60 || name.Any(char.IsControl) || Field("hls") == "1" ||
                !Uri.TryCreate(url, UriKind.Absolute, out var uri) || uri.Scheme is not ("http" or "https") ||
                uri.IsLoopback || uri.UserInfo != "" || uri.AbsolutePath.Contains(".m3u", StringComparison.OrdinalIgnoreCase) ||
                !double.TryParse(Field("geo_lat"), System.Globalization.CultureInfo.InvariantCulture, out var lat) ||
                !double.TryParse(Field("geo_long"), System.Globalization.CultureInfo.InvariantCulture, out var lon) ||
                !(Math.Abs(lat) <= 90 && Math.Abs(lon) <= 180)) continue;
            var at = new PointOnEarth(lat, lon);
            if (here.Km(at) <= radius) found.Add(new(name, uri, at));
        }
        return found.OrderBy(s => here.Km(s.At)).DistinctBy(s => s.Name, StringComparer.OrdinalIgnoreCase)
            .DistinctBy(s => s.Url).Take(20).ToArray();
    }

    public static async Task<Station[]> Search(PointOnEarth here, CancellationToken token)
    {
        Station[] best = [];
        foreach (var radius in new[] { 50, 150, 400, 1500 })
        {
            var query = FormattableString.Invariant($"/json/stations/search?has_geo_info=true&hidebroken=true&order=clickcount&reverse=true&limit=100&geo_lat={here.Lat:F3}&geo_long={here.Lon:F3}&geo_distance={radius * 1000}");
            foreach (var host in new[] { "de1", "de2", "fi1" })
            {
                token.ThrowIfCancellationRequested();
                try
                {
                    var json = await Client.GetStringAsync($"https://{host}.api.radio-browser.info{query}", token).ConfigureAwait(false);
                    var stations = Parse(json, here, radius);
                    if (stations.Length > best.Length) best = stations;
                    break;
                }
                catch (Exception e) when (e is HttpRequestException or JsonException or InvalidOperationException or OperationCanceledException)
                {
                    if (host == "fi1") return best;
                }
            }
            if (best.Length >= 6) break;
        }
        return best;
    }
}

// The tray owns all stream addresses. Only plain display labels cross back to the HUD.
internal sealed class LocalRadio(Func<PointOnEarth, CancellationToken, Task<Station[]>>? search = null)
{
    private Station[] stations = [];
    private Station? current;
    private PointOnEarth? here, searched;
    private DateTime nextLocation, nextSearch;
    private Task<Station[]>? pending;
    private CancellationTokenSource? cancel;
    private int serial, failures;
    private bool fixedStation, autoSelect = true;
    public bool Waiting => !fixedStation && current == null && pending != null && autoSelect;
    public Uri? Source => current?.Url;
    private int Index => Array.FindIndex(stations, s => s.Url == Source);

    public string Report(string status)
    {
        var info = pending != null ? "Scanning…" : current != null && here != null ?
            $"{here.Km(current.At):0} km" : searched != null && stations.Length == 0 ? "No local stations" : "";
        var query = $"{(Waiting ? "tuning" : status)}?local=1&loc={(DateTime.UtcNow >= nextLocation ? 1 : 0)}&station={Uri.EscapeDataString(current?.Name ?? (Waiting ? "Local radio" : "Radio Paradise"))}&info={Uri.EscapeDataString(info)}&selected={Index + 1}";
        for (int i = 0; i < Math.Min(6, stations.Length); i++)
            query += $"&p{i + 1}={Uri.EscapeDataString(stations[i].Name)}";
        return query;
    }

    public void Stop()
    {
        cancel?.Cancel();
        cancel?.Dispose();
        cancel = null;
        pending = null;
        searched = here = null;
        nextLocation = nextSearch = default;
        current = null;
        stations = [];
        fixedStation = false;
        autoSelect = true;
        failures = 0;
    }

    public void Update(Controls c, string status, DateTime? timestamp = null)
    {
        if (c.Power != true) { Stop(); serial = c.Serial; return; }
        var now = timestamp ?? DateTime.UtcNow;
        if (c.Latitude is >= -90 and <= 90 && c.Longitude is >= -180 and <= 180)
        {
            here = new(c.Latitude.Value, c.Longitude.Value);
            nextLocation = now.AddSeconds(5);
        }
        if (c.Serial != serial)
        {
            serial = c.Serial;
            failures = 0;
            if (c.Action == "scan")
            {
                nextLocation = nextSearch = default;
                fixedStation = false;
                autoSelect = true;
            }
            else if (c.Action == "main") { fixedStation = true; current = null; }
            else if (stations.Length > 0)
            {
                int index = c.Action switch
                {
                    "next" => (Index + 1) % stations.Length,
                    "prev" => (Math.Max(0, Index) + stations.Length - 1) % stations.Length,
                    ['p','r','e','s','e','t', >= '1' and <= '6'] => c.Action[^1] - '1',
                    _ => -1
                };
                if (index >= 0 && index < stations.Length)
                {
                    current = stations[index];
                    fixedStation = autoSelect = false;
                }
            }
        }
        else if (status == "error" && current != null)
        {
            current = ++failures < stations.Length ? stations[(Index + 1) % stations.Length] : null;
        }
        if (status == "playing") failures = 0;
        if (pending is { IsCompleted: true })
        {
            stations = pending.IsCompletedSuccessfully ? pending.Result : [];
            pending = null;
            failures = 0;
            if (!fixedStation && stations.Length > 0 &&
                (autoSelect || current == null || (c.Follow && here!.Km(current.At) > 150)))
                current = stations[0];
            autoSelect = false;
        }
        if (!fixedStation && c.Follow && here != null && current != null && stations.Length > 0 &&
            here.Km(current.At) > 150 && here.Km(stations[0].At) < here.Km(current.At) && Index < 0)
            current = stations[0];
        if (pending == null && here != null && now >= nextSearch &&
            (searched == null || stations.Length == 0 || here.Km(searched) > 25 || autoSelect))
        {
            searched = here;
            nextSearch = now.AddMinutes(1);
            cancel?.Dispose();
            cancel = new(TimeSpan.FromSeconds(22));
            pending = (search ?? DirectorySearch.Search)(here, cancel.Token);
        }
    }
}
