$ErrorActionPreference = 'Stop'
$source = Get-Content -LiteralPath (Join-Path $PSScriptRoot '../Reaper/Helper/HarvestMoonHotkey.cs') -Raw -Encoding UTF8
# Compile the actual hotkey against an isolated host. Exercise targets becoming
# available after the timeline callback, queue rejection and request cleanup.
$source = $source.Replace('namespace Reaper.PR;', 'namespace Reaper.PR {') + "`n}"
$fixture = @'
namespace Dalamud.Game.ClientState.Objects.Types
{
    public interface IGameObject { bool IsDead { get; } }
    public sealed class IBattleChara : IGameObject
    {
        public bool IsDead { get; set; }
        public bool Targetable = true, Hostile = true, Ready = true;
        public float Distance;
        public uint EntityId;
        public bool HasStatus(uint id) => id == 2594 && Ready;
    }
}
namespace ECommons.DalamudServices
{
    public static class Svc { public static readonly System.Collections.Generic.List<object> Objects = new(); }
}
namespace PromeRotation.Extensions { public static class Placeholder { } }
namespace PromeRotation.Core
{
    public static class Core
    {
        public static Dalamud.Game.ClientState.Objects.Types.IBattleChara? Me, Target;
        public static void SetTarget(Dalamud.Game.ClientState.Objects.Types.IBattleChara target) => Target = target;
    }
    public static class GameData
    {
        public static bool InCombat;
        public static bool IsInCombat() => InCombat;
    }
}
namespace PromeRotation.Helpers
{
    public static class ActionHelper
    {
        public static bool RangeAvailable;
        public static bool TryGetActionRange(uint id, out float range) { range = 25; return RangeAvailable; }
    }
}
namespace PromeRotation.Data
{
    public enum ActionType { Gcd }
    public enum ActionTargetType { Target }
    public sealed class PAction(uint id, ActionType type, ActionTargetType target)
    {
        public readonly uint ActionId = id;
        public readonly ActionType Type = type;
        public readonly ActionTargetType Target = target;
        public uint NetworkTid { get; set; }
        public bool RequiresVerification { get; set; }
    }
}
namespace PromeRotation.TargetSelector
{
    using Dalamud.Game.ClientState.Objects.Types;
    public static class TargetSelectorHelper
    {
        public static bool IsValidHostileTarget(IBattleChara target) => target.Targetable && !target.IsDead && target.Hostile;
        public static float GetTargetDistance(IGameObject source, IGameObject target) => ((IBattleChara)target).Distance;
    }
}
namespace PromeRotation.UI.HotKey { public interface IHotkeyLogic { bool IsActive(); void OnClick(); } }
namespace PromeRotation.Updaters
{
    public static class ActionUpdaterRouter
    {
        public static bool Accept;
        public static int Attempts;
        public static readonly System.Collections.Generic.List<PromeRotation.Data.PAction> Accepted = new();
        public static bool TryEnqueueForcedAction(PromeRotation.Data.PAction action)
        {
            Attempts++;
            if (!Accept) return false;
            Accepted.Add(action);
            return true;
        }
    }
}
namespace Reaper.PR
{
    using System;
    using System.Reflection;
    using ECommons.DalamudServices;
    using PromeRotation.Core;
    using PromeRotation.Helpers;
    using PromeRotation.Updaters;
    using Dalamud.Game.ClientState.Objects.Types;

