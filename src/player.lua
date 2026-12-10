-- Player: movement, aiming, weapons, ammunition and health.

local Utils = require("src.utils")
local Map = require("src.map")
local Camera = require("src.camera")
local Effects = require("src.effects")
local Audio = require("src.audio")
local Bullet = require("src.bullet")
local Sprite = require("src.sprite")

-- Weapons are plain data: a new weapon is a new entry here plus its name in
-- WEAPON_ORDER. Times are in seconds and angles in radians.
--   spread: full cone angle of all pellets, jitter: random angle per pellet
--   shake, shakeTime: screen shake per shot, kick: visual recoil in pixels
--   knockback: push per pellet, brutal: kills tear zombies apart
--   gripX, barrelY: pixel of the pattern that is held in the hand / on the aim line
local WEAPONS = {
    pistol = {
        label = "PISTOL", infinite = true, -- endless reserve, but it still reloads
        pellets = 1, spread = 0, jitter = 0.02, damage = 25, speed = 480,
        cooldown = 0.28, magazineSize = 12, reloadTime = 1.0,
        shake = 2, shakeTime = 0.08, kick = 2, knockback = 60,
        gripX = 2, barrelY = 2,
        pixels = {
            "kkkkkkkk",
            "kllllllk",
            "kggggggk",
            "kkgkkkkk",
            ".kdk....",
            ".kkk....",
        },
    },
    shotgun = {
        label = "SHOTGUN",
        pellets = 6, spread = 0.32, jitter = 0.05, damage = 24, speed = 420,
        cooldown = 0.65, magazineSize = 6, reloadTime = 1.6,
        shake = 10, shakeTime = 0.28, kick = 5, knockback = 75, brutal = true,
        startReserve = 24, maxReserve = 36,
        gripX = 5, barrelY = 2,
        pixels = {
            "....kkkkkkkkkkkk",
            "kkkkkllllllllllk",
            "kbbbkggggBBBBggk",
            "kbbbbbkkkkkkkkkk",
            "kkkkkk..........",
        },
    },
    smg = {
        label = "SMG",
        pellets = 1, spread = 0, jitter = 0.14, damage = 18, speed = 480,
        cooldown = 0.11, magazineSize = 30, reloadTime = 1.4,
        shake = 3, shakeTime = 0.1, kick = 1.5, knockback = 30,
        startReserve = 90, maxReserve = 150,
        gripX = 5, barrelY = 2.5,
        pixels = {
            "....kkkkkkkk...",
            "kkkkkggggggkkkk",
            "kdddddddddddllk",
            "kdkkddkddkkkkkk",
            "kkkkdkkdk......",
            "...kdkkdk......",
            "...kkkkkk......",
        },
    },
}
local WEAPON_ORDER = { "pistol", "shotgun", "smg" } -- slots 1, 2, 3

local MUZZLE_FLASH_PIXELS = {
    "oo.....",
    "oyyoo..",
    "ywwwyyo",
    "oyyoo..",
    "oo.....",
}

local PLAYER_SPEED = 150
local PLAYER_RADIUS = 6
local ACCELERATION = 14       -- how quickly the velocity reaches its target
local DIAGONAL_FACTOR = math.sqrt(0.5)
local MAX_HEALTH = 100
local INVULNERABLE_TIME = 0.5 -- seconds without damage after a hit (i-frames)
local BLINK_RATE = 12         -- color changes per second while invulnerable

-- Combat Stim power-up (it also grants free ammo, see Player:shoot)
local STIM_DURATION = 7
local STIM_SPEED_FACTOR = 1.45
local STIM_COOLDOWN_FACTOR = 0.5

local SPRITE_NAME = "survivor_jake"
local FEET_OFFSET = 1         -- the sprite stands slightly below its collision box
local WALK_ANIMATION_RATE = 2 -- the walk cycle is sped up to match PLAYER_SPEED
local WALK_MIN_SPEED = 20     -- slower than this shows the idle animation
local HOLD_DISTANCE = 4       -- distance from the body to the weapon grip
local HOLD_HEIGHT = 2         -- the hands are slightly below the body center
local MUZZLE_FLASH_TIME = 0.05
local KICK_TIME = 0.12        -- how long the gun needs to return after a shot
local HURT_SHAKE, HURT_SHAKE_TIME = 12, 0.3

local COLOR_HURT = { 1, 0.1, 0.1, 0.65 }
local COLOR_MARKER = { 1, 0.5, 0.1, 0.8 }

local Player = { WEAPONS = WEAPONS, WEAPON_ORDER = WEAPON_ORDER }
Player.__index = Player

local sheet
local muzzleFlash

function Player.load()
    sheet = Sprite.load(SPRITE_NAME)
    muzzleFlash = Sprite.fromPixels(MUZZLE_FLASH_PIXELS)
    for slot, name in ipairs(WEAPON_ORDER) do
        local weapon = WEAPONS[name]
        weapon.slot = slot
        weapon.name = name
        weapon.image = Sprite.fromPixels(weapon.pixels)
        weapon.__index = weapon -- lets guns inherit from their weapon, see newGun
    end
