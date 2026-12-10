-- Follows the player, stays inside the map and scales the world by an integer.

local Utils = require("src.utils")

local SCALE = 3

-- x, y: world position of the top-left screen corner.
local Camera = { x = 0, y = 0 }

-- Screen shake. The offset is only used for drawing, so it never moves the aim.
local shakeIntensity = 0 -- strength at the start of the shake, in screen pixels
local shakeDuration = 0
local shakeTimer = 0     -- remaining time
local offsetX, offsetY = 0, 0

-- Size of the visible area in world units.
function Camera.viewSize()
    local width, height = love.graphics.getDimensions()
    return width / SCALE, height / SCALE
end

function Camera.follow(targetX, targetY, mapWidth, mapHeight)
    local viewW, viewH = Camera.viewSize()
    local x = Utils.clamp(targetX - viewW / 2, 0, mapWidth - viewW)
    local y = Utils.clamp(targetY - viewH / 2, 0, mapHeight - viewH)

    -- Snap to whole screen pixels so tiles never shimmer or show seams.
    Camera.x = math.floor(x * SCALE) / SCALE
    Camera.y = math.floor(y * SCALE) / SCALE
end

-- The shake fades out over its duration.
local function shakeStrength()
    if shakeTimer <= 0 then return 0 end
    return shakeIntensity * shakeTimer / shakeDuration
end

-- Starts a shake. A weaker one never replaces a stronger one that is running.
function Camera.shake(intensity, duration)
    if intensity < shakeStrength() then return end
    shakeIntensity, shakeDuration, shakeTimer = intensity, duration, duration
end

function Camera.stopShake()
    shakeTimer, offsetX, offsetY = 0, 0, 0
end

-- Picks a new random offset in whole screen pixels every frame.
function Camera.updateShake(dt)
    shakeTimer = math.max(0, shakeTimer - dt)
    local strength = shakeStrength()
    offsetX = math.floor((love.math.random() * 2 - 1) * strength + 0.5)
    offsetY = math.floor((love.math.random() * 2 - 1) * strength + 0.5)
end

function Camera.attach()
    love.graphics.push()
    love.graphics.translate(offsetX, offsetY)
    love.graphics.scale(SCALE)
    love.graphics.translate(-Camera.x, -Camera.y)
end

function Camera.detach()
    love.graphics.pop()
end

-- Converts screen coordinates (e.g. the mouse) to world coordinates.
function Camera.toWorld(screenX, screenY)
    return screenX / SCALE + Camera.x, screenY / SCALE + Camera.y
end

return Camera
