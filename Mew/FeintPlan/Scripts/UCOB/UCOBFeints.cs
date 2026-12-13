using Mew.FeintPlan.Events;

namespace Mew.FeintPlan.Scripts.UCOB;

// AE UCOB-Monk: nodes 57-65. P1 has no Feint actions in the source.
[FeintNode("第一次台词#1", "台词 6492/6493 后 2 秒", "P2", Order = 1)]
public sealed class P2FirstYellFeint : IFeintNode
{
    public bool ShouldTrigger(uint nodeId, uint serialId, int currTimeInMs, IMewFeintEvent? context)
    {
        if (context is NpcYellCondParams { YellId: 6492 or 6493 })
            FeintHelper.SetDelayOnce(nodeId, 2_000);
        return UCOBData.Ready(nodeId);
    }
}

[FeintNode("第二次台词#1", "台词 6494/6495 后 2 秒", "P2", Order = 2)]
public sealed class P2SecondYellFeint : IFeintNode
{
    public bool ShouldTrigger(uint nodeId, uint serialId, int currTimeInMs, IMewFeintEvent? context)
    {
        if (context is NpcYellCondParams { YellId: 6494 or 6495 })
            FeintHelper.SetDelayOnce(nodeId, 2_000);
        return UCOBData.Ready(nodeId);
    }
}

// AE nodes 139-145: effect 9943 + 2s, then 90s after the first Feint.
[FeintNode("风暴之翼后牵制#1", "风暴之翼判定 9943 后 2 秒", "P3", Order = 1)]
[FeintNode("风暴之翼后牵制#2", "上一次牵制提交后 90 秒", "P3", Order = 2)]
public sealed class P3D1Feints : IFeintNode
{
    public bool ShouldTrigger(uint nodeId, uint serialId, int currTimeInMs, IMewFeintEvent? context)
    {
        if (serialId == 2)
            return UCOBData.AfterPrevious(nodeId, "P3:风暴之翼后牵制#1", 90_000);
        if (context is ReceviceAbilityEffectCondParams { ActionId: 9943 })
            FeintHelper.SetDelayOnce(nodeId, 2_000);
        return UCOBData.Ready(nodeId);
    }
}

// AE nodes 146-152: Blackfire -> Gigaflare, then Fellruin -> Gigaflare.
[FeintNode("三重奏后十亿核爆#1", "黑炎三重奏读条 9955 后，等待十亿核爆读条 9942", "P3", Order = 3)]
[FeintNode("三重奏后十亿核爆#2", "连击三重奏读条 9958 后，等待十亿核爆读条 9942", "P3", Order = 4)]
public sealed class P3D2Feints : IFeintNode
{
    private readonly HashSet<uint> armed = new();

    public bool ShouldTrigger(uint nodeId, uint serialId, int currTimeInMs, IMewFeintEvent? context)
    {
        if (context is EnemyCastSpellCondParams cast)
        {
            if (cast.SpellId == (serialId == 1 ? 9955u : 9958u)) armed.Add(serialId);
            else if (cast.SpellId == 9942 && armed.Contains(serialId))
                FeintHelper.SetDelayOnce(nodeId, 0);
        }
        return UCOBData.Ready(nodeId);
    }
}

// AE nodes 191-196: first matching Nael quote, then another Feint after 90s.
[FeintNode("奈尔台词·D1#1", "台词 6504–6507 时牵制奈尔（8161）", "P4", UCOBData.NaelBaseId, Order = 1)]
[FeintNode("奈尔台词·D1#2", "上一次牵制提交后 90 秒，再牵制奈尔（8161）", "P4", UCOBData.NaelBaseId, Order = 2)]
public sealed class P4D1Feints : IFeintNode
{
    public bool ShouldTrigger(uint nodeId, uint serialId, int currTimeInMs, IMewFeintEvent? context)
    {
        if (serialId == 2)
            return UCOBData.AfterPrevious(nodeId, "P4:奈尔台词·D1#1", 90_000, UCOBData.NaelBaseId);
        if (context is NpcYellCondParams { YellId: >= 6504 and <= 6507 })
            FeintHelper.SetDelayOnce(nodeId, 0);
        return UCOBData.Ready(nodeId, UCOBData.NaelBaseId);
    }
}

// AE nodes 197-200: wait for two matching quotes, then target Nael.
[FeintNode("奈尔台词·D2#1", "第二次台词 6504–6507 时牵制奈尔（8161）", "P4", UCOBData.NaelBaseId, Order = 3)]
public sealed class P4D2Feint : IFeintNode
{
    private int yellCount;

    public bool ShouldTrigger(uint nodeId, uint serialId, int currTimeInMs, IMewFeintEvent? context)
    {
        if (context is NpcYellCondParams { YellId: >= 6504 and <= 6507 } && ++yellCount == 2)
            FeintHelper.SetDelayOnce(nodeId, 0);
        return UCOBData.Ready(nodeId, UCOBData.NaelBaseId);
    }
}

// AE nodes 219-225: targetable Golden Bahamut, then two 90-second repeats.
[FeintNode("金巴·D1#1", "至尊巴哈姆特（8168）可选中时牵制", "P5", UCOBData.GoldenBahamutBaseId, Order = 1)]
[FeintNode("金巴·D1#2", "上一次牵制提交后 90 秒", "P5", UCOBData.GoldenBahamutBaseId, Order = 2)]
[FeintNode("金巴·D1#3", "上一次牵制提交后 90 秒", "P5", UCOBData.GoldenBahamutBaseId, Order = 3)]
public sealed class P5D1Feints : IFeintNode
{
    public bool ShouldTrigger(uint nodeId, uint serialId, int currTimeInMs, IMewFeintEvent? context)
    {
        if (serialId > 1)
            return UCOBData.AfterPrevious(nodeId, $"P5:金巴·D1#{serialId - 1}", 90_000, UCOBData.GoldenBahamutBaseId);
        if (context is UnitTargetableCondParams { BaseId: UCOBData.GoldenBahamutBaseId, IsTargetable: true })
            FeintHelper.SetDelayOnce(nodeId, 0);
        return UCOBData.Ready(nodeId, UCOBData.GoldenBahamutBaseId);
    }
}

// AE nodes 226-232: two Akh Morn casts, next auto-attack effect, then +90s.
[FeintNode("金巴·D2#1", "第二次死亡轮回读条 9962 后，等待平 A 判定 9936", "P5", UCOBData.GoldenBahamutBaseId, Order = 4)]
[FeintNode("金巴·D2#2", "上一次牵制提交后 90 秒", "P5", UCOBData.GoldenBahamutBaseId, Order = 5)]
public sealed class P5D2Feints : IFeintNode
{
    private int akhMornCount;

    public bool ShouldTrigger(uint nodeId, uint serialId, int currTimeInMs, IMewFeintEvent? context)
    {
        if (serialId == 2)
            return UCOBData.AfterPrevious(nodeId, "P5:金巴·D2#1", 90_000, UCOBData.GoldenBahamutBaseId);
        if (context is EnemyCastSpellCondParams { SpellId: 9962 }) akhMornCount++;
        if (akhMornCount >= 2 && context is ReceviceAbilityEffectCondParams { ActionId: 9936 })
            FeintHelper.SetDelayOnce(nodeId, 0);
        return UCOBData.Ready(nodeId, UCOBData.GoldenBahamutBaseId);
    }
}
