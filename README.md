# Reach_bhaptics — bHaptics Mod for Reach

Adds haptic feedback for [bHaptics](https://www.bhaptics.com) devices to the VR game **Reach** (nDreams, Steam). Built as a UE4SS Lua mod.

## Requirements

- [bHaptics Player](https://www.bhaptics.com/setup) installed
- **UE4SS v4.0.0** (v3.0.1 does not support the game's Unreal Engine version)

---

## Installation

### Step 1 — Install UE4SS

Download **[UE4SS v4.0.0](https://github.com/UE4SS-RE/RE-UE4SS/releases/download/v4.0.0/UE4SS_v4.0.0.zip)** and extract the contents of the zip directly into your game's `Win64` folder:

```
<Steam>\steamapps\common\Atlas\Atlas\Binaries\Win64\
```

If you are unsure where the game is located, right-click it in Steam and go to "Manage" → "Browse local files". You should end up with `dwmapi.dll` and a `ue4ss` folder next to `Atlas-Win64-Shipping.exe`.

### Step 2 — Install the mod

Download **[Reach_bhaptics.zip](https://github.com/floh-bhaptics/Reach_bhaptics/releases/latest/download/Reach_bhaptics.zip)** and extract it anywhere. Then run **`Install.bat`**.

The installer will:
- Locate the game automatically in the default Steam paths, or ask you for the path
- Verify that UE4SS is installed
- Copy the mod files into `ue4ss\Mods\Reach_bhaptics\Scripts\`
- Add `Reach_bhaptics : 1` to `ue4ss\Mods\mods.txt`

If you don't want to run a batch file, you can do these steps manually.

### Step 3 — Verify

Launch the game normally. If your suit plays a short heartbeat shortly after the game starts, the mod is connected. The game hooks become active once you are in a level.

---

## Supported effects

- Directional damage (shots, explosions, everything else), death, healing, low-health heartbeat
- Explosions nearby
- Gun recoil, one- and two-handed
- Bow draw and release
- Shield: block, bash, throw, catch
- Jumping, landing, grappling, climbing, magnetic glove boost

---

## Events in the developer portal

`_L` / `_R` events play on the side of the hand that does the action. Names are lower case in the portal.

| Event | Plays when | Intensity | Direction |
|---|---|---|---|
| `heartbeat` | Mod connected; every second below 30 % health | 1.0 | – |
| `bullethit` | Shot by an enemy | 0.4 – 1.0 by damage | angle |
| `explosionhit` | Damaged by an explosion | 0.4 – 1.0 by damage | angle |
| `impact` | Any other damage (melee, falling) | 0.4 – 1.0 by damage | angle if known |
| `explosionnearby` | Explosion within 25 m | 1.0 – 0.3 by distance | – |
| `death` | Player dies | 1.0 | – |
| `heal` | Injector used | 1.0 | – |
| `recoilarm_l`, `recoilarm_r` | Gun fired | 0.7 handgun, 1.0 shotgun / launcher, × 0.6 supporting hand | – |
| `recoilvest_l`, `recoilvest_r` | Gun fired (together with `recoilarm`) | same | – |
| `bowdraw_l`, `bowdraw_r` | Every 10 % of bow draw, hand on the string | 0.2 – 1.0 by draw | – |
| `bowrelease_l`, `bowrelease_r` | Arrow shot, hand on the bow | 0.4 – 1.0 by draw | – |
| `shieldblock_l`, `shieldblock_r` | Held shield is hit | 1.0 | – |
| `shieldbash_l`, `shieldbash_r` | Shield bash | 1.0 | – |
| `shieldthrow_l`, `shieldthrow_r` | Shield thrown | 1.0 | – |
| `shieldcatch_l`, `shieldcatch_r` | Shield caught, or equipped | 1.0 caught, 0.5 equipped | – |
| `grapple_l`, `grapple_r` | Grapple fired | 1.0 | – |
| `climbgrab_l`, `climbgrab_r` | Hand grabs a climbable surface | 1.0 | – |
| `jump` | Jump | 1.0 | – |
| `land` | Landing faster than 250 cm/s | 0.3 – 1.0 by speed | – |
| `propel` | Boost from the magnetic gloves | 1.0 | – |

Directional patterns should be drawn on the **front** of the vest; the mod rotates them.

---

## Troubleshooting

**No haptic feedback at all**
- Make sure the bHaptics Player is installed and your devices show up in it.
- Check `Win64\ue4ss\UE4SS.log` for lines starting with `[Reach_bhaptics]`. Setting `DEBUG = true` at the top of `main.lua` logs every effect.

**Heartbeat on startup does not play**
- Make sure `Reach_bhaptics : 1` is in `Win64\ue4ss\Mods\mods.txt` — re-running `Install.bat` adds it.

**The game crashes**
- Set the sample mods that come with UE4SS (everything except `Reach_bhaptics` and `Keybinds`) to `0` in `mods.txt`.

**Turning the mod off**
- Rename `Win64\dwmapi.dll` to `dwmapi.dll.off` to disable UE4SS completely, or set `Reach_bhaptics : 0` in `mods.txt`.

---

## Building

Open `Reach_bhaptics.sln` in Visual Studio and build the `Deploy|x64` configuration. This runs `build\deploy.ps1`, which
- copies `scripts\main.lua` and the DLLs into the game's `ue4ss\Mods\Reach_bhaptics\Scripts\` folder (path set in `GameWin64` in the `.vcxproj`)
- adds the mod to `mods.txt` if needed
- creates `release\Reach_bhaptics.zip`

---

## Credits

- **HarlockBcn** — [ReachTweaks](https://github.com/HarlockBcn/reach-vr-tweaks) (MIT license): the damage, gun and bow hooks and a lot of documentation about the game's internals
- Built with [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) and the [bHaptics SDK](https://www.bhaptics.com/develop).
