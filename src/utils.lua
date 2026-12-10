-- Small, stateless math and collision helpers shared by the other modules.

local Utils = {}

function Utils.clamp(value, min, max)
    return math.max(min, math.min(max, value))
end

-- Squared distance: enough for comparisons and avoids math.sqrt.
function Utils.distSq(x1, y1, x2, y2)
    local dx, dy = x2 - x1, y2 - y1
    return dx * dx + dy * dy
end

-- Angle in radians of the direction from point 1 to point 2.
function Utils.angle(x1, y1, x2, y2)
    return math.atan2(y2 - y1, x2 - x1)
end

-- Overlap test for two square boxes, each given by its center and half size.
function Utils.boxesOverlap(x1, y1, half1, x2, y2, half2)
    local reach = half1 + half2
    return math.abs(x1 - x2) < reach and math.abs(y1 - y2) < reach
end

-- Circle vs. square box: compare the circle with the closest point of the box.
function Utils.circleHitsBox(cx, cy, radius, bx, by, half)
    local closestX = Utils.clamp(cx, bx - half, bx + half)
    local closestY = Utils.clamp(cy, by - half, by + half)
    return Utils.distSq(cx, cy, closestX, closestY) < radius * radius
end

return Utils
