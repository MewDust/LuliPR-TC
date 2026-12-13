# LuliPR-TC ACR

PromeRotation Taiwan-client ACR for Reaper (RPR) and Ninja (NIN). The source is synchronized with the national-client 1.7.0 release, including UCOB D1/D2 Feint planning, timeline auto-loading and AE-compatible Reaper 2814 potion conditions, and built against the Taiwan-client SDK.

## Build

```powershell
dotnet build Luli.csproj --configuration Release
```

The project targets `net9.0-windows` and uses `PromeRotation.SDK.TC` for Dalamud API 13 and PromeRotation references.

UI images stay embedded in the DLL: transparent pet/loader frames use PNG, and opaque backgrounds use high-quality JPEG at their original resolution. Both use built-in Windows WIC codecs without a WebP extension. Verify the actual DLL's image names and decoding after changing assets:

```powershell
./tools/verify-ui-textures.ps1 -AssemblyPath bin/Release/LuliReaperPR.dll
```

## UCOB Feint planning

UCOB is the fourth ultimate encounter in Feint planning, with D1 (8 nodes) and
D2 (6 nodes) presets imported from AE UCOB-Monk. Weather gates P2–P5; quote,
cast, damage and targetable events retain the source conditions. P4 targets
Nael explicitly, and 90-second repeats start from the preceding queue submission.
P1 has no Feint in the source. Existing FRU, TOP and DMU plans are preserved.

```powershell
./tools/verify-ucob-feint-plan.ps1
```

## Reaper level 60–77 Soul Slice

With the Soul Slice QT enabled, Blood Stalk may spend Soul above 50 when Soul
Slice's remaining cooldown minus the remaining GCD is at most 2.5 seconds.
The existing weave, target, status and combo protections still apply.
At these levels, Soul Slice may enter the decision queue when the same cooldown
difference is at most 100 ms; it still requires at most 50 Soul and no pending
Soul Reaver/Executioner. The host controls actual action submission. Level 78+
continues to use the existing charge checks.
## Reaper 2814 potion timing

The `2814` mode follows the AE timing conditions: combat time must be strictly
more than 110 seconds, at least 0.6 seconds must remain on the GCD, and the item
cooldown must be zero (an inactive elapsed timer is ready). Arcane Circle's
cooldown must be strictly between 2.5 and 5 seconds normally, or 7.5 and 10 seconds
with `三附体`. Potion selection and the PR execution queue retain their host behavior.
## Reaper manual Harvest Moon

The `播魂种` hotkey submits Harvest Moon and supports the timeline's
`Reaper/HotKey` action. A request waits up to five seconds for the ready status
and the nearest living, attackable enemy within range, even without a selected
target. It retries every 100 ms and ends only when the forced queue accepts the
action or the request expires. Repeated calls share one request and do not extend
its deadline; successful submissions suppress duplicate calls for five seconds.
Pending requests clear on death, combat end, territory change or leaving the ACR.

```powershell
./tools/verify-reaper-harvest-moon-hotkey.ps1
```

## Reaper Communio range

Automatic, hotkey and timeline-forced Communio (`24398`) submissions use the
game's native cast-range check. The target must be within its 25 m range; this
check does not depend on the shorter auto-attack range.
At level 90 or above, the last Lemure Shroud remains reserved while Communio
is out of range.

```powershell
./tools/verify-reaper-communio-qt.ps1
```

## Reaper Communio QT

The `团契` QT gates automatic Communio (`24398`) in ordinary and special
Enshroud. At level 90 or above, the last Lemure Shroud is reserved for Communio:
automatic GCDs wait if the QT is off or Communio cannot currently be used. Below
level 90, ordinary Enshroud may spend the last stack on reaping. The `强制团契`
hotkey and its timeline trigger require level 90 and remain independent of this
QT. Special Enshroud's automatic Communio lock stays active while the QT is off
and resumes when it is enabled again. Existing status, target, movement and
resource checks remain.

