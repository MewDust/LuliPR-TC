using PromeRotation.Data;

namespace Reaper.PR;

// Reaper 使用自己的队列与技能确认逻辑时，暂时关闭宿主的全局 Hack 开关。
// 进入 Reaper 前只保存一次，退出时恢复原值，避免切换到其他 ACR 后留下修改。
internal static class ReaperHostSettingsScope
{
    private sealed record Snapshot(
        bool IncreaseAttackRange,
        bool PreventOgcdGcdClipping,
        bool GcdWaitForNetworkPacket,
        bool OgcdWaitForNetworkPacket,
        bool GreenMoveUseGameQueue,
        bool OptimizeGcdOffset);

    private static Snapshot? saved;

    internal static void Enter()
    {
        if (saved != null) return;

        var hacks = PromeSettings.Instance.Hacks;
        saved = new Snapshot(
            hacks.IncreaseAttackRange,
            hacks.PreventOgcdGcdClipping,
            hacks.GcdWaitForNetworkPacket,
            hacks.OgcdWaitForNetworkPacket,
            hacks.GreenMoveUseGameQueue,
            hacks.OptimizeGcdOffset);

        hacks.IncreaseAttackRange = false;
        hacks.PreventOgcdGcdClipping = false;
        hacks.GcdWaitForNetworkPacket = false;
        hacks.OgcdWaitForNetworkPacket = false;
        hacks.GreenMoveUseGameQueue = false;
        hacks.OptimizeGcdOffset = false;
    }

    internal static void Exit()
    {
        var state = saved;
        saved = null;
        if (state == null) return;

        var hacks = PromeSettings.Instance.Hacks;
        hacks.IncreaseAttackRange = state.IncreaseAttackRange;
        hacks.PreventOgcdGcdClipping = state.PreventOgcdGcdClipping;
        hacks.GcdWaitForNetworkPacket = state.GcdWaitForNetworkPacket;
        hacks.OgcdWaitForNetworkPacket = state.OgcdWaitForNetworkPacket;
        hacks.GreenMoveUseGameQueue = state.GreenMoveUseGameQueue;
        hacks.OptimizeGcdOffset = state.OptimizeGcdOffset;
    }
}
