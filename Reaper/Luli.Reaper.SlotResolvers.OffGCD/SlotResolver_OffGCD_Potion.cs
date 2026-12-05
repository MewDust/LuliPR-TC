using System;
using System.Collections.Generic;
using System.IO;
using System.Text.Json;
using Dalamud.Game.ClientState.Objects.Types;
using Dalamud.Bindings.ImGui;
using ECommons.DalamudServices;
using PromeRotation.Core;
using PromeRotation.Data;
using PromeRotation.Extensions;
using PromeRotation.Helpers;
using PromeRotation.Managers;
using PromeRotation.PureTimeline;
using PromeRotation.Resolvers;
using PromeRotation.Rotation;
using PromeRotation.Timeline;
using PromeRotation.Updaters;
using PromeRotation.UI.HotKey;

namespace Reaper.PR;

public sealed class PotionOgcd : Ogcd
{
    public override CheckResult Check()
    {
        if (!R.Qt("爆发药") || !R.Weave) return No;
        var potion = GameData.GetBestPotionId();
        if (potion == 0) return No;
        var potionType = ReaperRotation.PotionType;
        if (potionType == 2
            ? !Is2814PotionReady(potion)
            : ActionHelper.IsItemOnCooldown(potion)) return No;
        var cd = R.Cd(R.ArcaneCircle);
        var battleTime = EngageManager.GetBattleTime();
        if (potionType == 2 && battleTime <= 110f) return No;
        if (potionType == 0)
        {
            if (cd is > 2.5f and < 5 && !R.Qt("三附体")) return Ok;
            if (cd is > 7.5f and < 10 && R.Qt("三附体")) return Ok;
        }
        else if (potionType == 1)
        {
            if (cd is > 2.5f and < 5 || JobGaugeHelper.RPR.魂衣值 >= 50) return Ok;
        }
        else if (cd is > 2.5f and < 5 && !R.Qt("三附体")) return Ok;
        else if (cd is > 7.5f and < 10 && R.Qt("三附体")) return Ok;
        return No;
    }

    private static unsafe bool Is2814PotionReady(uint potionId)
    {
        var manager = FFXIVClientStructs.FFXIV.Client.Game.ActionManager.Instance();
        if (manager == null) return false;

        // AE checks the configured raw item ID, not the HQ use-action ID.
        var rawId = potionId >= 1_000_000u ? potionId - 1_000_000u : potionId;
        var itemType = FFXIVClientStructs.FFXIV.Client.Game.ActionType.Item;
        var elapsed = manager->GetRecastTimeElapsed(itemType, rawId);
        // Match AE's GetItemCoolDown: an inactive timer is ready; otherwise
        // require an exactly zero TimeSpan instead of PR's 100 ms tolerance.
        return elapsed == 0f
            || TimeSpan.FromSeconds(manager->GetRecastTime(itemType, rawId))
                == TimeSpan.FromSeconds(elapsed);
    }

    public override PAction GetAction() => new(GameData.GetBestPotionId(), ActionType.Item, ActionTargetType.Self) { RequiresVerification = true };
}
