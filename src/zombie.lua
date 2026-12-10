-- Zombie class (metatable-based) plus the horde: spawning, difficulty, updates.

local Utils = require("src.utils")
local Map = require("src.map")
local Sprite = require("src.sprite")
local Effects = require("src.effects")
local Audio = require("src.audio")

-- Zombie variants. "unlock" is the survival time (seconds) at which a type starts
-- to appear and "weight" its relative spawn chance. Keep radius below half a tile.
-- Heavier types (mass) are pushed back less by bullets.
-- The tank is drawn at 4/3 size: with the 3x camera that is exactly 4 screen
-- pixels per sprite pixel, so it stays sharp.
local TYPES = {
    { name = "walker", unlock = 0, weight = 6, radius = 6, mass = 1, health = 85, speed = 52, damage = 14,
      sprite = "zombie_civilian", scale = 1 },
    { name = "runner", unlock = 20, weight = 3, radius = 5, mass = 0.8, health = 60, speed = 84, damage = 11,
      sprite = "zombie_jogger", scale = 1 },
    { name = "tank", unlock = 45, weight = 1.5, radius = 7.5, mass = 2.5, health = 260, speed = 36, damage = 30,
      sprite = "zombie_brute", scale = 4 / 3 },
}

-- Difficulty scaling: everything below is driven by the threat level.
local THREAT_DURATION = 20          -- seconds per threat level
local SPAWN_INTERVAL = 1.7          -- seconds between spawns at level 1
local SPAWN_INTERVAL_FACTOR = 0.87  -- interval multiplier per level
local MIN_SPAWN_INTERVAL = 0.35
local HEALTH_PER_LEVEL = 0.08       -- +8% health per level
local SPEED_PER_LEVEL = 0.05        -- +5% speed per level
local MAX_SPEED_FACTOR = 1.6        -- runners stay slower than the player
local MAX_ZOMBIES = 80
local MIN_SPAWN_DISTANCE = 250      -- keeps spawns outside the visible area

local HIT_FLASH_TIME = 0.1
local BRUTAL_DEATH_PITCH = 0.75 -- violent deaths sound deeper

-- Knockback is a velocity that fades out quickly. The maximum keeps a step below
-- one tile, which Map.moveBox needs to stop zombies at walls.
local KNOCKBACK_DRAG = 9
local MAX_KNOCKBACK = 380
local MIN_KNOCKBACK = 5 -- slower pushes are ignored

-- Intensity of the permanent blood stains
local BLOOD_HIT, BLOOD_DEATH, BLOOD_BRUTAL_DEATH = 0.12, 1, 2

local COLOR_FLASH = { 1, 0.85, 0.8, 0.8 }
local FEET_OFFSET = 1           -- the sprite stands slightly below its collision box
local ANIMATION_BASE_SPEED = 48 -- movement speed at which clips play at normal rate

local Zombie = { list = {}, kills = 0 }
Zombie.__index = Zombie -- missing fields of an instance are looked up in Zombie

local spawnTimer = 0

function Zombie.load()
    for _, kind in ipairs(TYPES) do kind.sheet = Sprite.load(kind.sprite) end
end

---------------------------------------------------------------------------
-- Single zombie
---------------------------------------------------------------------------

function Zombie.new(kind, x, y, level)
    local speedFactor = math.min(1 + SPEED_PER_LEVEL * (level - 1), MAX_SPEED_FACTOR)
    return setmetatable({
        x = x,
        y = y,
        radius = kind.radius,
        mass = kind.mass,
        sheet = kind.sheet,
        scale = kind.scale,
        damage = kind.damage,
        speed = kind.speed * speedFactor,
        health = kind.health * (1 + HEALTH_PER_LEVEL * (level - 1)),
        angle = 0,
        flashTimer = 0,
        pushX = 0, -- knockback velocity
        pushY = 0,
        action = "walk",
        animationTime = love.math.random(), -- random start, so the horde is not in step
    }, Zombie)
end

function Zombie:takeHit(bullet)
    self.health = self.health - bullet.damage
    self.flashTimer = HIT_FLASH_TIME
    self.hitAngle = bullet.angle
    self.diesBrutally = bullet.isBrutal

    self:push(math.cos(bullet.angle), math.sin(bullet.angle), bullet.knockback / self.mass)
    Effects.bloodSpray(bullet.x, bullet.y, bullet.angle)
    Audio.play("zombie_hit")
    Map.addBloodSplatter(self.x, self.y + self.radius, BLOOD_HIT)
end

-- Pushes add up, so all pellets of a close shotgun blast throw a zombie far back.
function Zombie:push(dirX, dirY, speed)
    local pushX, pushY = self.pushX + dirX * speed, self.pushY + dirY * speed
    local total = math.sqrt(pushX * pushX + pushY * pushY)
    local scale = total > MAX_KNOCKBACK and MAX_KNOCKBACK / total or 1
    self.pushX, self.pushY = pushX * scale, pushY * scale
end

function Zombie:updateKnockback(dt)
    if self.pushX == 0 and self.pushY == 0 then return end
    self.x, self.y = Map.moveBox(self.x, self.y, self.radius, self.pushX * dt, self.pushY * dt)

    local slowdown = 1 - KNOCKBACK_DRAG * dt
    self.pushX, self.pushY = self.pushX * slowdown, self.pushY * slowdown
    if self.pushX * self.pushX + self.pushY * self.pushY < MIN_KNOCKBACK * MIN_KNOCKBACK then
        self.pushX, self.pushY = 0, 0
    end
end

function Zombie:die()
    Effects.zombieBurst(self.x, self.y + self.radius, self.hitAngle, self.diesBrutally)
    Audio.play("zombie_death", self.diesBrutally and BRUTAL_DEATH_PITCH or 1)
    Map.addBloodSplatter(self.x, self.y + self.radius, self.diesBrutally and BLOOD_BRUTAL_DEATH or BLOOD_DEATH)
