$ErrorActionPreference = 'Stop'
$runtime = Get-Content -LiteralPath (Join-Path $PSScriptRoot '../Reaper/Helper/SpecialEnshroudRuntime.cs') -Raw -Encoding UTF8
$resolver = Get-Content -LiteralPath (Join-Path $PSScriptRoot '../Reaper/Luli.Reaper.SlotResolvers.GCD/SlotResolver_GCD_Enshroud.cs') -Raw -Encoding UTF8
$rotation = Get-Content -LiteralPath (Join-Path $PSScriptRoot '../Reaper/ReaperRotation.cs') -Raw -Encoding UTF8
$nextGcd = [regex]::Match($rotation, '(?s)public PAction\? NextGcd\(\).*?(?=\r?\n    public PAction\? NextOffGcd)').Value
if (-not $nextGcd) { throw 'Cannot locate actual Reaper NextGcd entry point' }
$runtime = $runtime.Replace('namespace Reaper.PR;', 'namespace Reaper.PR {') + "`n}"
# Keep the actual resolver body; its imports belong to the same namespace below.
$resolver = $resolver.Substring($resolver.IndexOf('public sealed class EnshroudGcd'))
$fixture = @'
namespace Dalamud.Game.ClientState.Objects.Types
{
    public interface IGameObject { bool IsDead { get; } }
    public sealed class IBattleChara : IGameObject
    {
        public bool IsDead { get; set; }
        public bool IsCasting, IsTargetable = true;
        public uint EntityId = 1, CurrentHp = 100;
        public byte Level = 100;
        public nint Address = 1;
    }
}
namespace LuliPR.Common
{
    public sealed class ReaperSettings
    {
        public bool SpecialEnshroudCommunioEnabled;
        public int SpecialEnshroudCommunioLayer = 1;
    }
    public static class AcrSettingsStore
    {
        public sealed class Settings { public ReaperSettings Reaper = new(); }
        public static Settings Current = new();
        public static void Save() { }
    }
}
namespace PromeRotation.Core
{
    public static class Core { public static Dalamud.Game.ClientState.Objects.Types.IBattleChara? Me = new() { EntityId = 100 }; }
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
namespace PromeRotation.Helpers
{
    public static class ActionHelper
    {
        public static bool Unlocked = true;
        public static bool IsUnlocked(uint id) => Unlocked;
        public static bool TryGetActionRange(uint id, out float range) { range = 25f; return true; }
    }
    public static class JobGaugeHelper
    {
        public sealed class Gauge { public int 夜游魂 = 1; }
        public static Gauge RPR = new();
    }
}
namespace PromeRotation.TargetSelector
{
    public static class TargetSelectorHelper
    {
        public static float TargetDistance = 24f;
        public static float GetTargetDistance(Dalamud.Game.ClientState.Objects.Types.IGameObject source,
            Dalamud.Game.ClientState.Objects.Types.IGameObject target) => TargetDistance;
    }
}
namespace PromeRotation.Managers { public static class MoveManager { public static bool IsLocalPlayerMoving; } }
namespace PromeRotation.UI.HotKey { public interface IHotkeyLogic { bool IsActive(); void OnClick(); } }
namespace PromeRotation.Updaters
{
    public static class ActionUpdaterRouter
    {
        public static readonly System.Collections.Generic.List<PromeRotation.Data.PAction> Queued = new();
        public static bool TryEnqueueForcedAction(PromeRotation.Data.PAction action) { Queued.Add(action); return true; }
    }
}
namespace FFXIVClientStructs.FFXIV.Client.Game.Object { public struct GameObject { } }
namespace FFXIVClientStructs.FFXIV.Client.Game
{
    public enum ActionType { Action }
    public unsafe struct ActionManager
    {
        public static bool LineOfSightBlocked;
        private static readonly ActionManager* manager = (ActionManager*)System.Runtime.InteropServices.NativeMemory.AllocZeroed((nuint)sizeof(ActionManager));
        public static ActionManager* Instance() => manager;
        public static bool CanUseActionOnTarget(uint id, Object.GameObject* target) => true;
        public int GetActionStatus(ActionType type, uint id, uint target, bool checkRecastActive, bool checkCastingActive) => 0;
        public static int GetActionInRangeOrLoS(uint id, Object.GameObject* source, Object.GameObject* target) => LineOfSightBlocked ? 566 : 0;
    }
}
namespace Reaper.PR
{
    public readonly record struct CheckResult(bool Success);
    public abstract class Gcd
    {
        protected static CheckResult Ok => new(true);
        protected static CheckResult No => new(false);
        public abstract CheckResult Check();
        public abstract PAction GetAction();
    }
    public static class R
    {
        public const uint Communio = 24398, HarvestMoon = 24388, VoidReaping = 24395, CrossReaping = 24396, ShadowOfDeath = 24378, ArcaneCircle = 24405;
        public static readonly System.Collections.Generic.HashSet<uint> Statuses = new();
        public static readonly System.Collections.Generic.HashSet<string> Qts = new();
        public static Dalamud.Game.ClientState.Objects.Types.IBattleChara? Target = new();
        public static float DeathsDesignRemaining = 30f;
        public static float ArcaneCircleCooldown = 60f;
        public static bool InEnshroud => JobGaugeHelper.RPR.夜游魂 > 0;
        public static bool AttackRangeTargetable = true;
        public static bool Targetable => AttackRangeTargetable && Target?.IsTargetable == true;
        public static bool Qt(string key) => Qts.Contains(key);
        public static bool Has(uint id) => Statuses.Contains(id);
        public static bool Recently(uint id, int ms) => false;
        public static bool Near() => true;
        public static bool TargetHas(uint id, float duration) => id != 2586 || DeathsDesignRemaining >= duration;
        public static float Cd(uint id) => id == ArcaneCircle ? ArcaneCircleCooldown : 60;
        public static int GetGcdRemainingMs() => 0;
        public static PAction A(uint id) => new(id, ActionType.Gcd, ActionTargetType.Target);
    }
    public static class ShadowOfDeathBlocklist
    {
        public static bool IsBlocked(Dalamud.Game.ClientState.Objects.Types.IBattleChara? target) => false;
    }
    public sealed partial class ReaperRotation
    {
        private readonly EnshroudGcd gcd = new();
        public int NextCalls;
        private void EnforceHiddenPanels() { }
        private PAction? Next(EnshroudGcd resolver)
        {
            NextCalls++;
            return resolver.Check().Success ? resolver.GetAction() : null;
        }
    }
    public static class CommunioQtChecks
    {
        private static int count;
        private static readonly ReaperRotation rotation = new();
        private static void Assert(bool condition, string message)
        {
            if (!condition) throw new Exception(message);
            count++;
        }
        private static void Reset()
        {
            SpecialEnshroudRuntime.Reset();
            AcrSettingsStore.Current = new();
            Core.Me = new() { EntityId = 100 }; R.Target = new();
            R.Statuses.Clear(); R.Statuses.Add(2593);
            R.Qts.Clear(); R.Qts.Add("团契");
            JobGaugeHelper.RPR.夜游魂 = 1;
            R.DeathsDesignRemaining = 30f;
            R.ArcaneCircleCooldown = 60f;
            MoveManager.IsLocalPlayerMoving = false;
            ActionHelper.Unlocked = true;
            R.AttackRangeTargetable = true;
            ActionUpdaterRouter.Queued.Clear();
            FFXIVClientStructs.FFXIV.Client.Game.ActionManager.LineOfSightBlocked = false;
            PromeRotation.TargetSelector.TargetSelectorHelper.TargetDistance = 24f;
            rotation.NextCalls = 0;
        }
        public static int Run()
        {
            Reset();
            Assert(rotation.NextGcd()?.ActionId == R.Communio && rotation.NextCalls == 0,
                "At 90 or above the last stack must select only Communio before all ordinary GCD resolvers");
            R.Qts.Remove("团契");
            Assert(!SpecialEnshroudRuntime.CanUseCommunio(), "QT off must block ordinary Communio");
            Assert(rotation.NextGcd() == null && rotation.NextCalls == 0,
                "QT off must hold the last stack instead of falling through to reaping or other GCDs");
            Assert(SpecialEnshroudRuntime.GetCommunioAction() == null, "QT off must block direct automatic action creation");
            R.Qts.Add("团契");
            FFXIVClientStructs.FFXIV.Client.Game.ActionManager.LineOfSightBlocked = true;
            Assert(rotation.NextGcd()?.ActionId == R.Communio,
                "Communio must not be blocked by a line-of-sight check");
            FFXIVClientStructs.FFXIV.Client.Game.ActionManager.LineOfSightBlocked = false;
            Assert(rotation.NextGcd()?.ActionId == R.Communio, "Re-enabling QT must restore ordinary selection");

            Reset();
            R.AttackRangeTargetable = false;
            Assert(!R.Targetable && SpecialEnshroudRuntime.IsCommunioTargetInRange(),
                "Communio range validation must not use the shorter auto-attack range");
            Assert(rotation.NextGcd()?.ActionId == R.Communio,
                "At 90+, submit Communio when the target is outside auto-attack range but inside its own range");
            Assert(SpecialEnshroudRuntime.GetCommunioAction(force: true)?.ActionId == R.Communio,
                "Forced hotkey/trigger action must work outside auto-attack range when Communio can hit");

            foreach (var level in new byte[] { 90, 100 })
            {
                foreach (var status in new uint[] { 0, 2590, 2591 })
                {
                    Reset(); Core.Me!.Level = level; R.Qts.Remove("团契");
                    if (status != 0) R.Statuses.Add(status);
                    Assert(rotation.NextGcd() == null && rotation.NextCalls == 0,
                        "Last-stack protection must ignore both reaping procs at 90 and above");
                }
                Reset(); Core.Me!.Level = level; MoveManager.IsLocalPlayerMoving = true;
                Assert(rotation.NextGcd() == null && rotation.NextCalls == 0, "Movement must wait without consuming the reserved stack");
                Reset(); Core.Me!.Level = level; R.Target = null;
                Assert(rotation.NextGcd() == null && rotation.NextCalls == 0, "Missing target must wait without choosing another GCD");
                Reset(); Core.Me!.Level = level; ActionHelper.Unlocked = false;
                Assert(rotation.NextGcd() == null && rotation.NextCalls == 0, "Unavailable Communio must never fall back to reaping at the last stack");
            }
            Reset(); PromeRotation.TargetSelector.TargetSelectorHelper.TargetDistance = 26f;
            R.AttackRangeTargetable = false;
            Assert(rotation.NextGcd() == null && rotation.NextCalls == 0,
                "At level 90+, reserve the last stack and wait when the target is beyond Communio's 25 m range");
            foreach (var level in new byte[] { 80, 89 })
            {
                foreach (var qt in new bool[] { false, true })
                {
                    Reset(); Core.Me!.Level = level;
                    if (!qt) R.Qts.Remove("团契");
                    Assert(rotation.NextGcd()?.ActionId == R.VoidReaping && rotation.NextCalls == 1,
                        "Below 90, the ordinary last-stack path must still return 24395 regardless of Communio QT");
                    Assert(!SpecialEnshroudRuntime.CanUseCommunio(force: true), "Forced Communio must enforce level 90");
                    new ForcedCommunioHotkey().OnClick();
                    Assert(ActionUpdaterRouter.Queued.Count == 0, "Below 90, hotkey and timeline hotkey calls must not queue Communio");
                }
            }
            Reset(); Core.Me!.Level = 89;
            PromeRotation.TargetSelector.TargetSelectorHelper.TargetDistance = 26f;
            Assert(rotation.NextGcd()?.ActionId == R.VoidReaping && rotation.NextCalls == 1,
                "Below 90, an out-of-range Communio must fall back to ordinary reaping, not submit 24398");
            Reset(); Core.Me!.Level = 89;
            PromeRotation.TargetSelector.TargetSelectorHelper.TargetDistance = 26f;
            Assert(SpecialEnshroudRuntime.GetCommunioAction(force: true) == null,
                "Forced hotkey/trigger action must reject targets beyond 25 m");
            new ForcedCommunioHotkey().OnClick();
            Assert(ActionUpdaterRouter.Queued.Count == 0,
                "Out-of-range forced requests must not enqueue Communio");
            Reset(); Core.Me!.Level = 90; R.AttackRangeTargetable = false;
            Assert(SpecialEnshroudRuntime.GetCommunioAction(force: true)?.ActionId == R.Communio,
                "Forced Communio should depend on its 25 m range, not auto-attack range");
            Reset(); JobGaugeHelper.RPR.夜游魂 = 2; R.Qts.Remove("团契");
            Assert(rotation.NextGcd()?.ActionId == R.VoidReaping && rotation.NextCalls == 1,
                "Automatic reaping must continue above the last stack even with Communio QT off");

            Reset(); JobGaugeHelper.RPR.夜游魂 = 2; R.Qts.Add("双附体");
            R.ArcaneCircleCooldown = 4f; R.DeathsDesignRemaining = 21.5f;
            Assert(rotation.NextGcd()?.ActionId == R.VoidReaping,
                "At 21.5s of Death's Design, Enshroud must not refresh at the 21s threshold");
            R.DeathsDesignRemaining = 20.5f;
            Assert(rotation.NextGcd()?.ActionId == R.ShadowOfDeath,
                "Below 21s of Death's Design, Enshroud must refresh before spending a reaping proc");

            Reset(); JobGaugeHelper.RPR.夜游魂 = 3; R.Statuses.Add(3859);
            SpecialEnshroudRuntime.SetTimelineSettings(true, 3);
            Assert(SpecialEnshroudRuntime.CommunioOnly && SpecialEnshroudRuntime.GetCommunioAction()?.ActionId == R.Communio,
                "Special Enshroud must preserve configured layer behavior");
            R.Qts.Remove("团契");
            Assert(!SpecialEnshroudRuntime.CanUseCommunio() && SpecialEnshroudRuntime.GetCommunioAction() == null,
                "QT off must block special-layer Communio");
            Assert(SpecialEnshroudRuntime.CommunioOnly, "Disabling QT must preserve special Communio lock rather than spend extra reaping stacks");
            Assert(rotation.NextGcd() == null && rotation.NextCalls == 0, "Special-layer lock must also hold automatic GCDs with QT off");
            Assert(SpecialEnshroudRuntime.GetCommunioAction(force: true)?.ActionId == R.Communio,
                "Explicit forced requests must remain usable during special Enshroud with QT off");
            R.Qts.Add("团契");
            Assert(SpecialEnshroudRuntime.GetCommunioAction()?.ActionId == R.Communio, "Special lock must resume immediately when QT is re-enabled");

            Reset(); JobGaugeHelper.RPR.夜游魂 = 5;
            Assert(!SpecialEnshroudRuntime.CanUseCommunio(), "Ordinary selection must still wait for one stack");
            Assert(SpecialEnshroudRuntime.CanUseCommunio(force: true), "Forced selection may bypass layer choice when QT is on");
            R.Qts.Remove("团契");
            Assert(SpecialEnshroudRuntime.CanUseCommunio(force: true), "Explicit forced requests must ignore the automatic QT");
            new ForcedCommunioHotkey().OnClick();
            Assert(ActionUpdaterRouter.Queued.Count == 1 && ActionUpdaterRouter.Queued[0].ActionId == R.Communio,
                "Hotkey and timeline hotkey calls must still queue 24398 with QT off");
            new ForcedCommunioHotkey().OnClick();
            Assert(ActionUpdaterRouter.Queued.Count == 1, "Ignoring QT must preserve forced-hotkey duplicate protection");
            Reset(); Core.Me!.Level = 89; R.Qts.Remove("团契"); new ForcedCommunioHotkey().OnClick();
            Core.Me.Level = 90; new ForcedCommunioHotkey().OnClick();
            Assert(ActionUpdaterRouter.Queued.Count == 1, "Level 90 hotkey must work with QT off, without debounce from the rejected low-level call");

            foreach (var status in new uint[] { 2587, 3858, 3860 })
            {
                Reset(); R.Qts.Remove("团契"); R.Statuses.Add(status);
                Assert(!SpecialEnshroudRuntime.CanUseCommunio() && !SpecialEnshroudRuntime.CanUseCommunio(force: true),
                    "Ignoring QT for forced requests must retain existing status exclusions");
            }
            Reset(); JobGaugeHelper.RPR.夜游魂 = 0;
            Assert(!SpecialEnshroudRuntime.CanUseCommunio(force: true), "QT on must not bypass empty gauge");
            Reset(); R.Statuses.Remove(2593);
            Assert(!SpecialEnshroudRuntime.CanUseCommunio(force: true), "QT on must not bypass missing Enshroud");
            Reset(); ActionHelper.Unlocked = false;
            Assert(!SpecialEnshroudRuntime.CanUseCommunio(force: true), "QT on must not bypass locked action");
            Reset(); MoveManager.IsLocalPlayerMoving = true;
            Assert(SpecialEnshroudRuntime.GetCommunioAction() == null, "QT on must not bypass movement check");
            Reset(); Core.Me!.IsCasting = true;
            Assert(SpecialEnshroudRuntime.GetCommunioAction() == null, "QT on must not bypass casting check");
            Reset(); R.Target = null;
            Assert(SpecialEnshroudRuntime.GetCommunioAction() == null, "QT on must not bypass target check");
            return count;
        }
    }
}
'@
Add-Type -TypeDefinition ("#nullable enable`n" + $runtime + "`n" + $fixture + "`nnamespace Reaper.PR {`n" + $resolver + "`n public sealed partial class ReaperRotation {`n" + $nextGcd + "`n}}") -CompilerOptions '/unsafe'
$count = [Reaper.PR.CommunioQtChecks]::Run()
Write-Output "Verified $count Communio QT, special-layer and forced-hotkey checks."
