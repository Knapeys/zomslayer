-- Player: movement, aiming, weapons and health.

local Utils = require("src.utils")
local Map = require("src.map")
local Bullet = require("src.bullet")
local Sprite = require("src.sprite")

-- Weapons are plain data: a new weapon is just a new entry in this table.
-- spread is the full cone angle in radians, cooldown is in seconds.
local WEAPONS = {
    shotgun = { pellets = 5, spread = 0.28, cooldown = 0.45, damage = 25, speed = 420 },
}

local PLAYER_SPEED = 150
local PLAYER_RADIUS = 6
local ACCELERATION = 14       -- how quickly the velocity reaches its target
local DIAGONAL_FACTOR = math.sqrt(0.5)
local MAX_HEALTH = 100
local INVULNERABLE_TIME = 0.6 -- seconds without damage after a hit (i-frames)
local BLINK_RATE = 12         -- color changes per second while invulnerable
local PELLET_JITTER = 0.03    -- random angle added to each pellet

local SPRITE_NAME = "survivor_jake"
local FEET_OFFSET = 1         -- the sprite stands slightly below its collision box
local WALK_ANIMATION_RATE = 2 -- the walk cycle is sped up to match PLAYER_SPEED
local WALK_MIN_SPEED = 20     -- slower than this shows the idle animation
local SHOOT_POSE_TIME = 0.1   -- how long the muzzle flash pose is shown
local SHOOT_FLASH_FRAME = 1   -- index (from 0) of the shoot frame with the flash

local COLOR_HURT = { 1, 0.1, 0.1, 0.65 }
local COLOR_MARKER = { 1, 0.5, 0.1, 0.8 }

local Player = {}
Player.__index = Player

local sheet

function Player.load()
    sheet = Sprite.load(SPRITE_NAME)
end

function Player.new(x, y)
    return setmetatable({
        x = x,
        y = y,
        vx = 0,
        vy = 0,
        radius = PLAYER_RADIUS,
        angle = 0,
        health = MAX_HEALTH,
        maxHealth = MAX_HEALTH,
        hurtTimer = 0,  -- remaining i-frames
        weapon = WEAPONS.shotgun,
        shootTimer = 0, -- remaining weapon cooldown
        animationTime = 0,
    }, Player)
end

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
    local blend = math.min(1, ACCELERATION * dt)
    self.vx = self.vx + (dirX * PLAYER_SPEED - self.vx) * blend
    self.vy = self.vy + (dirY * PLAYER_SPEED - self.vy) * blend
    self.x, self.y = Map.moveBox(self.x, self.y, self.radius, self.vx * dt, self.vy * dt)
end

function Player:update(dt)
    self.hurtTimer = math.max(0, self.hurtTimer - dt)
    self.shootTimer = math.max(0, self.shootTimer - dt)
    self:move(dt)
    self.animationTime = self.animationTime + dt * (self:isWalking() and WALK_ANIMATION_RATE or 1)
end

function Player:isWalking()
    return self.vx * self.vx + self.vy * self.vy > WALK_MIN_SPEED * WALK_MIN_SPEED
end

function Player:aimAt(worldX, worldY)
    self.angle = Utils.angle(self.x, self.y, worldX, worldY)
end

-- Fires the current weapon if it is ready: pellets are spread evenly over the cone.
function Player:shoot()
    if self.shootTimer > 0 then return end
    local weapon = self.weapon
    self.shootTimer = weapon.cooldown

    for i = 1, weapon.pellets do
        local offset = (i - 0.5) / weapon.pellets - 0.5 -- between -0.5 and 0.5
        local jitter = (love.math.random() - 0.5) * PELLET_JITTER
        Bullet.spawn(self.x, self.y, self.angle + offset * weapon.spread + jitter,
            weapon.speed, weapon.damage)
    end
end

function Player:takeDamage(amount)
    if self.hurtTimer > 0 then return end
    self.health = math.max(0, self.health - amount)
    self.hurtTimer = INVULNERABLE_TIME
end

function Player:isDead()
    return self.health <= 0
end

-- 1 right after a hit, fading to 0 while the i-frames run out.
function Player:hurtRatio()
    return self.hurtTimer / INVULNERABLE_TIME
end

function Player:draw()
    local direction = Sprite.directionFromAngle(self.angle)
    local action, time = self:isWalking() and "walk" or "idle", self.animationTime
    if self.weapon.cooldown - self.shootTimer < SHOOT_POSE_TIME then
        action, time = "shoot", (SHOOT_FLASH_FRAME + 0.5) / sheet.clips.shoot[direction].fps
    end

    -- Orange ring that keeps the player easy to find inside a horde
    local feetY = self.y + self.radius + FEET_OFFSET
    love.graphics.setColor(COLOR_MARKER)
    love.graphics.ellipse("line", self.x, feetY - 1, self.radius + 2, self.radius / 2 + 1)

    -- Blink red while the i-frames last
    local blinkOn = self.hurtTimer > 0 and math.ceil(self.hurtTimer * BLINK_RATE) % 2 == 0
    sheet:draw(action, direction, time, self.x, feetY, 1, blinkOn and COLOR_HURT or nil)
end

return Player
