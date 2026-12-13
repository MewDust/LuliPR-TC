$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$testDir = Join-Path $repo 'obj/UcobFeintChecks'
New-Item -ItemType Directory -Path $testDir -Force | Out-Null
# Exercise production nodes, presets and timer helper with a deterministic clock.
$sources = @(
    'Mew/FeintPlan/FeintHelper.cs',
    'Mew/FeintPlan/IFeintNode.cs',
    'Mew/FeintPlan/FeintNodeAttribute.cs',
    'Mew/FeintPlan/FeintPreset.cs',
    'Mew/FeintPlan/FeintPresetNode.cs',
    'Mew/FeintPlan/FeintPresets.cs',
    'Mew/FeintPlan/Scripts/UCOB/UCOBData.cs',
    'Mew/FeintPlan/Scripts/UCOB/UCOBFeints.cs'
)
foreach ($source in $sources) {
    $text = Get-Content -LiteralPath (Join-Path $repo $source) -Raw -Encoding UTF8
    $text.Replace('Environment.TickCount64', 'TestClock.Now') |
        Set-Content -LiteralPath (Join-Path $testDir (Split-Path $source -Leaf)) -Encoding UTF8
}
$events = Get-Content -LiteralPath (Join-Path $repo 'Mew/FeintPlan/Events/MewFeintEvents.cs') -Raw -Encoding UTF8
$events | Set-Content -LiteralPath (Join-Path $testDir 'Events.cs') -Encoding UTF8
@'
<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><OutputType>Exe</OutputType><TargetFramework>net10.0</TargetFramework><ImplicitUsings>enable</ImplicitUsings><Nullable>enable</Nullable></PropertyGroup></Project>
'@ | Set-Content (Join-Path $testDir 'Checks.csproj') -Encoding UTF8
@'
using Mew.FeintPlan;
using Mew.FeintPlan.Events;
using Mew.FeintPlan.Scripts.UCOB;
using System.Reflection;

var checks = 0;
void Check(bool ok, string name) { if (!ok) throw new Exception(name); checks++; }
void Reset() { FeintHelper.Clear(); UCOBData.ResetRuntime(); TestClock.Now=0; MewFeintPlanManager.Available=true; }
bool Poll(IFeintNode node, uint serial=1, IMewFeintEvent? ev=null) => node.ShouldTrigger(serial,serial,0,ev);
EnemyCastSpellCondParams Cast(uint id) => new(id, 4);

var metadata=Assembly.GetExecutingAssembly().GetTypes()
    .SelectMany(t=>t.GetCustomAttributes<FeintNodeAttribute>()).ToArray();
var presets=FeintPresets.GetPresets(733);
Check(metadata.Length==14 && presets.Count==2, "All UCOB nodes and both roles exist");
Check(presets[0].PhaseNodes.Count==8 && presets[1].PhaseNodes.Count==6, "AE D1/D2 action counts");
foreach(var preset in presets)
foreach(var node in preset.PhaseNodes)
    Check(metadata.Count(m=>m.Phase==node.Phase && m.Name==node.Name)==1, "Preset node resolves uniquely");
Check(metadata.All(m=>m.Phase!="P1" && m.SerialId>0), "No invented P1 Feint or zero serial");
Check(metadata.Where(m=>m.Phase=="P4").All(m=>m.BaseId==8161), "P4 always targets Nael");
foreach(uint weather in new uint[]{2,3,4,5})
    Check(UCOBData.DetectPhaseEntry(new WeatherChangedCondParams(weather))==$"P{weather}", "Weather phase gate");
Check(UCOBData.DetectPhaseEntry(Cast(9942))==null, "Unrelated event cannot change phase");

foreach(var (node,yell) in new (IFeintNode,uint)[]{(new P2FirstYellFeint(),6492),(new P2FirstYellFeint(),6493),(new P2SecondYellFeint(),6494),(new P2SecondYellFeint(),6495)}) {
    Reset(); Check(!Poll(node,ev:new NpcYellCondParams(6504)),"Wrong P2 quote ignored");
    Check(!Poll(node,ev:new NpcYellCondParams(yell)),"P2 quote starts delay");
    TestClock.Now=1999; Check(!Poll(node),"P2 not before 2 seconds");
    TestClock.Now=2000; Check(Poll(node) && !Poll(node),"P2 once at 2 seconds");
}
Reset(); var d1=new P3D1Feints();
Check(!Poll(d1,ev:Cast(9943)),"P3 D1 needs effect, not cast");
Check(!Poll(d1,ev:new ReceviceAbilityEffectCondParams(9943)),"P3 D1 starts 2s delay");
TestClock.Now=2000; Check(Poll(d1),"P3 D1 first");
UCOBData.MarkFeintQueued("P3","风暴之翼后牵制#1");
TestClock.Now=91999; Check(!Poll(d1,2),"P3 repeat not early");
TestClock.Now=92000; Check(Poll(d1,2),"P3 repeat after 90s");