    public static class HarvestMoonChecks
    {
        private static int count;
        private static readonly HarvestMoonHotkey hotkey = new();
        private static FieldInfo Field(string name) => typeof(HarvestMoonHotkey).GetField(name, BindingFlags.NonPublic | BindingFlags.Static)!;
        private static void Assert(bool condition, string message)
        {
            if (!condition) throw new Exception(message);
            count++;
        }
        private static void Reset()
        {
            HarvestMoonHotkey.Reset();
            Core.Me = new(); Core.Target = null;
            GameData.InCombat = true;
            Svc.Objects.Clear();
            ActionHelper.RangeAvailable = true;
            ActionUpdaterRouter.Accept = true;
            ActionUpdaterRouter.Attempts = 0;
            ActionUpdaterRouter.Accepted.Clear();
        }
        private static IBattleChara Enemy(uint id, float distance = 10)
        {
            var target = new IBattleChara { EntityId = id, Distance = distance };
            Svc.Objects.Add(target);
            return target;
        }
        private static void Tick()
        {
            // Advance only the retry gate; no real sleeping/game input.
            Field("nextAttemptAt").SetValue(null, 0L);
            HarvestMoonHotkey.Update();
        }
        public static int Run()
        {
            Reset();
            var returning = Enemy(101); returning.Targetable = false;
            hotkey.OnClick();
            Assert(hotkey.IsActive() && ActionUpdaterRouter.Attempts == 0, "Early timeline callback must wait for a target");
            var deadline = (long)Field("requestDeadline").GetValue(null)!;
            for (var i = 0; i < 10; i++) new HarvestMoonHotkey().OnClick();
            Assert((long)Field("requestDeadline").GetValue(null)! == deadline, "Rebuilt hotkeys must share one request without extending its deadline");
            returning.Targetable = true;
            Tick();
            Assert(!hotkey.IsActive() && ActionUpdaterRouter.Accepted.Count == 1, "Returning target must complete the pending request");
            Assert(Core.Target == returning, "No prior selection must be required to select the returning target");
            var action = ActionUpdaterRouter.Accepted[0];
            Assert(action.ActionId == 24388 && action.NetworkTid == returning.EntityId && action.RequiresVerification,
                "Accepted Harvest Moon must lock the selected target and require verification");
            for (var i = 0; i < 10; i++) { new HarvestMoonHotkey().OnClick(); Tick(); }
            Assert(ActionUpdaterRouter.Accepted.Count == 1, "Repeated callbacks after acceptance must not stack forced GCDs");

            Reset();
            Core.Target = Enemy(201, 20);
            Enemy(202, 1).Targetable = false;
            Enemy(203, 2).IsDead = true;
            Enemy(204, 3).Hostile = false;
            Enemy(205, 26);
            Svc.Objects.Add(new object());
            var nearest = Enemy(206, 4);
            hotkey.OnClick();
            Assert(Core.Target == nearest && ActionUpdaterRouter.Accepted[0].NetworkTid == nearest.EntityId,
                "Choose the nearest legal enemy rather than current, untargetable, dead, friendly or out-of-range objects");

            Reset(); Enemy(301, 30); hotkey.OnClick();
            Assert(hotkey.IsActive(), "Out-of-range targets must keep the request pending");
            var enteringRange = Enemy(302, 25); Tick();
            Assert(Core.Target == enteringRange, "A target entering range must be selected on retry");

            Reset(); var waitingStatus = Enemy(401); Core.Me!.Ready = false; hotkey.OnClick();
            Assert(hotkey.IsActive() && ActionUpdaterRouter.Attempts == 0, "A late ready-status update must not discard the request");
            Core.Me.Ready = true; Tick();
            Assert(Core.Target == waitingStatus && ActionUpdaterRouter.Accepted.Count == 1, "Submit when the ready status arrives");

            Reset(); Enemy(501); ActionHelper.RangeAvailable = false; hotkey.OnClick();
            Assert(hotkey.IsActive() && ActionUpdaterRouter.Attempts == 0, "Temporarily unavailable range must remain retryable");
            ActionHelper.RangeAvailable = true; Tick();
            Assert(ActionUpdaterRouter.Accepted.Count == 1, "Retry when action range becomes available");

            Reset(); var first = Enemy(601, 4); var second = Enemy(602, 8);
            ActionUpdaterRouter.Accept = false; hotkey.OnClick();
            Assert(hotkey.IsActive() && Core.Target == null && ActionUpdaterRouter.Accepted.Count == 0,
                "Rejected queue submission must not finish the request or change selection");
            // Keep this deterministic even if compilation/debugging pauses a test.
            Field("nextAttemptAt").SetValue(null, Environment.TickCount64 + 1000);
            HarvestMoonHotkey.Update();
            Assert(ActionUpdaterRouter.Attempts == 1, "Update polling must respect the retry interval");
            second.Distance = 2; ActionUpdaterRouter.Accept = true; Tick();
            Assert(Core.Target == second && ActionUpdaterRouter.Accepted[0].NetworkTid == second.EntityId,
                "Every retry must find the nearest currently valid target again");

            Reset(); hotkey.OnClick();
            Field("requestDeadline").SetValue(null, Environment.TickCount64 - 1);
            Enemy(701); Tick();
            Assert(!hotkey.IsActive() && ActionUpdaterRouter.Attempts == 0, "Expired requests must not fire when a target appears later");
            hotkey.OnClick();
            Assert(ActionUpdaterRouter.Accepted.Count == 1, "A timed-out request must allow a later intentional request");

            Reset(); hotkey.OnClick(); Core.Me!.IsDead = true; Tick();
            Assert(!hotkey.IsActive(), "Death must clear pending requests");
            Core.Me.IsDead = false; Enemy(801); Tick();
            Assert(ActionUpdaterRouter.Attempts == 0, "Revival must not revive an old request");

            Reset(); hotkey.OnClick(); Core.Me = null; Tick();
            Assert(!hotkey.IsActive(), "Losing the local player must clear pending requests");
            Core.Me = new(); Enemy(901); Tick();
            Assert(ActionUpdaterRouter.Attempts == 0, "Login must not revive an old request");

            Reset(); hotkey.OnClick(); GameData.InCombat = false; Enemy(1001); Tick();
            Assert(!hotkey.IsActive() && ActionUpdaterRouter.Attempts == 0, "Combat end must cancel before trying newly visible targets");
            hotkey.OnClick();
            Assert(ActionUpdaterRouter.Accepted.Count == 1, "An intentional out-of-combat hotkey must still work");

            Reset(); hotkey.OnClick(); HarvestMoonHotkey.Reset(); Enemy(1101); Tick();
            Assert(ActionUpdaterRouter.Attempts == 0, "Lifecycle reset must cancel pending work");
            hotkey.OnClick();
            Assert(ActionUpdaterRouter.Accepted.Count == 1, "Lifecycle reset must allow a fresh request");
            HarvestMoonHotkey.Reset(); hotkey.OnClick();
            Assert(ActionUpdaterRouter.Accepted.Count == 2, "Lifecycle reset must also clear submission debounce");

            Reset(); Core.Me!.IsDead = true; hotkey.OnClick();
            Assert(!hotkey.IsActive(), "Dead players cannot create requests");
            Core.Me = null; hotkey.OnClick();
            Assert(!hotkey.IsActive(), "Missing players cannot create requests");
            return count;
        }
    }
}
'@
Add-Type -TypeDefinition ("#nullable enable`nusing System;`n" + $source + "`n" + $fixture)
$count = [Reaper.PR.HarvestMoonChecks]::Run()
Write-Output "Verified $count Harvest Moon target-return, retry, deduplication and cleanup checks."
