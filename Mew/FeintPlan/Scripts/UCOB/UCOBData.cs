using Mew.FeintPlan.Events;

namespace Mew.FeintPlan.Scripts.UCOB;

internal static class UCOBData
{
    public const uint TerritoryId = 733u;
    public const uint NaelBaseId = 8161u;
    public const uint GoldenBahamutBaseId = 8168u;
    private static readonly Dictionary<string, long> QueuedAt = new(StringComparer.Ordinal);

    public static string? DetectPhaseEntry(IMewFeintEvent? context)
        => context is WeatherChangedCondParams { NewWeatherId: >= 2 and <= 5 } weather
            ? $"P{weather.NewWeatherId}" : null;

    public static void ResetRuntime() => QueuedAt.Clear();

    public static void MarkFeintQueued(string phase, string name)
        => QueuedAt[$"{phase}:{name}"] = Environment.TickCount64;

    public static bool AfterPrevious(uint nodeId, string previous, int delayMs, uint baseId = 0)
    {
        if (QueuedAt.TryGetValue(previous, out var queuedAt))
            FeintHelper.SetDelayOnce(nodeId,
                (int)Math.Max(0L, queuedAt + delayMs - Environment.TickCount64));
        return Ready(nodeId, baseId);
    }

    public static bool Ready(uint nodeId, uint baseId = 0)
        => FeintHelper.IsReady(nodeId, () => MewFeintPlanManager.IsUcobFeintAvailable(baseId));
}
