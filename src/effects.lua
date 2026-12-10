-- Short-lived pixel particles: blood, gibs, sparks, smoke and shell casings.
--
-- Object pool: all particle tables are created once. The first activeCount
-- entries are alive. A dead particle is swapped with the last living one, so
-- spawning and removing never allocate memory and never shift the array.

local Map = require("src.map")

local POOL_SIZE = 600
local FADE_TIME = 0.3  -- particles fade out during their last moments
local BODY_HEIGHT = 6  -- height above the ground at which zombies are hit

-- Particle types. gravity pulls the height z down, drag slows the movement and
-- groundDrag replaces it after landing. ground: drawn below the characters.
local KINDS = {
    blood = { life = 0.5, size = 1, gravity = 220, drag = 2, vanishOnGround = true,
        colors = { { 0.75, 0.06, 0.06 }, { 0.55, 0.03, 0.05 } } },
    gib = { life = 1.6, size = 2, gravity = 260, drag = 1, groundDrag = 7, ground = true,
        colors = { { 0.6, 0.05, 0.06 }, { 0.42, 0.02, 0.05 }, { 0.8, 0.25, 0.22 }, { 0.3, 0.42, 0.22 } } },
    spark = { life = 0.2, size = 1, gravity = 0, drag = 5,
        colors = { { 1, 0.85, 0.35 }, { 1, 0.95, 0.75 }, { 0.65, 0.65, 0.68 } } },
    smoke = { life = 0.5, size = 2, gravity = 0, drag = 4, alpha = 0.3,
        colors = { { 0.6, 0.6, 0.62 } } },
    casing = { life = 2.5, size = 1, gravity = 260, drag = 1, groundDrag = 9, ground = true,
        colors = { { 0.95, 0.75, 0.25 } } },
}

local HIT_DROPS = 4
local DEATH_GIBS, DEATH_DROPS = 9, 10
local BRUTAL_FACTOR = 2.2 -- more and faster gibs for shotgun and Combat Stim kills
local WALL_SPARKS = 4

local Effects = {}

local particles = {}
local activeCount = 0
for i = 1, POOL_SIZE do particles[i] = {} end

local random = love.math.random

-- Random number between min and max
local function between(min, max)
    return min + random() * (max - min)
end

---------------------------------------------------------------------------
-- Pool
---------------------------------------------------------------------------

-- (x, y) is the position on the ground and z the height above it.
local function spawn(kind, x, y, z, angle, speed, riseSpeed)
    if activeCount == POOL_SIZE then return end -- pool exhausted: skip the effect
    activeCount = activeCount + 1

    local particle = particles[activeCount]
    particle.kind = kind
    particle.color = kind.colors[random(#kind.colors)]
    particle.life = kind.life * between(0.7, 1)
    particle.x, particle.y, particle.z = x, y, z
    particle.vx, particle.vy = math.cos(angle) * speed, math.sin(angle) * speed
    particle.vz = riseSpeed
end

local function remove(index)
    particles[index], particles[activeCount] = particles[activeCount], particles[index]
    activeCount = activeCount - 1
end

-- Returns false when the particle is finished.
local function updateParticle(particle, dt)
    local kind = particle.kind
    particle.life = particle.life - dt
    if particle.life <= 0 then return false end

    particle.vz = particle.vz - kind.gravity * dt
    particle.z = particle.z + particle.vz * dt
    local landed = particle.z <= 0 and kind.gravity > 0
    if landed then
        if kind.vanishOnGround then return false end
        particle.z, particle.vz = 0, 0
    end

    local drag = landed and kind.groundDrag or kind.drag
    local slowdown = math.max(0, 1 - drag * dt)
    particle.vx, particle.vy = particle.vx * slowdown, particle.vy * slowdown

    local newX, newY = particle.x + particle.vx * dt, particle.y + particle.vy * dt
    if Map.isSolidAt(newX, newY) then
        particle.vx, particle.vy = 0, 0 -- stop in front of walls
    else
        particle.x, particle.y = newX, newY
    end
    return true
end

function Effects.reset()
    activeCount = 0
end

function Effects.updateAll(dt)
    -- Backwards, so the particle swapped into slot i was already updated.
    for i = activeCount, 1, -1 do
        if not updateParticle(particles[i], dt) then remove(i) end
    end
end

---------------------------------------------------------------------------
-- Effects
---------------------------------------------------------------------------

-- Blood drops that fly on in the direction of the bullet
function Effects.bloodSpray(x, y, angle)
    for _ = 1, HIT_DROPS do
        spawn(KINDS.blood, x, y + BODY_HEIGHT, BODY_HEIGHT, angle + between(-0.5, 0.5),
            between(50, 130), between(0, 50))
    end
end

-- A dying zombie bursts. Most parts fly in the direction of the last hit.
function Effects.zombieBurst(x, y, angle, isBrutal)
    local factor = isBrutal and BRUTAL_FACTOR or 1
    local spreadAngle = isBrutal and math.pi or 1.2
    for _ = 1, DEATH_GIBS * factor do
        spawn(KINDS.gib, x, y, BODY_HEIGHT, angle + between(-spreadAngle, spreadAngle),
            between(25, 80) * math.sqrt(factor), between(20, 80))
    end
    for _ = 1, DEATH_DROPS * factor do
        spawn(KINDS.blood, x, y, BODY_HEIGHT, between(-math.pi, math.pi), between(20, 110), between(20, 90))
    end
end

-- Sparks that bounce back from a wall, with a little smoke
function Effects.wallImpact(x, y, bulletAngle)
    for _ = 1, WALL_SPARKS do
        spawn(KINDS.spark, x, y, 0, bulletAngle + math.pi + between(-1, 1), between(40, 120), 0)
    end
    spawn(KINDS.smoke, x, y, 0, bulletAngle + math.pi, 15, 12)
end

-- An empty shell that is thrown out sideways and slightly backwards
function Effects.shellCasing(x, y, aimAngle)
    local side = math.cos(aimAngle) < 0 and 1 or -1
    spawn(KINDS.casing, x, y + BODY_HEIGHT, BODY_HEIGHT, aimAngle + side * between(1.6, 2.2),
        between(30, 55), between(35, 60))
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------

local function drawLayer(isGround)
    for i = 1, activeCount do
        local particle = particles[i]
        local kind, color = particle.kind, particle.color
        if (kind.ground or false) == isGround then
            local fade = math.min(1, particle.life / FADE_TIME)
            love.graphics.setColor(color[1], color[2], color[3], (kind.alpha or 1) * fade)
            love.graphics.rectangle("fill", math.floor(particle.x), math.floor(particle.y - particle.z),
                kind.size, kind.size)
        end
    end
end

-- Gibs and casings, drawn below the characters
function Effects.drawGround()
    drawLayer(true)
end

-- Blood, sparks and smoke, drawn above the characters
function Effects.drawAir()
    drawLayer(false)
end

return Effects
