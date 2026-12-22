# Reach_bhaptics: events and building

Information for developers. To install the mod, see [README.md](README.md).

## Events in the developer portal

`_L` / `_R` events play on the side of the hand that does the action. Names are lower case in the portal.

| Event | Plays when | Intensity | Direction |
|---|---|---|---|
| `heartbeat` | Mod connected; below 30 % health, every 2 s at first, every second near death | 1.0 | – |
| `bullethit` | Shot by an enemy | 0.4 – 1.0 by damage | angle |
| `explosionhit` | Damaged by an explosion, if the game reports it as radial damage | 0.4 – 1.0 by damage | angle |
| `impact` | Any other damage (melee, falling, most boss attacks) | 0.4 – 1.0 by damage | angle if known |
| `explosionnearby` | Explosion within 25 m | 1.0 – 0.3 by distance | – |
| `death` | Player dies | 1.0 | – |
| `heal` | Injector used | 1.0 | – |
| `recoil_l`, `recoil_r` | Gun fired | 0.7 handgun, 1.0 shotgun / launcher, × 0.6 supporting hand | – |
| `bowdraw_l`, `bowdraw_r` | Every 10 % of bow draw, hand on the string | 0.2 – 1.0 by draw | – |
| `bowhold_l`, `bowhold_r` | Every 200 ms while the drawn string is held, hand on the bow | 0.2 – 1.0 by draw | – |
| `bowrelease_l`, `bowrelease_r` | Arrow shot, hand on the bow | 0.4 – 1.0 by draw | – |
| `bowunholster_l`, `bowunholster_r` | Bow taken from the back, hand on the bow | 1.0 | – |
| `bowholster_l`, `bowholster_r` | Bow let go, flies to the back | 1.0 | – |
| `arrowswitch_l`, `arrowswitch_r` | Other arrow type selected, hand that isn't holding the bow | 1.0 | – |
| `shieldblock_l`, `shieldblock_r` | Held shield is hit | 1.0 | – |
| `shieldbash_l`, `shieldbash_r` | Shield bash | 1.0 | – |
| `shieldthrow_l`, `shieldthrow_r` | Shield thrown | 1.0 | – |
| `shieldcatch_l`, `shieldcatch_r` | Shield caught, or equipped | 1.0 caught or returned, 0.5 equipped | – |
| `grapplelock_l`, `grapplelock_r` | Grapple locked on to a point | 1.0 | – |
| `grapple_l`, `grapple_r` | Grapple fired | 1.0 | – |
| `climbgrab_l`, `climbgrab_r` | Hand grabs a climbable surface | 1.0 | – |
| `mantle` | Pulling yourself up over a ledge at the end of a climb | 1.0 | – |
| `crouch`, `uncrouch` | Crouching down, standing up again (not while climbing) | 1.0 | – |
| `jump` | Jump | 1.0 | – |
| `land` | Landing faster than 250 cm/s | 1.0 | – |
| `propel` | Launched by a jump pad or boosted by the magnetic gloves | 1.0 | – |
| `pick_l`, `pick_r` | Mushroom plucked from its branch, bug picked up | 1.0 | – |
| `squish_l`, `squish_r` | Bug squished in the hand and added to the arrows | 1.0 | – |
| `upgrade` | Upgrade received (not in the first 10 s of a level, when the game restores the ones you own) | 1.0 | – |
| `noticed` | An enemy becomes aware of you while no other enemy was, at most every 3 s | 1.0 | – |

Directional patterns should be drawn on the **front** of the vest; the mod rotates them.

## Building

Open `Reach_bhaptics.sln` in Visual Studio and build the `Deploy|x64` configuration. This runs `build\deploy.ps1`, which
- copies `scripts\main.lua` and the DLLs into the game's `ue4ss\Mods\Reach_bhaptics\Scripts\` folder (path set in `GameWin64` in the `.vcxproj`)
- adds the mod to `mods.txt` if needed
- creates `release\Reach_bhaptics.zip`

For a release:
- `MOD_VERSION` at the top of `scripts\main.lua` has to match the release tag
- `DEBUG` has to be `false`

## Debugging

Set `DEBUG = true` at the top of `scripts\main.lua`. Every hook registration and every effect is then written to `Win64\ue4ss\UE4SS.log`.

Hooks are registered only once per game start. UE4SS finds them by the function's name, so they keep working after a level change; registering them again would play every effect twice.

## Credits

- **HarlockBcn**: [ReachTweaks](https://github.com/HarlockBcn/reach-vr-tweaks) (MIT license), for the damage, gun and bow hooks and a lot of documentation about the game's internals
- Built with [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) and the [bHaptics SDK](https://www.bhaptics.com/develop)