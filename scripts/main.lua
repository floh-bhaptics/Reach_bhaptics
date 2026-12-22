-- Reach_bhaptics
-- UE4SS Lua mod for Reach (nDreams, Unreal Engine 5.4)
-- Triggers haptic feedback on bHaptics devices via bhaptics_wrapper.dll
--
-- Needs UE4SS 4.0.0 or newer (3.0.1 does not support Unreal Engine 5.4).
--
-- The damage, gun and bow hooks, and the way the player's hands are read, were
-- worked out by HarlockBcn for ReachTweaks (MIT license):
-- https://github.com/HarlockBcn/reach-vr-tweaks

local APP_ID  = "6b228571ade9ab1d426bf819"
local API_KEY = "FmV0md0OESPjUpwt3TCT"

local MOD_VERSION = "1.1.1"   -- keep in sync with the release tag (v1.1.1)
local MOD_TAG     = "[Reach_bhaptics] "
local DEBUG       = false     -- true: log every hook registration and every effect. Keep it false in a release!

-- ─── Tuning ───────────────────────────────────────────────────────────────────

local POLL_INTERVAL_MS = 2000   -- how often we look for the player / newly loaded blueprints
local HEARTBEAT_SLOW_MS = 2000  -- heartbeat interval just below LOW_HEALTH ...
local HEARTBEAT_FAST_MS = 1000  -- ... and close to death
local HEARTBEAT_FAST_AT = 0.05  -- share of max health from which the heartbeat is at its fastest
local HEARTBEAT_TICK_MS = 100
local LOW_HEALTH       = 0.3    -- share of max health below which the heartbeat plays

-- Damage: the intensity grows with the share of max health that a hit takes
local DAMAGE_MIN_INTENSITY = 0.4
local DAMAGE_FULL_AT       = 0.15   -- a hit for 15 % of max health plays at full intensity
local DAMAGE_BURST_MS      = 80     -- pellets hit several times within this time: they count as one hit
local DAMAGE_TWIN_MS       = 30     -- every point/radial hit is followed by a generic one for the same damage

-- Explosions near the player that may not do any damage, as in MOHABHaptics
local EXPLOSION_RADIUS        = 2500   -- Unreal units (cm) = 25 m
local EXPLOSION_MAX_INTENSITY = 1.0
local EXPLOSION_MIN_INTENSITY = 0.3

-- Landing: downward speed in cm/s (a jump from standing lands at roughly 400)
-- Not scaled with the speed: the game always lands the player softly.
local LAND_MIN_SPEED = 250    -- slower landings are ignored (steps, small ledges)

local BOW_TICK_MS      = 50
local BOW_DRAW_STEP    = 0.1    -- one BowDraw pulse each time the string moves this much further
local BOW_SHOT_MIN     = 0.25   -- letting go of the string below this draw is not a shot
local BOW_HOLD_MS      = 200    -- BowHold repeats this often while the drawn string is held still
local BOW_SWAP_MS      = 100    -- bow back in a hand within this time: changed hands, not holstered

local SHIELD_READY_MS  = 150    -- bashes this soon after taking the shield are not real ones

local HAND_TICK_MS     = 50
local PLUCK_DISTANCE   = 12     -- cm: a mushroom that moved this far with the hand has come off its branch
local SQUISH_GRACE_MS  = 1000   -- still counts as held this long after the hand let go

local CROUCH_TICK_MS   = 100
local CROUCH_QUIET_MS  = 3000   -- after a level has loaded: the game often starts with the player ducked
local CLIMB_CROUCH_MS  = 1000   -- the game ducks the player while climbing and shortly after: not a real crouch
local MANTLE_HEIGHT    = 40     -- cm: pulled up at least this far during the climb
local MANTLE_SPEED     = 300    -- cm/s: faster landings are falls
local MANTLE_HEAD      = 70     -- cm: letting go with the head this far above the hand = going over the edge
local MANTLE_AFTER_MS  = 800    -- landing this soon after letting go still counts
local UPGRADE_QUIET_MS = 10000  -- after a level has loaded: the game hands out the upgrades you already own
local NOTICED_PAUSE_MS = 3000   -- at most one "noticed" effect in this time

-- Recoil intensity per weapon (matched against the class name)
local RECOIL = {
    { "Handgun",         0.7 },
    { "Shotgun",         1.0 },
    { "GrenadeLauncher", 1.0 },
}
local RECOIL_DEFAULT  = 0.8
local RECOIL_OFF_HAND = 0.6    -- factor for the supporting hand

-- ─── Logging ──────────────────────────────────────────────────────────────────

local function Log(msg)
    print(MOD_TAG .. tostring(msg) .. "\n")
end

local function Debug(fmt, ...)
    if DEBUG then Log(string.format(fmt, ...)) end
end

local reportedErrors = {}
local function LogOnce(msg)
    if reportedErrors[msg] then return end
    reportedErrors[msg] = true
    Log(msg)
end

if LoopInGameThreadWithDelay == nil or ExecuteInGameThreadWithDelay == nil then
    Log("ERROR: This mod needs UE4SS 4.0.0 or newer.")
    return
end

-- ─── Load wrapper ─────────────────────────────────────────────────────────────

local ok, bhaptics = pcall(require, "bhaptics_wrapper")
if not ok then
    Log("ERROR: Could not load bhaptics_wrapper.dll")
    Log(tostring(bhaptics))
    return
end

-- ─── bHaptics play helpers ────────────────────────────────────────────────────
-- Event names are CamelCase here for readability; the wrapper converts them to
-- lower case before they go to the SDK.

-- Effect(name [, intensity, duration, angleX, offsetY])
local function Effect(eventName, intensity, duration, angleX, offsetY)
    intensity = intensity or 1.0
    angleX    = (angleX or 0.0) % 360
    Debug("Effect %s (intensity %.2f, angle %.0f)", eventName, intensity, angleX)
    local reqId = bhaptics.play_param(eventName, 0, intensity, duration or 1.0, angleX, offsetY or 0.0)
    if type(reqId) == "number" and reqId < 0 then
        LogOnce("Could not play '" .. eventName .. "' - does the event exist in the developer portal?")
    end
end

local function Suffix(hand)
    return hand == "Left" and "_L" or "_R"
end

local function HandEffect(eventName, hand, intensity)
    if hand == nil then return end
    Effect(eventName .. Suffix(hand), intensity)
end

-- ─── Connect to bHaptics Player ───────────────────────────────────────────────

