$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$project = Join-Path $root 'obj/TimelineAutoLoadChecks'
New-Item -ItemType Directory -Path $project -Force | Out-Null
Copy-Item (Join-Path $root 'Common/BundledTimelineSync.cs'), (Join-Path $root 'Common/BundledTimelineAutoLoad.cs') $project -Force
@'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>Exe</OutputType>
    <TargetFramework>net9.0</TargetFramework>
    <ImplicitUsings>enable</ImplicitUsings>
    <Nullable>enable</Nullable>
  </PropertyGroup>
</Project>
'@ | Set-Content -LiteralPath (Join-Path $project 'Checks.csproj') -Encoding utf8

# Compile the actual sync and auto-loader against a host that records loads but
# cannot execute game actions or reach live config. All PTLs live in a sandbox.
@'
using System.Collections.Concurrent;
using System.Reflection;
using System.Text.Json;
using LuliPR.Common;
using PromeRotation.Core;
using PromeRotation.Data;
using PromeRotation.PureTimeline;
using PromeRotation.PureTimeline.Model;
using PromeRotation.PureTimeline.Runtime;
using PromeRotation.Timeline.Core;
using ECommons.DalamudServices;

namespace ECommons.GameHelpers
{
    public static class Player { public static ulong CID => ECommons.DalamudServices.Svc.PlayerState.ContentId; }
}
namespace Dalamud.Game.ClientState.Conditions
{
    public enum ConditionFlag { BetweenAreas, BetweenAreas51 }
}
namespace ECommons.DalamudServices
{
    using Dalamud.Game.ClientState.Conditions;
    public static class Svc
    {
        public static readonly Client ClientState = new();
        public static readonly Player PlayerState = new();
        public static readonly Conditions Condition = new();
        public static readonly LogStub Log = new();
        public static readonly PluginStub PluginInterface = new();
        public static readonly FrameworkStub Framework = new();
    }
    public sealed class FrameworkStub { public bool IsInFrameworkUpdateThread = true; }
    public sealed class Client
    {
        public bool IsLoggedIn = true;
        public uint TerritoryType = 1238;
        public event Action<int, int>? Logout;
        public void LogOut() => Logout?.Invoke(0, 0);
    }
    public sealed class Player { public ulong ContentId = 123; }
    public sealed class Conditions
    {
        public bool BetweenAreas;
        public bool this[ConditionFlag flag] => BetweenAreas;
    }
    public sealed class LogStub
    {
        public readonly List<string> Errors = new();
        public void Info(string s) { }
        public void Warning(string s) { }
        public void Error(Exception e, string s) => Errors.Add(s + ": " + e.Message);
    }
    public sealed class PluginStub
    {
        public DirectoryInfo ConfigDirectory { get; } = Directory.CreateDirectory(
            Path.Combine(Path.GetTempPath(), "LuliTimelineAutoLoadTests-" + Guid.NewGuid().ToString("N")));
    }
}
namespace PromeRotation.Core
{
    public sealed class Job { public uint RowId = 39; }
    public sealed class Character { public Job ClassJob { get; } = new(); }
    public static class Core { public static Character? Me = new(); }
    public static class GameData
    {
        public static bool Combat;
        public static float Countdown;
        public static bool IsInCombat() => Combat;
        public static float GetCountdown() => Countdown;
    }
}
namespace PromeRotation.Data
{
    public enum AcrState { Off, On, Hold }
    public sealed class PromeSettings
    {
        public static readonly PromeSettings Instance = new();
        public AcrState EnableAcr = AcrState.On;
    }
}
namespace PromeRotation.PureTimeline.Model
{
    public sealed class PtlMeta { public string TimelineGuid = ""; }
    public sealed class PtlDefinition { public PtlMeta Meta { get; } = new(); }
}
namespace PromeRotation.PureTimeline.Runtime
{
    public enum PtlState { Stopped, Loaded, Running }
    public sealed class EngineStub { public PtlState State { get; set; } }
    public sealed class AxisStub
    {
        public PtlDefinition? LoadedDefinition { get; set; }
        public string? LoadedFile { get; set; }
        public EngineStub Engine { get; } = new();
    }
}
namespace PromeRotation.PureTimeline
{
    public static class PtlManager
    {
        public static readonly AxisStub Main = new();
        public static readonly List<AxisStub> Auxiliary = new();
        public static int Attempts, Unloads;
        public static bool Reject;
        public static string? LastPath;
        internal static PtlDefinition? LoadedDefinition => Main.LoadedDefinition;
        public static PtlState State => Main.Engine.State;
        internal static IEnumerable<AxisStub> EnumerateAxes() => new[] { Main }.Concat(Auxiliary);
        internal static bool LoadFromFile(string path)
        {
            Attempts++;
            if (Reject) return false;
            using var json = JsonDocument.Parse(File.ReadAllText(path));
            var definition = new PtlDefinition();
            definition.Meta.TimelineGuid = json.RootElement.GetProperty("Meta").GetProperty("TimelineGuid").GetString()!;
            Main.LoadedDefinition = definition;
            Main.LoadedFile = path;
            Main.Engine.State = PtlState.Loaded;
            LastPath = path;
            return true;
        }
        public static void Unload()
        {
            Unloads++;
            Main.LoadedDefinition = null;
            Main.Engine.State = PtlState.Stopped;
        }
        public static void Reset()
        {
            Attempts = Unloads = 0;
            Main.LoadedDefinition = null;
            Main.Engine.State = PtlState.Stopped;
            Auxiliary.Clear(); Reject = false; LastPath = null;
        }
    }
}
namespace PromeRotation.Timeline.Core
{
    public sealed class TimelineEngine
    {
        public static readonly TimelineEngine Instance = new();
        public bool IsRunning;
    }
}
namespace LuliPR.Common
{
    public sealed class BundledTimelineSyncState
    {
        public string FileName { get; set; } = "";
        public string Sha256 { get; set; } = "";
        public bool Disabled { get; set; }
    }
    public sealed class SettingsStub
    {
        public bool AutoLoadTimelines { get; set; } = true;
        public ConcurrentDictionary<string, BundledTimelineSyncState> BundledTimelines { get; } = new(StringComparer.OrdinalIgnoreCase);
    }
    internal static class AcrSettingsStore
    {
        internal static SettingsStub Current { get; } = new();
        internal static void Save() { }
    }
}