```powershell
./tools/verify-reaper-communio-qt.ps1
```

## Ninja manual Suiton

The hotkey panel's `预备水遁` queues one Ten → Chi → Jin → Suiton group per click,
using the same priority, verification and five-second request debounce as manual
Raiton. It does not enable an automatic preparation toggle. It waits for a legal
GCD submission window and rejects requests during countdowns, fixed openers,
another mudra sequence, Kassatsu, an existing Suiton buff, or insufficient mudra
charges. Opener countdown actions remain independent.

```powershell
./tools/verify-ninja-suiton-hotkey.ps1
./tools/verify-ninja-debug.ps1
```

## Ninja delay burst

The `延后爆发` QT defaults to off and affects normal rotation decisions.
When enabled, it holds Suiton, Dokumori, Kunai's Bane,
Ten Chi Jin, Dream Within a Dream, Bunshin and Kassatsu. Raiton spends mudra only
at 1.8 charges or more, and its Fleeting Raiju proc remains usable without waiting
for a burst window. This mode enables those overflow Raiton/Raiju decisions even
if their individual QTs are off. Fixed opener/countdown sequences and manual
hotkeys keep their own behavior.

```powershell
./tools/verify-ninja-delay-burst.ps1
```

## Ninja post-ninjutsu weaving

Normal rotation decisions allow one ability after Suiton, Hyosho Ranryu or
Raiton, then wait for the next GCD. The shared confirmation deduplication stays
in place; Suiton and Hyosho no longer have a separate 2.5-second deduplication
window. The single-weave counter advances on confirmed action effects.

## Ninja automatic potion

The `爆发药` QT defaults to off. Normal oGCD decisions use Reaper's ordinary
`0612` rule with Kunai's Bane (`36958`, `介毒之术`) replacing Arcane Circle:
use a potion when its cooldown is strictly between 2.5 and 5 seconds, an item
is available and off cooldown, and at least 0.6 seconds remain on the GCD.
Automatic potions wait during mudra, Ten Chi Jin and `延后爆发`.
The rule follows the live skill/item cooldowns rather than fixed timestamps.
Fixed opener potions continue to use the separate `起手使用爆发药` setting.

```powershell
./tools/verify-ninja-delay-burst.ps1
```

## Timeline auto-loading

The timeline page's `进入对应地图自动加载时间轴` option defaults to on.
While this ACR is selected and enabled, entering a matching map (or enabling the
ACR inside it) loads the installed managed timeline for the current job into PR's
main timeline slot. Loading waits for combat, countdowns and running timelines to
finish. Existing primary/auxiliary loads of the same GUID are preserved; manually
unloading or replacing a timeline remains effective for that map visit. Deleted
timelines are skipped. A first download or restore can complete a pending match.
Leaving the map or ACR releases only the main timeline this feature loaded.
The timeline's normal anchors still determine when it starts executing.

```powershell
./tools/verify-timeline-auto-load.ps1
```

## UI diagnostics

Version `1.6.0` removes the general UI Debug and performance-analysis pages,
their drawing measurements and texture diagnostic records. Pixel-pet texture
retries, the last valid frame and the embedded static fallback remain active.
Ninja's battle Debug page remains available.

## Package

The build output is `bin/Release/LuliReaperPR.dll`. The release workflow packages the DLL, dependency manifest, and opener settings. `repo.json` advertises both RPR and NIN.

The [PromeRotation development reference manual](PromeRotation%20%E5%BC%80%E5%8F%91%E5%8F%82%E8%80%83%E6%89%8B%E5%86%8C.md) was written for the national client/API 15. TC builds use API 13; the SDK package and compile results are authoritative for TC compatibility.

The current rotation version is `1.7.0`. The Eden Reaper timeline is `1.1.0`; the Starbird Reaper timeline is `1.0.4` and marked available. Push a matching version tag or run the `Build and Release` workflow manually to publish.
