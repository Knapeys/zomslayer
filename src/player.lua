-- Player: movement, aiming, weapons and health.

local Utils = require("src.utils")
local Map = require("src.map")
local Bullet = require("src.bullet")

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
local GUN_LENGTH = 11
local MUZZLE_FLASH_TIME = 0.05

local COLOR_BODY = { 1, 0.5, 0.1 }
local COLOR_HURT = { 1, 0.1, 0.1 }
local COLOR_OUTLINE = { 0.25, 0.06, 0.02 }
local COLOR_GUN = { 0.85, 0.85, 0.88 }
local COLOR_MUZZLE = { 1, 0.9, 0.5 }

local Player = {}
Player.__index = Player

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
    local gunX = self.x + math.cos(self.angle) * GUN_LENGTH
    local gunY = self.y + math.sin(self.angle) * GUN_LENGTH

    if self.weapon.cooldown - self.shootTimer < MUZZLE_FLASH_TIME then
        love.graphics.setColor(COLOR_MUZZLE)
        love.graphics.circle("fill", gunX, gunY, 4)
    end
    love.graphics.setColor(COLOR_GUN)
    love.graphics.setLineWidth(3)
    love.graphics.line(self.x, self.y, gunX, gunY)
    love.graphics.setLineWidth(1)

    love.graphics.setColor(COLOR_OUTLINE)
    love.graphics.circle("fill", self.x, self.y, self.radius + 1)
    local blinkOn = math.ceil(self.hurtTimer * BLINK_RATE) % 2 == 0
    love.graphics.setColor(self.hurtTimer > 0 and blinkOn and COLOR_HURT or COLOR_BODY)
    love.graphics.circle("fill", self.x, self.y, self.radius)
end

return Player
