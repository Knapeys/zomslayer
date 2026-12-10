-- Follows the player, stays inside the map and scales the world by an integer.

local Utils = require("src.utils")

local SCALE = 3

-- x, y: world position of the top-left screen corner.
local Camera = { x = 0, y = 0 }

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

function Camera.attach()
    love.graphics.push()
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
