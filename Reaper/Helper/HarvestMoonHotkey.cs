using Dalamud.Game.ClientState.Objects.Types;
using ECommons.DalamudServices;
using PromeRotation.Core;
using PromeRotation.Data;
using PromeRotation.Extensions;
using PromeRotation.Helpers;
using PromeRotation.TargetSelector;
using PromeRotation.UI.HotKey;
using PromeRotation.Updaters;

namespace Reaper.PR;

internal sealed class HarvestMoonHotkey : IHotkeyLogic
{
    private const uint HarvestMoonActionId = 24388u;
    private const uint HarvestMoonReadyStatusId = 2594u;
    private const long RequestTimeoutMs = 5000;
    private const long RetryIntervalMs = 100;
    private static long requestDeadline;
    private static long nextAttemptAt;
    private static long nextRequestAt;
    private static bool requestedInCombat;

    public bool IsActive() => requestDeadline != 0;

    public void OnClick()
    {
        var now = Environment.TickCount64;
        if (requestDeadline != 0 || now < nextRequestAt) return;

        var me = Core.Me;
        if (me == null || ((IGameObject)me).IsDead) return;

        // Timeline calls construct a new hotkey instance. Keep one shared,
        // bounded request so an early call can survive the target's return.
        requestDeadline = now + RequestTimeoutMs;
        requestedInCombat = GameData.IsInCombat();
        Update();
    }

    internal static void Update()
    {
        if (requestDeadline == 0) return;

        var now = Environment.TickCount64;
        var me = Core.Me;
        var inCombat = GameData.IsInCombat();
        if (me == null || ((IGameObject)me).IsDead || now >= requestDeadline
            || (requestedInCombat && !inCombat))
        {
            Reset();
            return;
        }

        requestedInCombat |= inCombat;
        if (now < nextAttemptAt) return;
        nextAttemptAt = now + RetryIntervalMs;

        if (!me.HasStatus(HarvestMoonReadyStatusId)
            || !ActionHelper.TryGetActionRange(HarvestMoonActionId, out var actionRange))
            return;

        IBattleChara? nearestTarget = null;
        var nearestDistance = float.MaxValue;
        foreach (var obj in Svc.Objects)
        {
            if (obj is not IBattleChara candidate || !TargetSelectorHelper.IsValidHostileTarget(candidate))
                continue;

            var distance = TargetSelectorHelper.GetTargetDistance(me, candidate);
            if (distance > actionRange || distance >= nearestDistance)
                continue;

            nearestTarget = candidate;
            nearestDistance = distance;
        }

        if (nearestTarget == null) return;

        if (!ActionUpdaterRouter.TryEnqueueForcedAction(new PAction(HarvestMoonActionId, ActionType.Gcd, ActionTargetType.Target)
        {
            NetworkTid = nearestTarget.EntityId,
            RequiresVerification = true
        })) return;

        requestDeadline = 0;
        nextAttemptAt = 0;
        requestedInCombat = false;
        // Avoid stacking another forced GCD while the ready status is still
        // visible and PR is waiting to execute/confirm the accepted action.
        nextRequestAt = now + RequestTimeoutMs;
        Core.SetTarget(nearestTarget);
    }

    internal static void Reset()
    {
        requestDeadline = 0;
        nextAttemptAt = 0;
        nextRequestAt = 0;
        requestedInCombat = false;
    }
}