Reset(); var d2=new P3D2Feints();
Check(!Poll(d2,ev:Cast(9942)),"Unarmed Gigaflare ignored");
Check(!Poll(d2,ev:Cast(9955)) && Poll(d2,ev:Cast(9942)),"Blackfire then Gigaflare");
Check(!Poll(d2,2,Cast(9942)),"Second Gigaflare needs Fellruin");
Check(!Poll(d2,2,Cast(9958)) && Poll(d2,2,Cast(9942)),"Fellruin then Gigaflare");

Reset(); var p4=new P4D2Feint();
Check(!Poll(p4,ev:new NpcYellCondParams(6492)),"Other phase quote ignored");
Check(!Poll(p4,ev:new NpcYellCondParams(6504)),"P4 D2 waits for second quote");
MewFeintPlanManager.Available=false;
Check(!Poll(p4,ev:new NpcYellCondParams(6507)),"Pending quote waits for usable Nael");
MewFeintPlanManager.Available=true;
Check(Poll(p4) && MewFeintPlanManager.LastBaseId==8161,"P4 D2 uses Nael");
Reset(); Check(!Poll(new P4D2Feint()),"New pull clears quote count and timers");
Reset(); var p4d1=new P4D1Feints();
Check(Poll(p4d1,ev:new NpcYellCondParams(6505)),"P4 D1 first quote");
UCOBData.MarkFeintQueued("P4","奈尔台词·D1#1");
TestClock.Now=89999; Check(!Poll(p4d1,2),"P4 D1 repeat not early");
TestClock.Now=90000; Check(Poll(p4d1,2) && MewFeintPlanManager.LastBaseId==8161,"P4 D1 repeat targets Nael");

Reset(); var p5d1=new P5D1Feints();
Check(!Poll(p5d1,ev:new UnitTargetableCondParams(8161,true)),"Wrong target ignored");
Check(!Poll(p5d1,ev:new UnitTargetableCondParams(8168,false)),"Untargetable ignored");
Check(Poll(p5d1,ev:new UnitTargetableCondParams(8168,true)),"Golden targetable starts D1");
for(uint serial=2;serial<=3;serial++) {
    UCOBData.MarkFeintQueued("P5",$"金巴·D1#{serial-1}");
    TestClock.Now+=89999; Check(!Poll(p5d1,serial),"Golden repeat not early");
    TestClock.Now++; Check(Poll(p5d1,serial),"Golden repeat after 90s");
}
Reset(); var p5d2=new P5D2Feints();
Check(!Poll(p5d2,ev:new ReceviceAbilityEffectCondParams(9936)),"Early auto ignored");
Check(!Poll(p5d2,ev:Cast(9962)),"First Akh Morn insufficient");
Check(!Poll(p5d2,ev:new ReceviceAbilityEffectCondParams(9936)),"Auto after first Akh Morn ignored");
Check(!Poll(p5d2,ev:Cast(9962)),"Second Akh Morn still waits for auto");
Check(Poll(p5d2,ev:new ReceviceAbilityEffectCondParams(9936)),"Auto after second Akh Morn triggers");
UCOBData.MarkFeintQueued("P5","金巴·D2#1");
TestClock.Now=89999; Check(!Poll(p5d2,2),"D2 repeat not early");
TestClock.Now=90000; Check(Poll(p5d2,2),"D2 repeat after 90s");
Reset(); Check(!Poll(new P5D2Feints(),2),"New pull cannot reuse queued timer");
Console.WriteLine($"PASS: {checks} UCOB Feint checks");

namespace Dalamud.Game.ClientState.Objects.Types { public interface IGameObject {} }
namespace Mew.FeintPlan {
    internal static class TestClock { public static long Now; }
    internal static class MewFeintPlanManager {
        public static bool Available=true;
        public static uint LastBaseId;
        public static bool IsUcobFeintAvailable(uint baseId=0) { LastBaseId=baseId; return Available; }
    }
}
'@ | Set-Content (Join-Path $testDir 'Program.cs') -Encoding UTF8
dotnet run --project (Join-Path $testDir 'Checks.csproj') -c Release --nologo
if ($LASTEXITCODE -ne 0) { throw 'UCOB Feint checks failed' }
