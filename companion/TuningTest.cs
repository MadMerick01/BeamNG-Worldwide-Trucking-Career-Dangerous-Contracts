namespace CabRadio;

internal static class TuningTest
{
    public static void Run()
    {
        var at = new PointOnEarth(0, 0);
        var stations = DirectorySearch.Parse("""
            [{"name":"B","geo_lat":0.2,"geo_long":0,"url":"https://b.example/live"},
             {"name":"A","geo_lat":0.1,"geo_long":0,"url":"https://a.example/live"},
             {"name":"a","geo_lat":0.3,"geo_long":0,"url":"https://dup.example/live"},
             {"name":"Far","geo_lat":10,"geo_long":0,"url":"https://far.example/live"},
             {"name":"Bad","geo_lat":0,"geo_long":0,"url":"file:///test"}]
            """, at, 50);
        if (stations.Length != 2 || stations[0].Name != "A") throw new Exception("Station filters");
        foreach (var address in new[] { "::1", "127.0.0.1", "192.168.1.1", "::ffff:10.0.0.1", "169.254.169.254" })
            if (StationInput.Public(System.Net.IPAddress.Parse(address))) throw new Exception("Private endpoint");
        var band = new LocalRadio((_, _) => Task.FromResult(stations));
        var c = new Controls(1, true, 35, 0, 0);
        band.Update(c, "off");
        if (!band.Waiting) throw new Exception("Startup scan");
        band.Update(c, "tuning");
        if (band.Source != stations[0].Url || !band.Report("playing").Contains("p2=B")) throw new Exception("Nearest station");
        c = c with { Serial = 1, Action = "next" };
        band.Update(c, "playing");
        band.Update(c, "playing");
        if (band.Source != stations[1].Url) throw new Exception("Repeated command");
        band.Update(c, "error");
        if (band.Source != stations[0].Url) throw new Exception("Skip failed stream");
        band.Update(c, "error");
        if (band.Source != null) throw new Exception("Fallback");
        band.Update(c with { Serial = 2, Action = "preset2" }, "playing");
        if (band.Source != stations[1].Url) throw new Exception("Preset");
        var now = DateTime.UtcNow.AddMinutes(2);
        var remote = new Station("Remote", new Uri("https://remote.example/live"), new(5, 0));
        foreach (var follow in new[] { false, true })
        {
            var drive = new LocalRadio((point, _) => Task.FromResult(point.Lat == 0 ? stations : new[] { remote }));
            var start = c with { Serial = 0, Action = null, Follow = follow };
            drive.Update(start, "off");
            drive.Update(start, "tuning");
            var moved = start with { Latitude = 5 };
            drive.Update(moved, "playing", now);
            drive.Update(moved, "playing", now);
            if (drive.Source != (follow ? remote.Url : stations[0].Url)) throw new Exception("Follow truck");
        }
        band.Stop();
        if (band.Source != null || band.Report("off").Contains("p1=")) throw new Exception("Disconnect");
    }
}