local function Connect()
    local initOk, initErr = bhaptics.registry_and_init(API_KEY, APP_ID, "{}")
    if not initOk then
        Log("ERROR: Init failed: " .. tostring(initErr))
        return
    end
    Log("Connected.")
    ExecuteInGameThreadWithDelay(500, function() Effect("HeartBeat") end)
end

if bhaptics.is_player_installed() and not bhaptics.is_player_running() then
    Log("bHaptics Player not running, launching it...")
    bhaptics.launch_player(true)
    ExecuteInGameThreadWithDelay(3000, Connect)
else
    Connect()
end

-- ─── General helpers ──────────────────────────────────────────────────────────

local function Clamp(v, lo, hi)
    return math.max(lo, math.min(hi, v))
end

local function NowMs()
    return os.clock() * 1000
end

-- True if the same key was used less than ms ago
local lastUse = {}
local function Throttled(key, ms)
    local now = NowMs()
    if lastUse[key] and now - lastUse[key] < ms then return true end
    lastUse[key] = now
    return false
end

local function IsValid(obj)
    if obj == nil then return false end
    local ran, valid = pcall(function() return obj:IsValid() end)
    return ran and valid == true
end

-- Value of a hook parameter, nil if it can't be read
local function Get(param)
    if param == nil then return nil end
    local ran, value = pcall(function() return param:get() end)
    if ran then return value end
    return nil
end

-- Object property, nil if it isn't a valid object
local function Prop(obj, name)
    local ran, value = pcall(function() return obj[name] end)
    if ran and IsValid(value) then return value end
    return nil
end

-- Copies X/Y/Z out of whatever UE4SS hands us (struct userdata or table)
local function ToVector(v)
    if v == nil then return nil end
    local ran, x, y, z = pcall(function() return v.X, v.Y, v.Z end)
    if ran and type(x) == "number" and type(y) == "number" and type(z) == "number" then
        return { X = x, Y = y, Z = z }
    end
    return nil
end

local function ActorLocation(actor)
    if not IsValid(actor) then return nil end
    local ran, location = pcall(function() return actor:K2_GetActorLocation() end)
    return ran and ToVector(location) or nil
end

local function ComponentLocation(component)
    if not IsValid(component) then return nil end
    local ran, location = pcall(function() return component:K2_GetComponentLocation() end)
    return ran and ToVector(location) or nil
end

-- Full path of an object without the class name in front
local function PathOf(obj)
    if not IsValid(obj) then return nil end
    local ran, name = pcall(function() return obj:GetFullName() end)
    if not ran or type(name) ~= "string" then return nil end
    return name:match("^%S+%s+(.+)$") or name
end