end

-- A gun only stores its own ammunition. All other fields (damage, cooldown, ...)
-- are found in the shared WEAPONS entry through its metatable.
local function newGun(name)
    local weapon = WEAPONS[name]
    return setmetatable({
        magazine = weapon.magazineSize,
        reserve = weapon.startReserve or 0,
    }, weapon)
end

function Player.new(x, y)
    local player = setmetatable({
        x = x,
        y = y,
        vx = 0,
        vy = 0,
        radius = PLAYER_RADIUS,
        angle = 0,
        health = MAX_HEALTH,
        maxHealth = MAX_HEALTH,
        hurtTimer = 0,   -- remaining i-frames
        guns = {},       -- unlocked guns by weapon name
        shootTimer = 0,  -- remaining weapon cooldown
        reloadTimer = 0, -- remaining reload time, 0 when not reloading
        flashTimer = 0,  -- remaining muzzle flash time
        kickTimer = 0,   -- remaining recoil time
        stimTimer = 0,   -- remaining Combat Stim time
        animationTime = 0,
    }, Player)
    player.guns.pistol = newGun("pistol")
    player.gun = player.guns.pistol -- the gun in the player's hands
    return player
end

---------------------------------------------------------------------------
-- Movement
---------------------------------------------------------------------------

-- Returns -1, 0 or 1 depending on which of the two keys is held.
local function keyAxis(negativeKey, positiveKey)
    local value = 0
    if love.keyboard.isDown(negativeKey) then value = value - 1 end
    if love.keyboard.isDown(positiveKey) then value = value + 1 end
    return value
end

function Player:move(dt)
    local dirX, dirY = keyAxis("a", "d"), keyAxis("w", "s")
    if dirX ~= 0 and dirY ~= 0 then
        dirX, dirY = dirX * DIAGONAL_FACTOR, dirY * DIAGONAL_FACTOR
    end

    -- Blend towards the wanted velocity for a short, smooth start and stop.
    local speed = PLAYER_SPEED * (self:isStimmed() and STIM_SPEED_FACTOR or 1)
    local blend = math.min(1, ACCELERATION * dt)
    self.vx = self.vx + (dirX * speed - self.vx) * blend
    self.vy = self.vy + (dirY * speed - self.vy) * blend
    self.x, self.y = Map.moveBox(self.x, self.y, self.radius, self.vx * dt, self.vy * dt)
end

function Player:isWalking()
    return self.vx * self.vx + self.vy * self.vy > WALK_MIN_SPEED * WALK_MIN_SPEED
end

function Player:aimAt(worldX, worldY)
    self.angle = Utils.angle(self.x, self.y, worldX, worldY)
end

function Player:update(dt)
    self.hurtTimer = math.max(0, self.hurtTimer - dt)
    -- May drop below 0 by up to one frame. The next shot subtracts this overshoot
    -- from its cooldown, so the fire rate does not depend on the frame rate.
    self.shootTimer = math.max(-dt, self.shootTimer - dt)
    self.flashTimer = math.max(0, self.flashTimer - dt)
    self.kickTimer = math.max(0, self.kickTimer - dt)
    self.stimTimer = math.max(0, self.stimTimer - dt)
    self:updateReload(dt)
    self:move(dt)
    self.animationTime = self.animationTime + dt * (self:isWalking() and WALK_ANIMATION_RATE or 1)
end

---------------------------------------------------------------------------
-- Weapons
---------------------------------------------------------------------------

-- Fires the active gun if it is ready: pellets are spread evenly over the cone.
function Player:shoot()
    local gun, stimmed = self.gun, self:isStimmed()
    if self.shootTimer > 0 or self:isReloading() then return end
    if gun.magazine == 0 and not stimmed then
        Audio.play("empty")
        return
    end

    self.shootTimer = self.shootTimer + gun.cooldown * (stimmed and STIM_COOLDOWN_FACTOR or 1)
    self.flashTimer = MUZZLE_FLASH_TIME
    self.kickTimer = KICK_TIME
    if not stimmed then gun.magazine = gun.magazine - 1 end
    Camera.shake(gun.shake, gun.shakeTime)
    Audio.play(gun.name)
    Effects.shellCasing(self.x, self.y, self.angle)

    local isBrutal = gun.brutal or stimmed
    for i = 1, gun.pellets do
        local offset = (i - 0.5) / gun.pellets - 0.5 -- between -0.5 and 0.5
        local jitter = (love.math.random() - 0.5) * gun.jitter
        Bullet.spawn(self.x, self.y, self.angle + offset * gun.spread + jitter, gun, isBrutal)
    end
end

function Player:isReloading()
    return self.reloadTimer > 0
end

function Player:startReload()
    local gun = self.gun
    local hasReserve = gun.infinite or gun.reserve > 0
    if self:isReloading() or gun.magazine == gun.magazineSize or not hasReserve then return end
    self.reloadTimer = gun.reloadTime
    Audio.play("reload")
end

