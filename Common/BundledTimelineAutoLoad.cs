using System.Collections;
using System.Reflection;
using System.Runtime.CompilerServices;
using System.Text.Json;
using Dalamud.Game.ClientState.Conditions;
using ECommons.DalamudServices;
using PromeRotation.Core;
using PromeRotation.Data;
using PromeRotation.PureTimeline;
using PromeRotation.PureTimeline.Model;
using PromeRotation.PureTimeline.Runtime;
using PromeRotation.Timeline.Core;

namespace LuliPR.Common;

/// <summary>Loads managed PTLs on the host's framework update, after the local catalog is ready.</summary>
internal static class BundledTimelineAutoLoad
{
    private static uint activeJobId;
    private static (ulong ContentId, uint TerritoryId, uint JobId)? context;
    private static bool completed;
    private static int refreshRevision;
    private static int failedAttempts;
    private static long nextAttemptAt;
    private static PtlDefinition? ownedDefinition;
    private static uint ownedTerritoryId;

    internal static string Status { get; private set; } = "自动加载：等待启用 ACR";

    internal static void Enter(uint jobId)
    {
        Exit();
        activeJobId = jobId;
    }

    internal static void Exit()
    {
        ReleaseOwnedTimeline();
        activeJobId = 0;
        context = null;
        completed = false;
        Status = "自动加载：等待启用 ACR";
    }

    internal static void OnTerritoryChanged()
    {
        context = null;
        completed = false;
    }

