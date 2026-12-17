# Reach_bhaptics
bhaptics support for Reach

## Installation
1. Download [UE4SS v4.0.0](https://github.com/UE4SS-RE/RE-UE4SS/releases/download/v4.0.0/UE4SS_v4.0.0.zip) and unzip the contents into the folder `Atlas\Binaries\Win64` in your game folder (in Steam, right-click the game and go to "Manage" → "Browse local files"). You should then have `dwmapi.dll` and a folder `ue4ss` next to `Atlas-Win64-Shipping.exe`. Older versions of UE4SS don't work with this game.
2. Download the [latest release](https://github.com/floh-bhaptics/Reach_bhaptics/releases/latest/download/Reach_bhaptics.zip) of the mod, unzip it anywhere and run `Install.bat`. It finds the game (or asks you for the folder) and copies the mod into it.
3. Start the bHaptics Player, then the game. There should be a heartbeat on startup to show you that the mod is working.

If the game crashes, open `Atlas\Binaries\Win64\ue4ss\Mods\mods.txt` and set everything except `Reach_bhaptics` and `Keybinds` to `0`. Those are sample mods that come with UE4SS, and this mod doesn't need them.

## Supported effects
- **Damage:** bullets, explosions, melee hits and falls, felt from the direction they come from where the game provides it
- **Health:** heartbeat at low health, healing with the injector, death
- **Explosions nearby:** a rumble that gets weaker with distance, even if you don't get hurt
- **Bow:** drawing and shooting, switching arrow types, taking it from your back and putting it away
- **Shield:** blocking, bashing, throwing and catching
- **Guns:** recoil in the hand that holds the gun, or in both
- **Climbing:** grabbing holds and pulling yourself up over a ledge
- **Grapple:** locking on to a point and pulling yourself towards it
- **Movement:** jumping, landing, crouching, jump pads and the boost from the magnetic gloves
- **Pickups:** plucking mushrooms, picking up and squishing bugs, receiving upgrades
- **Enemies:** a short warning when an enemy starts to notice you