local function fillMagazine(gun)
    local rounds = gun.magazineSize - gun.magazine
    if not gun.infinite then
        rounds = math.min(rounds, gun.reserve)
        gun.reserve = gun.reserve - rounds
    end
    gun.magazine = gun.magazine + rounds
end

-- Advances a running reload, or starts one when the magazine is empty.
function Player:updateReload(dt)
    if self:isReloading() then
        self.reloadTimer = math.max(0, self.reloadTimer - dt)
        if self.reloadTimer == 0 then
            fillMagazine(self.gun)
            Audio.play("reload_done")
        end
    elseif self.gun.magazine == 0 and not self:isStimmed() then
        self:startReload()
    end
end

-- 0 at the start of a reload, 1 at its end.
function Player:reloadRatio()
    return 1 - self.reloadTimer / self.gun.reloadTime
end

-- Takes the gun of the given slot into the hands. Locked slots are ignored.
function Player:selectSlot(slot)
    local gun = self.guns[WEAPON_ORDER[slot]]
    if gun and gun ~= self.gun then
        self.gun = gun
        self.reloadTimer = 0 -- switching cancels a reload
    end
end

-- Selects the next (direction 1) or previous (-1) unlocked gun.
function Player:cycleGun(direction)
    local slot = self.gun.slot
    repeat
        slot = (slot - 1 + direction) % #WEAPON_ORDER + 1
    until self.guns[WEAPON_ORDER[slot]]
    self:selectSlot(slot)
end

---------------------------------------------------------------------------
-- Pickups: these functions return false if the player has no use for the item
---------------------------------------------------------------------------

function Player:addAmmo(name, rounds)
    local gun = self.guns[name]
    if not gun or gun.reserve >= gun.maxReserve then return false end
    gun.reserve = math.min(gun.maxReserve, gun.reserve + rounds)
    return true
end

-- Unlocks and equips a new weapon. A known weapon only gives ammunition.
function Player:giveWeapon(name)
    if self.guns[name] then return self:addAmmo(name, WEAPONS[name].startReserve) end
    self.guns[name] = newGun(name)
    self:selectSlot(WEAPONS[name].slot)
    return true
end

function Player:heal(amount)
    if self.health >= self.maxHealth then return false end
    self.health = math.min(self.maxHealth, self.health + amount)
    return true
end

function Player:giveStim()
    self.stimTimer = STIM_DURATION
    self.reloadTimer = 0 -- no reload is needed while ammo is free
    return true
end

function Player:isStimmed()
    return self.stimTimer > 0
end

-- 1 right after taking the stim, 0 when it has worn off.
function Player:stimRatio()
    return self.stimTimer / STIM_DURATION
end

---------------------------------------------------------------------------
-- Health
---------------------------------------------------------------------------

function Player:takeDamage(amount)
    if self.hurtTimer > 0 then return end
    self.health = math.max(0, self.health - amount)
    self.hurtTimer = INVULNERABLE_TIME
    Camera.shake(HURT_SHAKE, HURT_SHAKE_TIME)
    Audio.play("player_hurt")
end

function Player:isDead()
    return self.health <= 0
end

-- 1 right after a hit, fading to 0 while the i-frames run out.
function Player:hurtRatio()
    return self.hurtTimer / INVULNERABLE_TIME
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------

-- The gun rotates around its grip. It is mirrored when aiming left, so it is
-- never held upside down.
function Player:drawGun()
    local gun = self.gun
    local dirX, dirY = math.cos(self.angle), math.sin(self.angle)
    local hold = HOLD_DISTANCE - gun.kick * self.kickTimer / KICK_TIME -- pushed back by a shot
    local handX = self.x + dirX * hold
    local handY = self.y + dirY * hold + HOLD_HEIGHT
    local mirror = dirX < 0 and -1 or 1

    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(gun.image, handX, handY, self.angle, 1, mirror, gun.gripX, gun.barrelY)

    if self.flashTimer > 0 then
        local barrelLength = gun.image:getWidth() - gun.gripX
        love.graphics.draw(muzzleFlash, handX + dirX * barrelLength, handY + dirY * barrelLength,
            self.angle, 1, 1, 0, muzzleFlash:getHeight() / 2)
    end
end

function Player:draw()
    local direction = Sprite.directionFromAngle(self.angle)
    local feetY = self.y + self.radius + FEET_OFFSET

    -- Orange ring that keeps the player easy to find inside a horde
    love.graphics.setColor(COLOR_MARKER)
    love.graphics.ellipse("line", self.x, feetY - 1, self.radius + 2, self.radius / 2 + 1)

    -- Blink red while the i-frames last
    local blinkOn = self.hurtTimer > 0 and math.ceil(self.hurtTimer * BLINK_RATE) % 2 == 0
    local action = self:isWalking() and "walk" or "idle"

    if direction == "up" then self:drawGun() end -- the body covers the gun
    sheet:draw(action, direction, self.animationTime, self.x, feetY, 1, blinkOn and COLOR_HURT or nil)
    if direction ~= "up" then self:drawGun() end
end

return Player
