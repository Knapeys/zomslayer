-- Bullet class (metatable-based) and the list of active bullets.

local Utils = require("src.utils")
local Map = require("src.map")
local Zombie = require("src.zombie")
local Effects = require("src.effects")

local BULLET_RADIUS = 2
local BULLET_LIFETIME = 0.6 -- seconds
local TRAIL_TIME = 0.02     -- trail length, in seconds of travel
local SUBSTEPS = 2          -- smaller steps keep fast bullets from skipping targets

local COLOR_BULLET = { 1, 0.85, 0.35 }

local Bullet = {}
Bullet.__index = Bullet -- missing fields of an instance are looked up in Bullet

local bullets = {}

-- gun is the weapon the bullet was fired from. isBrutal makes kills more violent.
function Bullet.spawn(x, y, angle, gun, isBrutal)
    bullets[#bullets + 1] = setmetatable({
        x = x,
        y = y,
        vx = math.cos(angle) * gun.speed,
        vy = math.sin(angle) * gun.speed,
        angle = angle,
        damage = gun.damage,
        knockback = gun.knockback,
        isBrutal = isBrutal,
        life = BULLET_LIFETIME,
    }, Bullet)
end

function Bullet:hitWall(step)
    if not Map.isSolidAt(self.x, self.y) then return false end
    -- Go back to the last free position, so the sparks appear in front of the wall.
    Effects.wallImpact(self.x - self.vx * step, self.y - self.vy * step, self.angle)
    return true
end

function Bullet:hitZombie()
    for _, zombie in ipairs(Zombie.list) do
        if zombie.health > 0
            and Utils.circleHitsBox(self.x, self.y, BULLET_RADIUS, zombie.x, zombie.y, zombie.radius) then
            zombie:takeHit(self)
            return true
        end
    end
    return false
end

-- Returns false once the bullet has expired or hit something.
function Bullet:update(dt)
    self.life = self.life - dt
    if self.life <= 0 then return false end

    local step = dt / SUBSTEPS
    for _ = 1, SUBSTEPS do
        self.x = self.x + self.vx * step
        self.y = self.y + self.vy * step
        if self:hitWall(step) or self:hitZombie() then return false end
    end
    return true
end

function Bullet:draw()
    love.graphics.line(self.x, self.y, self.x - self.vx * TRAIL_TIME, self.y - self.vy * TRAIL_TIME)
    love.graphics.circle("fill", self.x, self.y, BULLET_RADIUS)
end

function Bullet.reset()
    for i = #bullets, 1, -1 do bullets[i] = nil end
end

function Bullet.updateAll(dt)
    -- Backwards, because table.remove shifts the elements after index i.
    for i = #bullets, 1, -1 do
        if not bullets[i]:update(dt) then table.remove(bullets, i) end
    end
end

function Bullet.drawAll()
    love.graphics.setColor(COLOR_BULLET)
    for _, bullet in ipairs(bullets) do bullet:draw() end
end

return Bullet