    // UpdateLoginSession is called by PR's IRotationEventHandler on the framework
    // thread, including while no target exists or ACR output is paused. Network
    // and directory scans stay in BundledTimelineSync's background operations.
    internal static void Update()
    {
        if (activeJobId == 0 || !Svc.Framework.IsInFrameworkUpdateThread) return;
        if (!Svc.ClientState.IsLoggedIn || ECommons.GameHelpers.Player.CID == 0)
        {
            ReleaseOwnedTimeline();
            context = null;
            Status = "自动加载：等待登录";
            return;
        }

        var territoryId = Svc.ClientState.TerritoryType;
        if (ownedDefinition != null && territoryId != ownedTerritoryId)
            ReleaseOwnedTimeline();

        if (!AcrSettingsStore.Current.AutoLoadTimelines || PromeSettings.Instance.EnableAcr != AcrState.On)
        {
            context = null;
            Status = AcrSettingsStore.Current.AutoLoadTimelines ? "自动加载：等待启用 ACR" : "自动加载：已关闭";
            return;
        }

        var me = Core.Me;
        if (me == null || me.ClassJob.RowId != activeJobId || territoryId == 0
            || Svc.Condition[ConditionFlag.BetweenAreas] || Svc.Condition[ConditionFlag.BetweenAreas51])
            return;

        var currentContext = (ECommons.GameHelpers.Player.CID, territoryId, activeJobId);
        if (context != currentContext)
        {
            context = currentContext;
            completed = false;
            failedAttempts = 0;
            nextAttemptAt = 0;
            refreshRevision = BundledTimelineSync.CatalogRevision;
            BundledTimelineSync.RequestLocalRefresh();
            Status = "自动加载：正在匹配当前地图和职业";
        }
        if (completed || Environment.TickCount64 < nextAttemptAt
            || BundledTimelineSync.CatalogRevision == refreshRevision)
            return;

        nextAttemptAt = Environment.TickCount64 + 1000;
        var candidate = BundledTimelineSync.GetAutoLoadTimelines().FirstOrDefault(item =>
            item.TerritoryId == territoryId && item.JobId == activeJobId);
        if (candidate == null)
        {
            // A first download or restore can publish a candidate later. Keep
            // waiting for the cached catalog without scanning files each frame.
            Status = "自动加载：当前地图和职业没有已安装的对应时间轴";
            return;
        }
        if (AcrSettingsStore.Current.BundledTimelines.TryGetValue(candidate.Guid, out var saved) && saved.Disabled)
            return;

        if (GameData.IsInCombat() || GameData.GetCountdown() > 0f)
        {
            Status = $"自动加载：等待脱战及倒数结束（{candidate.Name}）";
            return;
        }

        try
        {
            var loaded = HostTimelines.LoadedDefinitions();
            if (loaded.Any(item => string.Equals(HostTimelines.GetGuid(item), candidate.Guid,
                    StringComparison.OrdinalIgnoreCase)))
            {
                completed = true;
                Status = $"自动加载：已加载 {candidate.Name}";
                return;
            }
            if (PtlManager.State == PtlState.Running || HostTimelines.AnyAxisRunning()
                || TimelineEngine.Instance.IsRunning)
            {
                Status = "自动加载：等待正在运行的时间轴结束";
                return;
            }

            if (!HostTimelines.Load(candidate.FilePath))
                throw new InvalidOperationException("PR 未接受时间轴加载请求");
            var definition = HostTimelines.MainDefinition;
            if (definition == null || !string.Equals(HostTimelines.GetGuid(definition), candidate.Guid,
                    StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("PR 加载后的时间轴身份不匹配");

            ownedDefinition = definition;
            ownedTerritoryId = territoryId;
            completed = true;
            Status = $"自动加载：已加载 {candidate.Name}";
            Svc.Log.Info($"Cino ACR: automatically loaded {candidate.Name} in territory {territoryId}, job {activeJobId}.");
        }
        catch (Exception ex)
        {
            failedAttempts++;
            nextAttemptAt = Environment.TickCount64 + 5000;
            completed = failedAttempts >= 3;
            Status = completed ? "自动加载失败，请在 PR 时间轴页手动加载" : "自动加载：暂未成功，稍后重试";
            Svc.Log.Warning($"Cino ACR: timeline auto-load attempt {failedAttempts} failed: {ex.GetBaseException().Message}");
        }
    }

    private static void ReleaseOwnedTimeline()
    {
        if (ownedDefinition == null) return;
        try
        {
            // Object identity distinguishes our load from a subsequent manual
            // reload of the same GUID. Never unload a user's replacement axis.
            if (ReferenceEquals(HostTimelines.MainDefinition, ownedDefinition))
                PtlManager.Unload();
        }
        catch (Exception ex)
        {
            Svc.Log.Warning($"Cino ACR: could not unload its automatic timeline: {ex.GetBaseException().Message}");
        }
        finally
        {
            ownedDefinition = null;
            ownedTerritoryId = 0;
        }
    }

    // PR exposes PTL state publicly, but its UI's file loader and axis list are
    // internal. Bind only these named members and use the same loader as its UI,
    // preserving native ACR validation, custom openers and axis coordination.
    private static class HostTimelines
    {
        private const BindingFlags Static = BindingFlags.Static | BindingFlags.Public | BindingFlags.NonPublic;
        private static readonly MethodInfo? LoadFile = typeof(PtlManager).GetMethod("LoadFromFile", Static,
            null, [typeof(string)], null);
        private static readonly PropertyInfo? Definition = typeof(PtlManager).GetProperty("LoadedDefinition", Static);
        private static readonly MethodInfo? Axes = typeof(PtlManager).GetMethod("EnumerateAxes", Static);
        private static readonly ConditionalWeakTable<PtlDefinition, Identity> Identities = new();
        private sealed record Identity(string Guid);

        internal static PtlDefinition? MainDefinition
            => (Definition ?? throw new MissingMemberException("PR LoadedDefinition")).GetValue(null) as PtlDefinition;

        internal static bool Load(string path)
            => (LoadFile ?? throw new MissingMethodException("PR LoadFromFile")).Invoke(null, [path]) is true;

        internal static string GetGuid(PtlDefinition definition)
        {
            // The TC SDK has no PtlMeta.TimelineGuid. Use the native axis's
            // loaded file, caching its identity for this definition instance.
            if (Identities.TryGetValue(definition, out var identity)) return identity.Guid;
            foreach (var axis in EnumerateAxes())
            {
                if (!ReferenceEquals(axis.GetType().GetProperty("LoadedDefinition")?.GetValue(axis), definition))
                    continue;
                if (axis.GetType().GetProperty("LoadedFile")?.GetValue(axis) is not string path)
                    throw new MissingMemberException("PR axis LoadedFile");
                using var stream = File.OpenRead(path);
                using var json = JsonDocument.Parse(stream);
                var guid = json.RootElement.GetProperty("Meta").GetProperty("TimelineGuid").GetString() ?? "";
                Identities.Add(definition, new Identity(guid));
                return guid;
            }
            return "";
        }

        internal static List<PtlDefinition> LoadedDefinitions()
        {
            var definitions = new List<PtlDefinition>();
            foreach (var axis in EnumerateAxes())
                if (axis.GetType().GetProperty("LoadedDefinition")?.GetValue(axis) is PtlDefinition definition)
                    definitions.Add(definition);
            return definitions;
        }

        internal static bool AnyAxisRunning()
        {
            foreach (var axis in EnumerateAxes())
            {
                var engine = axis.GetType().GetProperty("Engine")?.GetValue(axis);
                if (engine?.GetType().GetProperty("State")?.GetValue(engine) is PtlState.Running)
                    return true;
            }
            return false;
        }

        private static IEnumerable<object> EnumerateAxes()
        {
            if ((Axes ?? throw new MissingMethodException("PR EnumerateAxes")).Invoke(null, null) is not IEnumerable axes)
                throw new InvalidOperationException("PR 未返回时间轴列表");
            return axes.Cast<object>();
        }
    }
}