-- UE4SS arrays as a plain table of valid objects. UE4SS hands out the elements
-- wrapped, just like hook parameters.
local function ArrayToTable(array)
    local out = {}
    if array == nil then return out end
    if type(array) == "table" then
        for _, element in ipairs(array) do
            local value = IsValid(element) and element or Get(element)
            if IsValid(value) then out[#out + 1] = value end
        end
        return out
    end
    pcall(function()
        array:ForEach(function(_, element)
            local value = Get(element)
            if IsValid(value) then out[#out + 1] = value end
        end)
    end)
    return out
end

-- ─── Player ───────────────────────────────────────────────────────────────────
-- Only object paths are kept between frames, never the objects themselves: a
-- stale object reference can crash the game after a level change.

local HANDS = { "Left", "Right" }
local playerPath  = nil
local playerSince = 0       -- time the current player pawn was found

local function Player()
    if playerPath == nil then return nil end
    local player = StaticFindObject(playerPath)
    if IsValid(player) then return player end
    return nil
end

-- True for the player pawn itself and everything that belongs to it. The pause
-- menu has its own pawn with the same components, which must not play anything.
local function BelongsToPlayer(obj)
    if playerPath == nil then return false end
    local path = PathOf(obj)
    if path == nil then return false end
    return path == playerPath or path:sub(1, #playerPath + 1) == playerPath .. "."
end

local function HandCoupler(hand)
    if playerPath == nil then return nil end
    local coupler = StaticFindObject(playerPath .. ".NDNTCouplerHand_" .. hand)
    if IsValid(coupler) then return coupler end
    return nil
end

-- "Left" / "Right" if the coupler is one of the player's hands
local function HandOfCoupler(coupler)
    if playerPath == nil then return nil end
    local path = PathOf(coupler)
    for _, hand in ipairs(HANDS) do
        if path == playerPath .. ".NDNTCouplerHand_" .. hand then return hand end
    end
    return nil
end

local function Partners(coupler)
    if not IsValid(coupler) then return {} end
    local ran, partners = pcall(function() return coupler.CurrentPartners end)
    return ran and ArrayToTable(partners) or {}
end

-- List of the player's hands that hold the actor
local function HandsHolding(actor)
    local hands = {}
    local actorPath = PathOf(actor)
    if actorPath == nil then return hands end
    for _, hand in ipairs(HANDS) do
        for _, partner in ipairs(Partners(HandCoupler(hand))) do
            local ran, owner = pcall(function() return partner:GetOwner() end)
            if ran and PathOf(owner) == actorPath then
                hands[#hands + 1] = hand
                break
            end
        end
    end
    return hands
end

local function OtherHand(hand)
    if hand == "Left" then return "Right" end
    if hand == "Right" then return "Left" end
    return nil
end

local function Movement()
    local player = Player()
    return player and Prop(player, "AtlasMovementComponentReference") or nil
end

-- True from the moment of death until the respawn. The game drops and stows the
-- player's weapons in that time, which must not play anything.
local lastDeath = -10000
local function IsDead()
    if NowMs() - lastDeath < 500 then return true end
    local player = Player()
    local health = player and Prop(player, "AtlasDamageableComponentReference")
    local ran, dead = pcall(function() return health.IsDead end)
    return ran and dead == true
end

-- ─── Direction helpers ────────────────────────────────────────────────────────

local function HeadYaw()
    local movement = Movement()
    local player = Player()
    local head = (movement and Prop(movement, "Headset")) or (player and Prop(player, "HeadReference"))
    local ran, yaw = pcall(function() return head:K2_GetComponentRotation().Yaw end)
    if ran and type(yaw) == "number" then return yaw end
    ran, yaw = pcall(function() return player:K2_GetActorRotation().Yaw end)
    if ran and type(yaw) == "number" then return yaw end
    return nil
end

-- bHaptics angle of a world direction that points from the player to the source.
-- 0 = front, counter-clockwise: 90 = left, 180 = back, 270 = right
local function VestAngle(direction)
    if direction == nil then return nil end
    if math.abs(direction.X) < 0.001 and math.abs(direction.Y) < 0.001 then return nil end
    local yaw = HeadYaw()
    if yaw == nil then return nil end
    local sourceYaw = math.deg(math.atan(direction.Y, direction.X))
    return (yaw - sourceYaw) % 360
end

-- Same for a location; nil if it is too close to the player to tell
local function VestAngleTo(location, minDistance)
    local playerLocation = ActorLocation(Player())
    if location == nil or playerLocation == nil then return nil end
    local dx, dy = location.X - playerLocation.X, location.Y - playerLocation.Y
    if math.sqrt(dx * dx + dy * dy) < (minDistance or 20) then return nil end
    return VestAngle({ X = dx, Y = dy, Z = 0 })
end

-- ─── Damage ───────────────────────────────────────────────────────────────────

local damageBurst = nil         -- { start, damage, played }
local lastSpecificHit = -1000   -- time of the last point/radial hit

local function DamageEffect(eventName, component, damage, angle)
    local maxHealth = nil
    pcall(function() maxHealth = component:GetModifiedMaxHealth() end)
    if type(maxHealth) ~= "number" or maxHealth <= 0 then maxHealth = 500 end
    -- Death zones (bottomless pits, ...) deal near-infinite damage: only play Death
    if damage > maxHealth * 100 then
        Debug("Killed instantly")
        return
    end

    local now = NowMs()
    if damageBurst == nil or now - damageBurst.start > DAMAGE_BURST_MS then
        damageBurst = { start = now, damage = 0, played = 0 }
    end
    damageBurst.damage = damageBurst.damage + damage

    local share = Clamp(damageBurst.damage / (maxHealth * DAMAGE_FULL_AT), 0, 1)
    local intensity = DAMAGE_MIN_INTENSITY + (1 - DAMAGE_MIN_INTENSITY) * share
    -- The first hit of a burst plays at once, later ones only if they make it clearly stronger
    if damageBurst.played > 0 and intensity < damageBurst.played + 0.2 then return end
    damageBurst.played = intensity

    Debug("%s: %.1f damage of %.0f max health, %s", eventName, damage, maxHealth,
        angle and string.format("angle %.0f", angle) or "no direction")
    Effect(eventName, intensity, 1, angle or 0)
end

local function IsPlayerHit(actor, damage)
    return type(damage) == "number" and damage > 0 and playerPath ~= nil and PathOf(actor) == playerPath
end

-- Shots
local function OnPointDamage(Context, DamagedActor, Damage, InstigatedBy, HitLocation, HitComponent, BoneName,
                             ShotFromDirection, DamageType, DamageCauser)
    local damage = Get(Damage)
    if not IsPlayerHit(Get(DamagedActor), damage) then return end
    lastSpecificHit = NowMs()
    local direction = ToVector(Get(ShotFromDirection))   -- flight direction of the bullet
    local angle = direction and VestAngle({ X = -direction.X, Y = -direction.Y, Z = 0 })
        or VestAngleTo(ActorLocation(Get(DamageCauser)))
    DamageEffect("BulletHit", Get(Context), damage, angle)
end

-- Explosions
local function OnRadialDamage(Context, DamagedActor, Damage, DamageType, Origin)
    local damage = Get(Damage)
    if not IsPlayerHit(Get(DamagedActor), damage) then return end
    lastSpecificHit = NowMs()
    DamageEffect("ExplosionHit", Get(Context), damage, VestAngleTo(ToVector(Get(Origin))))
end

-- Everything else: melee, falling, most boss attacks, ... Also called a second time for every shot
-- and explosion, right after the two functions above.
local function OnAnyDamage(Context, DamagedActor, Damage, DamageType, InstigatedBy, DamageCauser)
    local damage = Get(Damage)
    if not IsPlayerHit(Get(DamagedActor), damage) then return end
    if NowMs() - lastSpecificHit < DAMAGE_TWIN_MS then return end
    DamageEffect("Impact", Get(Context), damage, VestAngleTo(ActorLocation(Get(DamageCauser))))
end

local function OnDeath(Context)
    if not BelongsToPlayer(Get(Context)) then return end
    lastDeath = NowMs()
    if Throttled("Death", 1000) then return end
    Effect("Death")
end

local function OnInjectorUsed()
    if Throttled("Heal", 1000) then return end
    Effect("Heal")
end

-- ─── Explosions near the player ───────────────────────────────────────────────
-- A ground rumble that fades with the distance. Not directional on purpose, the
-- pattern belongs in the lower back. Explosions that do damage also play ExplosionHit.

local function ExplosionAt(location)
    local playerLocation = ActorLocation(Player())
    if location == nil or playerLocation == nil then return end
    local dx, dy, dz = location.X - playerLocation.X, location.Y - playerLocation.Y, location.Z - playerLocation.Z
    local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
    if distance > EXPLOSION_RADIUS then
        Debug("Explosion at %.0f units, too far", distance)
        return
    end
    if Throttled("Explosion", 50) then return end
    local intensity = EXPLOSION_MAX_INTENSITY
        - (EXPLOSION_MAX_INTENSITY - EXPLOSION_MIN_INTENSITY) * (distance / EXPLOSION_RADIUS)
    Debug("Explosion at %.0f units", distance)
    Effect("ExplosionNearby", intensity)
end

local function OnExplode(Context, Origin)
    ExplosionAt(ToVector(Get(Origin)))
end

local function OnLauncherGrenadeHit(Context)
    ExplosionAt(ActorLocation(Get(Context)))
end

-- ─── Guns ─────────────────────────────────────────────────────────────────────

local function OnGunFired(Context)
    local gun = Get(Context)
    local hands = HandsHolding(gun)
    if #hands == 0 then return end              -- an enemy's gun
    local path = PathOf(gun)
    -- The native Fire and the blueprint's own Fire both end up here for one shot
    if Throttled("Fire " .. path, 45) then return end

    local intensity = RECOIL_DEFAULT
    for _, entry in ipairs(RECOIL) do
        if path:find(entry[1], 1, true) then intensity = entry[2] end
    end

    -- With both hands on the gun, the one on the grip gets the full recoil
    local mainHand = hands[1]
    if #hands == 2 then
        mainHand = nil
        local ran, grip = pcall(function() return gun:GetMainCoupler() end)
        if ran then
            for _, partner in ipairs(Partners(grip)) do
                mainHand = mainHand or HandOfCoupler(partner)
            end
        end
    end

    for _, hand in ipairs(hands) do
        local factor = (mainHand == nil or hand == mainHand) and 1 or RECOIL_OFF_HAND
        HandEffect("Recoil", hand, intensity * factor)
    end
end

-- ─── Bow ──────────────────────────────────────────────────────────────────────

local bowPath  = nil     -- bow in the player's hand
local bowHand  = nil
local bowDraw  = 0       -- 0..1
local bowStep  = 0       -- last BowDraw step that was played
local bowLetGo = -10000  -- time the bow was last let go
local bowLastPulse = 0  -- time of the last BowDraw or BowHold
local bowSnap  = nil     -- time of the last shot, while the string is still snapping back

local function ReadDraw()
    if bowPath == nil then return nil end
    local bow = StaticFindObject(bowPath)
    if not IsValid(bow) then return nil end
    local resolver = Prop(bow, "BowResolver")
    local ran, draw = pcall(function() return resolver.CurrentDraw / resolver.MaxDraw end)
    if ran and type(draw) == "number" and draw == draw then return Clamp(draw, 0, 1) end
    return nil
end

local function OnBowGrabbed(Context, Coupler, Other)
    local hand = HandOfCoupler(Get(Other)) or HandOfCoupler(Get(Coupler))
    if hand == nil then return end
    local changedHands = bowPath ~= nil or NowMs() - bowLetGo < BOW_SWAP_MS
    bowPath, bowHand, bowDraw, bowStep = PathOf(Get(Context)), hand, 0, 0
    Debug("Bow in %s hand%s", hand, changedHands and " (changed hands)" or "")
    if changedHands or IsDead() then return end
    HandEffect("BowUnholster", hand)
end

-- A bow that is let go always flies to the player's back
local function OnBowReleased(Context)
    if bowPath == nil or PathOf(Get(Context)) ~= bowPath then return end
    local hand = bowHand
    bowPath, bowHand, bowDraw, bowStep = nil, nil, 0, 0
    bowLetGo = NowMs()
    ExecuteInGameThreadWithDelay(BOW_SWAP_MS, function()
        if bowPath ~= nil or Player() == nil or IsDead() then return end
        HandEffect("BowHolster", hand)
    end)
end

-- Another arrow type: either cycled, or a special arrow picked from the ones
-- that show up around the bow. Plays on the hand that isn't holding the bow.
local function ArrowSwitch(source)
    if bowPath == nil then return end
    Debug("Arrow type switched (%s)", source)
    if Throttled("ArrowSwitch", 250) then return end
    HandEffect("ArrowSwitch", OtherHand(bowHand))
end

local function OnArrowTypeCycled(Context)
    if BelongsToPlayer(Get(Context)) then ArrowSwitch("cycled") end
end

local function OnSpecialArrowGrabbed(Context)
    if BelongsToPlayer(Get(Context)) then ArrowSwitch("special arrow grabbed") end
end

-- Log only: the sounds of the arrow selection (shown, hidden, selected)
local function OnArrowSelectionSound(Context, AkEvent)
    if DEBUG then Debug("Arrow selection sound %s", tostring(PathOf(Get(AkEvent)))) end
end

local function BowShot()
    if bowPath == nil then return end
    local draw = math.max(ReadDraw() or 0, bowDraw)
    if draw < BOW_SHOT_MIN then return end
    if Throttled("BowShot", 300) then return end
    Debug("Bow shot at %.2f draw", draw)
    HandEffect("BowRelease", bowHand, 0.4 + 0.6 * draw)
    bowDraw, bowStep, bowSnap = 0, 0, NowMs()
end

local function BowTick()
    if bowPath == nil then return end
    local draw = ReadDraw()
    if draw == nil then
        if not IsValid(StaticFindObject(bowPath)) then bowPath, bowHand = nil, nil end
        return
    end
    -- After a shot the string takes a moment to snap back: that's not a new draw
    if bowSnap ~= nil then
        if draw >= BOW_DRAW_STEP and NowMs() - bowSnap < 300 then return end
        bowSnap = nil
    end
    bowDraw = draw
    local step = math.floor(draw / BOW_DRAW_STEP + 0.001)
    if step > bowStep then
        HandEffect("BowDraw", OtherHand(bowHand), 0.2 + 0.8 * draw)
        bowLastPulse = NowMs()
    elseif draw >= BOW_SHOT_MIN and NowMs() - bowLastPulse >= BOW_HOLD_MS then
        -- Holding the string drawn: named after the hand on the bow, like BowRelease
        HandEffect("BowHold", bowHand, 0.2 + 0.8 * draw)
        bowLastPulse = NowMs()
    end
    bowStep = step
end

-- ─── Shield ───────────────────────────────────────────────────────────────────

-- EShieldState, as listed in the object dump
local SHIELD_HELD, SHIELD_THROWN, SHIELD_STUCK, SHIELD_RECALLING, SHIELD_STOWED = 1, 2, 3, 4, 5

local shieldHand  = nil      -- last hand on the shield
local shieldState = nil
local shieldHeldAt = -10000  -- time the shield last came into the hand
local shieldAway  = false    -- thrown and not caught yet

local function OnShieldGrabbed(Context, Coupler, Other)
    local hand = HandOfCoupler(Get(Other)) or HandOfCoupler(Get(Coupler))
    if hand == nil then return end
    shieldHand = hand
    if IsDead() then return end
    HandEffect("ShieldCatch", hand, shieldAway and 1.0 or 0.5)   -- softer when only equipped
    shieldAway = false
end

local function OnShieldState(Context, NewState)
    local state = Get(NewState)
    if state == SHIELD_HELD then shieldHeldAt = NowMs() end
    if type(state) ~= "number" or state == shieldState then return end
    local previous = shieldState
    Debug("Shield state %s -> %d", tostring(previous), state)
    shieldState = state
    if state == SHIELD_THROWN then
        -- Dropping the shield looks like a throw, but it gets stowed right away
        local hand = shieldHand
        ExecuteInGameThreadWithDelay(30, function()
            if shieldState == SHIELD_STOWED or shieldState == SHIELD_HELD or IsDead() then return end
            shieldAway = true
            HandEffect("ShieldThrow", hand)
        end)
    elseif state == SHIELD_STOWED then
        -- A thrown shield that flies back on its own ends up stowed, not in the hand
        if shieldAway and previous == SHIELD_RECALLING and not IsDead() then
            HandEffect("ShieldCatch", shieldHand)
        end
        shieldAway = false
    elseif state ~= SHIELD_HELD and state ~= SHIELD_STUCK and state ~= SHIELD_RECALLING then
        shieldAway = false
    end
end

-- The player blocks a hit with the shield
local function OnShieldDamage(Context, DamagedActor, Damage)
    local damage = Get(Damage)
    if type(damage) ~= "number" or damage <= 0 then return end
    local hands = HandsHolding(Get(Context))
    if #hands == 0 or Throttled("ShieldBlock", DAMAGE_BURST_MS) then return end
    for _, hand in ipairs(hands) do HandEffect("ShieldBlock", hand) end
end

-- Called for a bash by two different functions. The cooldown is also started each
-- time the shield comes into the hand, which is not a bash.
local function ShieldBash(source)
    if shieldState ~= SHIELD_HELD or IsDead() then return end
    if NowMs() - shieldHeldAt < SHIELD_READY_MS then return end
    Debug("Shield bash (%s)", source)
    if Throttled("ShieldBash", 300) then return end
    HandEffect("ShieldBash", shieldHand)
end

local function OnShieldBashCooldown(Context)
    if #HandsHolding(Get(Context)) > 0 then ShieldBash("cooldown") end
end

local function OnShieldBashVoice(Context)
    if BelongsToPlayer(Get(Context)) then ShieldBash("voice") end
end

-- ─── Movement ─────────────────────────────────────────────────────────────────

local function OnJump(Context)
    if not BelongsToPlayer(Get(Context)) then return end
    if Throttled("Jump", 300) then return end
    Effect("Jump")
end

-- The player's voice component is told about every change of the movement mode.
-- Bits from ECustomMovementModeBits; 0 = walking, jumping, falling
local CLIMBING_BITS = 1 | 2     -- climbing, shimmying
local MANTLING_BIT  = 8
local moveMode    = 0
local lastClimb   = -10000      -- time the last climb (or grapple, ...) ended
local climbStartZ = nil         -- height of the player at the start of the climb, nil after a pull-up
local climbHand   = nil         -- hand that took the last hold
local lastMantle  = -10000

local function PlayMantle(reason)
    climbStartZ = nil
    lastMantle = NowMs()
    Debug("Mantle: %s", reason)
    if not Throttled("Mantle", 500) then Effect("Mantle") end
end

-- The moment the last hand lets go. Above an edge, the player has pushed the hand
-- down to about the hip by then. This is half a second earlier than the landing.
local function GoingOver()
    if climbStartZ == nil or climbHand == nil or IsDead() then return end
    local movement, location = Movement(), ActorLocation(Player())
    local head = movement and ComponentLocation(Prop(movement, "Headset"))
    local hand = ComponentLocation(HandCoupler(climbHand))
    if location == nil or head == nil or hand == nil then return end
    local height, above = location.Z - climbStartZ, head.Z - hand.Z
    Debug("Let go: climbed %.0f cm, head %.0f cm above the %s hand", height, above, climbHand)
    if height >= MANTLE_HEIGHT and above >= MANTLE_HEAD then PlayMantle("going over the edge") end
end

local function OnMovementModeChanged(Context, NewState, PreviousState)
    if not BelongsToPlayer(Get(Context)) then return end
    local state = Get(NewState)
    if type(state) ~= "number" then return end
    local before = moveMode
    moveMode = state
    if before ~= 0 and state == 0 then lastClimb = NowMs() end
    if state & CLIMBING_BITS ~= 0 and before & CLIMBING_BITS == 0 then
        local location = ActorLocation(Player())
        climbStartZ = location and location.Z
    end
    Debug("Movement mode %s -> %d", tostring(Get(PreviousState)), state)
    if state & MANTLING_BIT ~= 0 and before & MANTLING_BIT == 0 then PlayMantle("game state") end
    if state == 0 and before & CLIMBING_BITS ~= 0 then GoingOver() end
end

-- The game's own mantling state is rare: mostly you climb over the edge with
-- your hands. If that wasn't noticed when letting go, it's a soft landing at the
-- end of a climb, higher than its start.
local function PulledUp(speed)
    if speed <= MANTLE_SPEED and NowMs() - lastMantle < MANTLE_AFTER_MS + 200 then return true end
    if climbStartZ == nil or speed > MANTLE_SPEED then return false end
    if moveMode == 0 and NowMs() - lastClimb > MANTLE_AFTER_MS then return false end
    local location = ActorLocation(Player())
    if location == nil then return false end
    local height = location.Z - climbStartZ
    Debug("Landed %.0f cm above the start of the climb", height)
    if height < MANTLE_HEIGHT then return false end
    PlayMantle("climbed over the edge")
    return true
end

local function OnLanded(Context, LandingVelocity)
    if not BelongsToPlayer(Get(Context)) then return end
    local velocity = ToVector(Get(LandingVelocity))
    if velocity ~= nil then
        local speed = math.abs(velocity.Z)
        Debug("Landed at %.0f cm/s", speed)
        if PulledUp(speed) or speed < LAND_MIN_SPEED then return end
    end
    if Throttled("Land", 200) then return end
    Effect("Land")
end

-- Boost from the magnetic gloves. May be called every frame while it is active.
local propelled = false
local function OnPropulsion(Context, IsActive)
    if not BelongsToPlayer(Get(Context)) then return end
    local active = Get(IsActive) == true
    if active and not propelled then Effect("Propel") end
    propelled = active
end

local function OnGrapple(Context)
    local arm = Get(Context)
    if not BelongsToPlayer(arm) then return end
    local armHand = PathOf(arm):match("GrapplingArm_R$") and "Right" or "Left"
    local activeHand = HandOfCoupler(Prop(arm, "ActiveHandCoupler"))
    local hand = activeHand or armHand
    if Throttled("Grapple" .. hand, 400) then return end
    Debug("Grapple: active hand %s, arm component %s", tostring(activeHand), armHand)
    HandEffect("Grapple", hand)
end

-- The grapple has locked on to a point (about a second before it can pull)
local function OnGrappleLock(Context)
    local arm = Get(Context)
    if not BelongsToPlayer(arm) then return end
    local hand = HandOfCoupler(Prop(arm, "ActiveHandCoupler"))
        or (PathOf(arm):match("GrapplingArm_R$") and "Right" or "Left")
    if Throttled("GrappleLock" .. hand, 300) then return end
    HandEffect("GrappleLock", hand)
end

-- Crouching, with the button or (if the game counts it) by ducking. There are
-- several ways in and out, so this looks at the state instead of hooking them.
local crouched = nil       -- nil = not known yet
local crouchPlayed = false
local function CrouchTick()
    local movement = Movement()
    if movement == nil then return end
    local ran, button, crouching = pcall(function() return movement.bButtonCrouch, movement.bIsCrouching end)
    if not ran then return end
    local now = button == true or crouching == true
    if now == crouched then return end
    local first = crouched == nil
    crouched = now
    local climbing = moveMode ~= 0 or NowMs() - lastClimb < CLIMB_CROUCH_MS
    Debug("Crouched: %s (button %s, game %s%s)", tostring(now), tostring(button), tostring(crouching),
        climbing and ", climbing" or "")
    if now then
        local loading = NowMs() - playerSince < CROUCH_QUIET_MS
        crouchPlayed = not first and not IsDead() and (button == true or not (climbing or loading))
        if crouchPlayed then Effect("Crouch") end
    elseif crouchPlayed then
        crouchPlayed = false
        if not climbing and not IsDead() then Effect("UnCrouch") end
    end
end

-- Climbing: a hand that couples to something holds either an object or a
-- climbable surface. The climbing movement modes know which, one moment later.

local CLIMB_MODES = { "BP_MovementMode_Climbing_C", "BP_MovementMode_Shimmying_C" }
local climbModePaths = {}

local function FindClimbModes()
    climbModePaths = {}
    for _, className in ipairs(CLIMB_MODES) do
        for _, mode in ipairs(FindAllOf(className) or {}) do
            if BelongsToPlayer(mode) then climbModePaths[#climbModePaths + 1] = PathOf(mode) end
        end
    end
    Debug("Found %d climbing modes", #climbModePaths)
end

local function IsHandClimbing(hand)
    local coupler = HandCoupler(hand)
    if coupler == nil then return false end
    for _, path in ipairs(climbModePaths) do
        local mode = StaticFindObject(path)
        if IsValid(mode) then
            local ran, climbing = pcall(function() return mode:IsHandClimbing(coupler) end)
            if ran and climbing == true then return true end
        end
    end
    return false
end

-- ─── Mushrooms and bugs ───────────────────────────────────────────────────────
-- Recognized by the class name of what a hand takes hold of. A mushroom has to be
-- pulled off its branch first. Holding the trigger squishes a bug, which adds it
-- to the inventory. The game doesn't allow that while the inventory is full.

local BUG_TYPES = { [7] = true, [8] = true, [9] = true, [10] = true }   -- EResourceType::BugResource0-3
local heldResource = {}    -- hand -> { path, coupler, bug, start, picked, collected, released }

local function Pick(hand, reason)
    local held = heldResource[hand]
    if held == nil or held.picked then return end
    held.picked = true
    Debug("Picked with the %s hand (%s)", hand, reason)
    HandEffect("Pick", hand)
end

-- Pull state of a mushroom, nil for everything the class doesn't have
local function PullState(resource)
    local resists, pull, threshold
    pcall(function() resists = resource.bResistanceEnabled end)
    pcall(function() pull = resource.PullAmount end)
    pcall(function() threshold = resource.PullThreshold end)
    if type(resists) ~= "boolean" then resists = nil end
    return resists, type(pull) == "number" and pull or nil, type(threshold) == "number" and threshold or nil
end

-- Called with each thing a hand takes hold of
local function ResourceGrabbed(hand, coupler)
    local path = PathOf(coupler)
    if path == nil then return end
    local bug = path:find("CatchABug", 1, true) ~= nil
    if not bug and not path:find("BP_Resource_", 1, true) then return end
    local owner = path:match("^(.*)%.[^.]+$")
    heldResource[hand] = { path = owner, coupler = path, bug = bug, start = ComponentLocation(coupler) }
    if bug then
        Pick(hand, "bug")
    else
        local resists, pull, threshold = PullState(StaticFindObject(owner))
        heldResource[hand].resisted = resists
        Debug("Mushroom grabbed (resists %s, pull %s of %s)", tostring(resists), tostring(pull), tostring(threshold))
    end
end

local function IsHolding(hand, couplerPath)
    for _, partner in ipairs(Partners(HandCoupler(hand))) do
        if PathOf(partner) == couplerPath then return true end
    end
    return false
end

local function WatchMushroom(hand, held)
    if held.picked or held.released then return end
    local resists, pull, threshold = PullState(StaticFindObject(held.path))
    held.resisted = held.resisted or resists
    local location, moved = ComponentLocation(StaticFindObject(held.coupler)), 0
    if location ~= nil and held.start ~= nil then
        local dx, dy, dz = location.X - held.start.X, location.Y - held.start.Y, location.Z - held.start.Z
        moved = math.sqrt(dx * dx + dy * dy + dz * dz)
    end
    held.moved = math.max(held.moved or 0, moved)
    held.pull  = math.max(held.pull or 0, pull or 0)
    if held.resisted and not resists then
        Pick(hand, "resistance gone")
    elseif pull ~= nil and threshold ~= nil and threshold > 0 and pull >= threshold then
        Pick(hand, "pulled far enough")
    elseif moved > PLUCK_DISTANCE then
        Pick(hand, string.format("moved %.0f cm", moved))
    end
end

local function ResourceTick()
    if next(heldResource) == nil or Player() == nil or IsDead() then return end
    for _, hand in ipairs(HANDS) do
        local held = heldResource[hand]
        if held ~= nil then
            local exists = IsValid(StaticFindObject(held.path))
            if held.released == nil and not (exists and IsHolding(hand, held.coupler)) then
                held.released = NowMs()
                Debug("%s hand lets go of the %s (still there %s, moved %.0f cm, pull %.2f)", hand,
                    held.bug and "bug" or "mushroom", tostring(exists), held.moved or 0, held.pull or 0)
            end
            if not held.bug then WatchMushroom(hand, held) end
            if held.released ~= nil and NowMs() - held.released > SQUISH_GRACE_MS then heldResource[hand] = nil end
        end
    end
end

-- A resource was added to the inventory. Only counts if it came from a hand:
-- putting back a special arrow returns its bug to the inventory as well.
local function OnResourceCollected(Context, Resource, Amount)
    if not BelongsToPlayer(Get(Context)) then return end
    local kind = Get(Resource)
    local isBug = BUG_TYPES[kind] == true
    local found = nil
    for _, hand in ipairs(HANDS) do
        local held = heldResource[hand]
        if held ~= nil and not held.collected and held.bug == isBug then
            found = hand
            if held.released == nil then break end
        end
    end
    Debug("Resource type %s collected (amount %s, %s)", tostring(kind), tostring(Get(Amount)),
        found and found .. " hand" or "not from a hand")
    if found == nil then return end
    heldResource[found].collected = true
    if isBug then HandEffect("Squish", found) else Pick(found, "collected") end
end

-- ─── Hands ────────────────────────────────────────────────────────────────────

local function OnHandCoupled(hand)
    return function(Context)
        if not BelongsToPlayer(Get(Context)) then return end
        ExecuteInGameThreadWithDelay(50, function()
            local ran, err = pcall(function()
                for _, partner in ipairs(Partners(HandCoupler(hand))) do
                    Debug("%s hand holds %s", hand, tostring(PathOf(partner)))
                    ResourceGrabbed(hand, partner)
                end
                if not IsHandClimbing(hand) then return end
                climbHand = hand
                if Throttled("Climb" .. hand, 150) then return end
                HandEffect("ClimbGrab", hand)
            end)
            if not ran then LogOnce("Hand check failed: " .. tostring(err)) end
        end)
    end
end

-- ─── Upgrades ─────────────────────────────────────────────────────────────────

local function OnUpgrade(source)
    return function(Context, Upgrades, Added)
        if not BelongsToPlayer(Get(Context)) then return end
        local since = NowMs() - playerSince
        Debug("Upgrade (%s): added %s, %.1f s after the level start", source, tostring(Get(Added)), since / 1000)
        if Get(Added) ~= true or since < UPGRADE_QUIET_MS then return end
        if Throttled("Upgrade", 3000) then return end
        Effect("Upgrade")
    end
end

-- ─── Enemies ──────────────────────────────────────────────────────────────────

-- The player's voice component follows the highest alertness of all enemies, from
-- 0 (nobody knows about the player) to 1 (combat). It gasps on the same event.
local function OnAggroUpdated(Context, Previous, Current)
    if not BelongsToPlayer(Get(Context)) then return end
    local previous, current = Get(Previous), Get(Current)
    if type(previous) ~= "number" or type(current) ~= "number" then return end
    Debug("Highest enemy alertness %.2f -> %.2f", previous, current)
    if previous > 0.001 or current <= 0.001 or IsDead() then return end
    if Throttled("Noticed", NOTICED_PAUSE_MS) then return end
    Effect("Noticed")
end

-- Log only: the flash of the detection marker when an enemy goes into combat
local function OnCombatFlash()
    Debug("Detection marker flashes")
end

-- ─── Hook list ────────────────────────────────────────────────────────────────
-- Each hook is registered as soon as its class is loaded.

local PAWN    = "/Game/AtlasProto/Blueprints/Character/Pawn/"
local WEAPONS = "/Game/AtlasProto/Blueprints/Weapons/"

local HOOKS = {
    -- Player health
    { "/Script/Atlas.AtlasDamageableComponent:TakingPointDamage",                       OnPointDamage },
    { "/Script/Atlas.AtlasDamageableComponent:TakingRadialDamage",                      OnRadialDamage },
    { "/Script/Atlas.AtlasDamageableComponent:TakingDamage",                            OnAnyDamage },
    { "/Script/Atlas.AtlasPawn:OnDeath",                                                OnDeath },
    { WEAPONS .. "Tools/Injector/BP_Injector.BP_Injector_C:BP_ApplyInjectorEffects",    OnInjectorUsed },

    -- Explosions
    { WEAPONS .. "Grenades/BP_GrenadePayload_Explosive.BP_GrenadePayload_Explosive_C:Explode", OnExplode },
    { WEAPONS .. "Bow/BP_Arrow_Explosive.BP_Arrow_Explosive_C:Explode",                 OnExplode },
    { WEAPONS .. "Projectiles/BP_AtlasProjectile_GrenadeLauncher.BP_AtlasProjectile_GrenadeLauncher_C:Apply Damage", OnLauncherGrenadeHit },

    -- Guns
    { "/Script/AtlasGameplay.AtlasGun:Fire",                                            OnGunFired },
    { WEAPONS .. "Guns/BP_AtlasGun_Handgun.BP_AtlasGun_Handgun_C:Fire",                 OnGunFired },
    { WEAPONS .. "Guns/BP_AtlasGun_Shotgun_Large.BP_AtlasGun_Shotgun_Large_C:Fire",     OnGunFired },
    { WEAPONS .. "Guns/BP_AtlasGun_GrenadeLauncher.BP_AtlasGun_GrenadeLauncher_C:Fire", OnGunFired },

    -- Bow
    { "/Script/AtlasGameplay.AtlasBow:OnBowGrabbed",                                    OnBowGrabbed },
    { "/Script/AtlasGameplay.AtlasBow:OnBowReleased",                                   OnBowReleased },
    { "/Script/AtlasGameplay.AtlasBow:OnBowStringReleased",                             BowShot },
    { WEAPONS .. "Bow/BP_Arrow_Base.BP_Arrow_Base_C:On Arrow Fired",                    BowShot },

    { WEAPONS .. "Equip/BP_AtlasEquip_Bow.BP_AtlasEquip_Bow_C:CycleArrowTypes",         OnArrowTypeCycled },
    { WEAPONS .. "Bow/BP_AtlasSpecialArrowSelection.BP_AtlasSpecialArrowSelection_C:OnArrowGrabbed", OnSpecialArrowGrabbed },
    { WEAPONS .. "Bow/BP_AtlasSpecialArrowSelection.BP_AtlasSpecialArrowSelection_C:PostAkEventOnBow", OnArrowSelectionSound },

    -- Shield
    { WEAPONS .. "Shield/BP_AtlasShield.BP_AtlasShield_C:OnHandleGrabbed",              OnShieldGrabbed },
    { WEAPONS .. "Shield/BP_AtlasShield.BP_AtlasShield_C:SetNewShieldState",            OnShieldState },
    { WEAPONS .. "Shield/BP_AtlasShield.BP_AtlasShield_C:OnShieldTakeAnyDamage",        OnShieldDamage },
    { WEAPONS .. "Shield/BP_AtlasShield.BP_AtlasShield_C:SetShieldBashCooldown",        OnShieldBashCooldown },
    { "/Game/AtlasProto/Blueprints/Audio/BPC_CharacterVocalization.BPC_CharacterVocalization_C:OnShieldBash", OnShieldBashVoice },

    -- Movement
    { PAWN .. "BP_AtlasMovementComponent.BP_AtlasMovementComponent_C:Jump",             OnJump },
    { PAWN .. "BP_AtlasFallDamage.BP_AtlasFallDamage_C:OnOwnerLanded",                  OnLanded },
    { PAWN .. "BP_AtlasMovementComponent.BP_AtlasMovementComponent_C:SetPropulsionStateAndDirection", OnPropulsion },
    { PAWN .. "BP_AtlasGrapplingArm.BP_AtlasGrapplingArm_C:GrappleTarget",              OnGrapple },
    { PAWN .. "BP_AtlasGrapplingArm.BP_AtlasGrapplingArm_C:PlayGrappleAttachAudio",     OnGrappleLock },
    { "/Game/AtlasProto/Blueprints/Audio/BPC_CharacterVocalization.BPC_CharacterVocalization_C:OnMovementChanged", OnMovementModeChanged },
    { "/Script/Atlas.AtlasPawn:OnLeftHandCoupled",                                      OnHandCoupled("Left") },
    { "/Script/Atlas.AtlasPawn:OnRightHandCoupled",                                     OnHandCoupled("Right") },

    -- Mushrooms and bugs
    { WEAPONS .. "Equip/BP_AtlasEquip_Bow.BP_AtlasEquip_Bow_C:On Resource Collected",   OnResourceCollected },

    -- Upgrades
    { PAWN .. "BP_AtlasPlayer.BP_AtlasPlayer_C:UpgradesReceived",                       OnUpgrade("player") },
    { "/Game/AtlasProto/Blueprints/UI/BPC_GauntletUI.BPC_GauntletUI_C:UpgradeRecieved", OnUpgrade("gauntlet") },

    -- Enemies
    { "/Game/AtlasProto/Blueprints/Audio/BPC_CharacterVocalization.BPC_CharacterVocalization_C:OnAggroUpdated", OnAggroUpdated },
    { "/Game/AtlasProto/Blueprints/UI/WBP_UnifiedHUD.WBP_UnifiedHUD_C:PlayCombatIndicatorFlash", OnCombatFlash },
}

-- ─── Deferred hook registration ───────────────────────────────────────────────
-- Nothing is hooked at startup. A poll loop waits until the player exists, then
-- registers every hook whose class is loaded. Classes that load later are picked
-- up on a later pass.
-- Every hook is registered only once: UE4SS 4 finds hooks by the function's name,
-- so they keep working when a level change reloads the class. Registering them
-- again would play every effect twice.

local registered = {}   -- path -> true
local failed     = {}   -- path -> class address at the time registration failed

local function ObjectAddress(obj)
    local ran, addr = pcall(function() return obj:GetAddress() end)
    if ran and addr ~= nil then return addr end
    return 1   -- unknown: treat the class as unchanged
end

-- Errors in a callback are logged once. Never returns a value, because UE4SS
-- would use it as the return value of the hooked function.
local function Safe(path, callback)
    return function(...)
        local ran, err = pcall(callback, ...)
        if not ran then LogOnce("Error in hook " .. path .. ": " .. tostring(err)) end
    end
end

local function RegisterAvailableHooks()
    local added = 0
    for _, entry in ipairs(HOOKS) do
        local path, callback = entry[1], entry[2]
        local cls = StaticFindObject(path:match("^(.-):"))
        if IsValid(cls) then
            local addr = ObjectAddress(cls)
            if not registered[path] and failed[path] ~= addr then
                local ran, err = pcall(RegisterHook, path, Safe(path, callback))
                if ran then
                    registered[path] = true
                    failed[path] = nil
                    added = added + 1
                    Debug("Hooked %s", path)
                else
                    failed[path] = addr
                    Log("Hook failed: " .. path .. " (" .. tostring(err) .. ")")
                end
            end
        end
    end
    if added > 0 then
        local total = 0
        for _ in pairs(registered) do total = total + 1 end
        Log("Registered " .. added .. " new hooks (" .. total .. "/" .. #HOOKS .. " active).")
    end
end

local function UpdatePlayer()
    if Player() ~= nil then return true end

    local player = FindFirstOf("BP_AtlasPlayer_C")
    local path = IsValid(player) and PathOf(player) or nil
    if path == playerPath then return path ~= nil end

    playerPath, playerSince = path, NowMs()
    bowPath, bowHand, bowDraw, bowStep = nil, nil, 0, 0
    shieldHand, shieldState, shieldAway = nil, nil, false
    propelled, crouched, crouchPlayed = false, nil, false
    moveMode, lastClimb, climbStartZ, climbHand = 0, -10000, nil, nil
    heldResource = {}
    damageBurst = nil
    climbModePaths = {}
    if path == nil then
        Debug("Player gone, waiting for the next one.")
        return false
    end
    Debug("Player found: %s", path)
    return true
end

local function PollTick()
    if not UpdatePlayer() then return end
    RegisterAvailableHooks()
    if #climbModePaths == 0 or not IsValid(StaticFindObject(climbModePaths[1])) then FindClimbModes() end
end

-- ─── Low-health heartbeat ─────────────────────────────────────────────────────

-- Slow just below LOW_HEALTH, faster the closer the player gets to death
local lastBeat = -10000
local function HeartbeatInterval(alpha)
    local severity = Clamp((LOW_HEALTH - alpha) / (LOW_HEALTH - HEARTBEAT_FAST_AT), 0, 1)
    return HEARTBEAT_SLOW_MS - severity * (HEARTBEAT_SLOW_MS - HEARTBEAT_FAST_MS)
end

local function HeartbeatTick()
    local player = Player()
    -- The pause menu takes the controller away from the player pawn
    if player == nil or Prop(player, "Controller") == nil then return end
    local health = Prop(player, "AtlasDamageableComponentReference")
    if health == nil or health.IsDead == true then return end
    local alpha = health:GetCurrentHealthAlpha()
    if type(alpha) ~= "number" or alpha <= 0 or alpha >= LOW_HEALTH then return end
    if NowMs() - lastBeat < HeartbeatInterval(alpha) then return end
    lastBeat = NowMs()
    Effect("HeartBeat")
end

-- ─── Loops ────────────────────────────────────────────────────────────────────

local function Loop(name, intervalMs, tick)
    LoopInGameThreadWithDelay(intervalMs, function()
        local ran, err = pcall(tick)
        if not ran then LogOnce(name .. " failed: " .. tostring(err)) end
    end)
end

Loop("Poll",      POLL_INTERVAL_MS, PollTick)
Loop("Heartbeat", HEARTBEAT_TICK_MS, HeartbeatTick)
Loop("Bow",       BOW_TICK_MS,      BowTick)
Loop("Resource",  HAND_TICK_MS,     ResourceTick)
Loop("Crouch",    CROUCH_TICK_MS,   CrouchTick)

Log("Version " .. MOD_VERSION .. " loaded" .. (DEBUG and " (debug logging on)" or "") .. ", waiting for the player...")