internal static class Checks
{
    private const string Eden = "dc622ca2-4c4c-43a2-a1e9-3e14b399ed65";
    private const string M12s = "bc0a5751-8c84-469a-88bd-98c2289dd601";
    private const string Star = "dadb1b04-ef4c-4719-a9d9-319c7c649712";
    private static readonly string DirectoryPath = Path.Combine(Svc.PluginInterface.ConfigDirectory.FullName, "PureTimelines");
    private static int assertions;

    private static void Assert(bool condition, string message)
    {
        if (!condition) throw new Exception(message);
        assertions++;
    }
    private static string Write(string file, string guid = Eden, int territory = 1238, object? job = null)
    {
        Directory.CreateDirectory(DirectoryPath);
        var path = Path.Combine(DirectoryPath, file);
        File.WriteAllText(path, JsonSerializer.Serialize(new
        {
            Version = "1.0.0", Meta = new { Format = "PTL", TimelineGuid = guid, Name = file, TerritoryId = territory, JobId = job ?? 39 },
            Anchors = Array.Empty<object>(), Entries = Array.Empty<object>()
        }));
        return path;
    }
    private static void Tick()
    {
        typeof(BundledTimelineAutoLoad).GetField("nextAttemptAt", BindingFlags.Static | BindingFlags.NonPublic)!.SetValue(null, 0L);
        BundledTimelineAutoLoad.Update();
    }
    private static async Task Refresh()
    {
        var revision = BundledTimelineSync.CatalogRevision;
        BundledTimelineSync.RequestLocalRefresh();
        for (var i = 0; i < 100 && BundledTimelineSync.CatalogRevision == revision; i++) await Task.Delay(10);
        Assert(BundledTimelineSync.CatalogRevision != revision, "Background catalog refresh must finish");
    }
    private static async Task Ready(uint territory = 1238, uint job = 39)
    {
        BundledTimelineAutoLoad.Exit(); PtlManager.Reset();
        AcrSettingsStore.Current.AutoLoadTimelines = true;
        AcrSettingsStore.Current.BundledTimelines.Clear();
        PromeSettings.Instance.EnableAcr = AcrState.On;
        Svc.ClientState.IsLoggedIn = true; Svc.ClientState.TerritoryType = territory;
        Svc.PlayerState.ContentId = 123; Svc.Condition.BetweenAreas = false;
        Svc.Framework.IsInFrameworkUpdateThread = true;
        Core.Me = new(); Core.Me.ClassJob.RowId = job;
        GameData.Combat = false; GameData.Countdown = 0;
        TimelineEngine.Instance.IsRunning = false;
        BundledTimelineAutoLoad.Enter(job);
        Tick(); await Refresh();
    }
    private static PtlDefinition Definition(string guid)
    {
        var d = new PtlDefinition(); d.Meta.TimelineGuid = guid; return d;
    }
    public static async Task Main()
    {
        var renamed = Write("renamed-eden.json");
        Write("m12s.json", M12s, 1327);
        Write("star.json", Star, 1363);
        await Ready(); Tick();
        Assert(PtlManager.Attempts == 1 && PtlManager.LastPath == renamed, "Known GUID must load its renamed local file for the matching map/job");
        for (var i = 0; i < 20; i++) Tick();
        await Refresh(); Tick();
        Assert(PtlManager.Attempts == 1, "Repeated updates/cloud refreshes must not reload a completed visit");
        PtlManager.Unload(); Tick();
        Assert(PtlManager.Attempts == 1, "Manual unload must remain effective for this visit");

        await Ready(); AcrSettingsStore.Current.AutoLoadTimelines = false; Tick();
        Assert(PtlManager.Attempts == 0, "Auto-load setting off must not load");
        AcrSettingsStore.Current.AutoLoadTimelines = true; Tick(); await Refresh(); Tick();
        Assert(PtlManager.Attempts == 1, "Enabling auto-load in the same map must arm a new visit");
        BundledTimelineAutoLoad.Exit();
        Assert(PtlManager.Main.LoadedDefinition == null, "Leaving this ACR must release its own automatic main axis");

        await Ready(); PromeSettings.Instance.EnableAcr = AcrState.Off; Tick();
        Assert(PtlManager.Attempts == 0, "ACR off must not load");
        PromeSettings.Instance.EnableAcr = AcrState.Hold; Tick();
        Assert(PtlManager.Attempts == 0, "ACR Hold must not load");
        PromeSettings.Instance.EnableAcr = AcrState.On; Tick(); await Refresh(); Tick();
        Assert(PtlManager.Attempts == 1, "Turning on the ACR inside the instance must load");

        await Ready(1238, 30); Tick();
        Assert(PtlManager.Attempts == 0, "Ninja must not load Reaper-only timelines");
        await Ready(9999); Tick();
        Assert(PtlManager.Attempts == 0, "Unmatched maps must not load");
        await Ready(); Core.Me!.ClassJob.RowId = 30; Tick();
        Assert(PtlManager.Attempts == 0, "Transient player job/ACR mismatch must wait");
        await Ready(); Svc.ClientState.IsLoggedIn = false; Tick();
        Assert(PtlManager.Attempts == 0, "Logged-out sessions must not load");
        await Ready(); Svc.Condition.BetweenAreas = true; Tick();
        Assert(PtlManager.Attempts == 0, "Loading screens must not load a timeline");
        Svc.Condition.BetweenAreas = false; Tick();
        Assert(PtlManager.Attempts == 1, "Loading-screen exit must resume the pending match");
        await Ready(); Svc.Framework.IsInFrameworkUpdateThread = false; Tick();
        Assert(PtlManager.Attempts == 0, "Off-thread lifecycle calls must never load into the game engine");
        Svc.Framework.IsInFrameworkUpdateThread = true; Tick();
        Assert(PtlManager.Attempts == 1, "Framework update must pick up deferred lifecycle work");

        await Ready(); GameData.Combat = true; Tick();
        Assert(PtlManager.Attempts == 0, "Entering ACR in combat must defer loading");
        GameData.Combat = false; GameData.Countdown = 15; Tick();
        Assert(PtlManager.Attempts == 0, "Countdown must not be reset by an automatic load");
        GameData.Countdown = 0; Tick();
        Assert(PtlManager.Attempts == 1, "Pending match must load once idle");

        await Ready(); PtlManager.Main.Engine.State = PtlState.Running; Tick();
        Assert(PtlManager.Attempts == 0, "Running primary axis must not be interrupted");
        PtlManager.Main.Engine.State = PtlState.Stopped;
        var aux = new AxisStub(); aux.Engine.State = PtlState.Running; PtlManager.Auxiliary.Add(aux); Tick();
        Assert(PtlManager.Attempts == 0, "Running auxiliary axis must not be interrupted");
        aux.Engine.State = PtlState.Stopped; Tick();
        Assert(PtlManager.Attempts == 1, "Idle axes must allow the pending load");
        await Ready(); TimelineEngine.Instance.IsRunning = true; Tick();
        Assert(PtlManager.Attempts == 0, "Running legacy Trigger axis must not be displaced by PTL mutex");
        TimelineEngine.Instance.IsRunning = false; Tick();
        Assert(PtlManager.Attempts == 1, "Legacy Trigger completion must allow the pending load");

        await Ready(); var manual = Definition(Eden); PtlManager.Main.LoadedDefinition = manual; PtlManager.Main.LoadedFile = renamed; Tick();
        Assert(PtlManager.Attempts == 0, "Same GUID already on primary axis must be adopted without reload");
        BundledTimelineAutoLoad.Exit();
        Assert(ReferenceEquals(PtlManager.Main.LoadedDefinition, manual), "Previously manual primary axis must not become auto-loader-owned");
        await Ready(); PtlManager.Auxiliary.Add(new AxisStub { LoadedDefinition = Definition(Eden), LoadedFile = renamed }); Tick();
        Assert(PtlManager.Attempts == 0, "Same GUID on auxiliary axis must not be duplicated");

        await Ready(); Tick();
        PtlManager.Main.LoadedDefinition = manual; PtlManager.Main.LoadedFile = renamed; // User reloads the same GUID.
        BundledTimelineAutoLoad.Exit();
        Assert(ReferenceEquals(PtlManager.Main.LoadedDefinition, manual), "Manual reload of the same GUID must survive ACR exit");
        await Ready(); Tick(); Svc.ClientState.TerritoryType = 1327;
        BundledTimelineAutoLoad.OnTerritoryChanged(); Tick(); await Refresh(); Tick();
        Assert(PtlManager.Attempts == 2 && PtlManager.Main.LoadedDefinition!.Meta.TimelineGuid == M12s, "Changing to the next supported map must replace the automatic axis");
        Assert(PtlManager.Unloads == 1, "Only the previously owned axis must be unloaded on map exit");

        await Ready(); AcrSettingsStore.Current.BundledTimelines[Eden] = new() { Disabled = true, FileName = "renamed-eden.json" }; Tick();
        Assert(PtlManager.Attempts == 0, "Deleted timeline flag must be respected even before catalog refresh");
        await Refresh(); Tick();
        Assert(!BundledTimelineSync.GetAutoLoadTimelines().Any(t => t.Guid == Eden), "Deleted axes must be omitted from auto-load candidates");
        AcrSettingsStore.Current.BundledTimelines[Eden].Disabled = false; await Refresh(); Tick();
        Assert(PtlManager.Attempts == 1, "Restored timeline must satisfy a still-pending match");

        await Ready(1363); Tick();
        Assert(PtlManager.Attempts == 1, "Installed untested timelines must still match their map/job");
        BundledTimelineAutoLoad.Exit();
        var catalog = (Array)typeof(BundledTimelineSync).GetField("Definitions", BindingFlags.Static | BindingFlags.NonPublic)!.GetValue(null)!;
        var firstDefinition = catalog.GetValue(0)!;
        var unavailable = Activator.CreateInstance(firstDefinition.GetType(),
            "eden-source.json", Eden, "Eden", BundledTimelineSync.TimelineAvailability.Unavailable)!;
        catalog.SetValue(unavailable, 0); await Refresh();
        Assert(!BundledTimelineSync.GetAutoLoadTimelines().Any(t => t.Guid == Eden), "Unavailable catalog entries must never auto-load");
        catalog.SetValue(firstDefinition, 0);
        await Ready(); File.Delete(renamed); await Refresh(); Tick();
        Assert(PtlManager.Attempts == 0, "No local file must wait instead of loading an arbitrary timeline");
        renamed = Write("renamed-eden.json"); await Refresh(); Tick();
        Assert(PtlManager.Attempts == 1, "Newly installed/downloaded candidate must load without re-entering map");

        await Ready(); PtlManager.Reject = true;
        for (var i = 0; i < 8; i++) Tick();
        Assert(PtlManager.Attempts == 3, "Native loader rejection must have bounded retries");
        await Ready(); Tick(); BundledTimelineAutoLoad.Exit(); await Refresh(); Tick();
        Assert(PtlManager.Attempts == 1, "A completed stale background scan must not load after leaving ACR");

        BundledTimelineAutoLoad.Exit();
        Write("renamed-eden.json", job: "invalid"); await Refresh();
        Assert(!BundledTimelineSync.GetAutoLoadTimelines().Any(t => t.Guid == Eden), "Malformed job metadata must be ignored without breaking catalog refresh");
        Assert(Svc.Log.Errors.Count == 0, "Sync operations must finish without background failures");
        Console.WriteLine($"Passed {assertions} timeline auto-load checks; sandbox: {Svc.PluginInterface.ConfigDirectory.FullName}");
    }
}
'@ | Set-Content -LiteralPath (Join-Path $project 'Program.cs') -Encoding utf8

dotnet run --project (Join-Path $project 'Checks.csproj') --configuration Release
if ($LASTEXITCODE -ne 0) { throw 'Timeline auto-load checks failed.' }