end

function Zombie:moveTowards(targetX, targetY, dt)
    local toX, toY = targetX - self.x, targetY - self.y
    local distance = math.sqrt(toX * toX + toY * toY)
    if distance == 0 then return end

    local step = math.min(self.speed * dt, distance)
    local dx, dy = toX / distance * step, toY / distance * step
    local newX, newY = Map.moveBox(self.x, self.y, self.radius, dx, dy)

    -- If a corner blocks one axis, spend the full step on the other axis.
    -- This slides big zombies around corners without slowing down.
    if newX ~= self.x + dx then
        newX, newY = Map.moveBox(newX, self.y, self.radius, 0, Utils.clamp(toY, -step, step))
    elseif newY ~= self.y + dy then
        newX, newY = Map.moveBox(self.x, newY, self.radius, Utils.clamp(toX, -step, step), 0)
    end
    self.x, self.y = newX, newY
end

function Zombie:update(dt, player)
    self.flashTimer = math.max(0, self.flashTimer - dt)
    self.animationTime = self.animationTime + dt * self.speed / ANIMATION_BASE_SPEED
    self:updateKnockback(dt)

    if Utils.boxesOverlap(self.x, self.y, self.radius, player.x, player.y, player.radius) then
        self.action = "attack"
        self.angle = Utils.angle(self.x, self.y, player.x, player.y)
        player:takeDamage(self.damage)
        return
    end

    self.action = "walk"
    local targetX, targetY = Map.chasePoint(self.x, self.y, self.radius, player.x, player.y)
    self.angle = Utils.angle(self.x, self.y, targetX, targetY)
    self:moveTowards(targetX, targetY, dt)
end

function Zombie:draw()
    self.sheet:draw(self.action, Sprite.directionFromAngle(self.angle), self.animationTime,
        self.x, self.y + self.radius + FEET_OFFSET, self.scale,
        self.flashTimer > 0 and COLOR_FLASH or nil)
end

---------------------------------------------------------------------------
-- Horde
---------------------------------------------------------------------------

function Zombie.threatLevel(elapsed)
    return 1 + math.floor(elapsed / THREAT_DURATION)
end

-- Weighted random choice among the types unlocked so far.
local function pickType(elapsed)
    local totalWeight = 0
    for _, kind in ipairs(TYPES) do
        if elapsed >= kind.unlock then totalWeight = totalWeight + kind.weight end
    end

    local roll = love.math.random() * totalWeight
    for _, kind in ipairs(TYPES) do
        if elapsed >= kind.unlock then
            roll = roll - kind.weight
            if roll <= 0 then return kind end
        end
    end
    return TYPES[1]
end

-- Starts at a random spawn point and takes the first one far from the player.
local function pickSpawnPoint(player)
    local points = Map.spawnPoints
    local offset = love.math.random(#points)
    for i = 1, #points do
        local point = points[(offset + i) % #points + 1]
        if Utils.distSq(point.x, point.y, player.x, player.y) > MIN_SPAWN_DISTANCE * MIN_SPAWN_DISTANCE then
            return point
        end
    end
end

local function updateSpawning(dt, player, elapsed)
    spawnTimer = spawnTimer - dt
    if spawnTimer > 0 or #Zombie.list >= MAX_ZOMBIES then return end

    local level = Zombie.threatLevel(elapsed)
    spawnTimer = math.max(MIN_SPAWN_INTERVAL, SPAWN_INTERVAL * SPAWN_INTERVAL_FACTOR ^ (level - 1))

    local point = pickSpawnPoint(player)
    if point then
        table.insert(Zombie.list, Zombie.new(pickType(elapsed), point.x, point.y, level))
    end
end

-- Pushes overlapping zombies apart so the horde does not merge into one blob.
local function separateZombies()
    local list = Zombie.list
    for i = 1, #list - 1 do
        local a = list[i]
        for j = i + 1, #list do
            local b = list[j]
            local minDistance = a.radius + b.radius
            local distanceSq = Utils.distSq(a.x, a.y, b.x, b.y)
            if distanceSq < minDistance * minDistance then
                local distance = math.sqrt(distanceSq) -- only needed for real overlaps
                local nx, ny = 1, 0                    -- fallback for identical positions
                if distance > 0 then nx, ny = (b.x - a.x) / distance, (b.y - a.y) / distance end
                local push = (minDistance - distance) / 2
                a.x, a.y = Map.moveBox(a.x, a.y, a.radius, -nx * push, -ny * push)
                b.x, b.y = Map.moveBox(b.x, b.y, b.radius, nx * push, ny * push)
            end
        end
    end
end

local function isFurtherBack(a, b)
    return a.y < b.y
end

function Zombie.reset()
    for i = #Zombie.list, 1, -1 do Zombie.list[i] = nil end
    Zombie.kills = 0
    spawnTimer = 0
end

function Zombie.updateAll(dt, player, elapsed)
    updateSpawning(dt, player, elapsed)
    Map.updateFlowField(player.x, player.y)

    -- Backwards, because table.remove shifts the elements after index i.
    for i = #Zombie.list, 1, -1 do
        local zombie = Zombie.list[i]
        if zombie.health <= 0 then
            zombie:die()
            table.remove(Zombie.list, i)
            Zombie.kills = Zombie.kills + 1
        else
            zombie:update(dt, player)
        end
    end
    separateZombies()
    table.sort(Zombie.list, isFurtherBack) -- zombies closer to the viewer are drawn last
end

function Zombie.drawAll()
    for _, zombie in ipairs(Zombie.list) do zombie:draw() end
end

return Zombie
