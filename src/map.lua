-- Tilemap: room layout, wall collision and flow-field pathfinding.
-- Tile coordinates start at 0 and are stored in flat arrays (see tileIndex).

local Utils = require("src.utils")

local TILE_SIZE = 16
local COLS, ROWS = 60, 43

local FLOOR, WALL, CRATE = 0, 1, 2

local SKIN = 0.01               -- tiny gap kept between a box and a wall
local DIRECT_CHASE_RANGE = 220  -- max distance for walking straight at the player
local PATH_SAMPLE_STEP = 8      -- spacing of the samples in hasClearPath

local COLOR_CORRIDOR = { 0.15, 0.15, 0.16 }
local COLOR_WALL_TOP = { 0.27, 0.27, 0.30 }
local COLOR_WALL_FACE = { 0.19, 0.19, 0.22 }
local COLOR_CRATE = { 0.34, 0.25, 0.16 }
local COLOR_CRATE_EDGE = { 0.22, 0.16, 0.10 }
local COLOR_SPAWN = { 0.45, 0.08, 0.08, 0.35 }
local COLOR_GRID = { 0, 0, 0, 0.15 }
local WALL_FACE_HEIGHT = 5

-- The map starts as solid wall. Rooms and corridors are carved out of it.
-- All rectangles are { x, y, width, height } in tiles.
local ROOMS = {
    { 3, 17, 12, 10, color = { 0.21, 0.19, 0.16 } },  -- starting room (west)
    { 20, 14, 22, 16, color = { 0.18, 0.20, 0.17 } }, -- central arena
    { 47, 12, 12, 18, color = { 0.17, 0.20, 0.23 } }, -- storage / gas mart (east)
    { 3, 3, 12, 9, color = { 0.21, 0.17, 0.17 } },    -- north-west room
    { 20, 3, 14, 7, color = { 0.19, 0.18, 0.21 } },   -- north room
    { 40, 3, 19, 6, color = { 0.21, 0.20, 0.15 } },   -- north-east room
    { 3, 31, 14, 11, color = { 0.17, 0.19, 0.20 } },  -- south-west room
    { 22, 34, 18, 8, color = { 0.21, 0.18, 0.15 } },  -- south room
    { 46, 34, 13, 8, color = { 0.18, 0.17, 0.20 } },  -- south-east room
}

local CORRIDORS = {
    { 15, 20, 5, 4 }, { 42, 20, 5, 4 },                  -- start - arena - mart
    { 7, 12, 3, 5 }, { 7, 27, 3, 4 },                    -- start - west rooms
    { 25, 10, 4, 4 }, { 29, 30, 4, 4 },                  -- arena - north / south
    { 51, 9, 4, 3 }, { 51, 30, 4, 4 },                   -- mart - east rooms
    { 15, 5, 5, 3 }, { 34, 5, 6, 3 },                    -- northern passage
    { 17, 36, 5, 3 }, { 40, 36, 6, 3 },                  -- southern passage
}

local CRATES = {
    { 25, 18, 2, 2 }, { 35, 18, 2, 2 }, { 25, 24, 2, 2 }, { 35, 24, 2, 2 }, -- arena cover
    { 50, 15, 6, 1 }, { 50, 18, 6, 1 }, { 50, 25, 6, 1 }, { 50, 28, 4, 1 }, -- mart shelves
    { 4, 18, 2, 1 }, { 12, 25, 2, 1 },
    { 11, 4, 2, 2 }, { 30, 4, 2, 1 }, { 48, 5, 3, 1 },
    { 11, 34, 2, 2 }, { 28, 38, 3, 1 }, { 50, 37, 2, 2 },
}

local PLAYER_SPAWN = { 8, 21 }
local ZOMBIE_SPAWNS = {
    { 4, 4 }, { 13, 10 }, { 21, 4 }, { 32, 8 }, { 42, 4 }, { 57, 7 },
    { 22, 15 }, { 40, 15 }, { 22, 28 }, { 40, 28 },
    { 57, 13 }, { 48, 22 }, { 57, 28 },
    { 4, 40 }, { 15, 32 }, { 24, 40 }, { 38, 35 }, { 47, 40 }, { 57, 35 },
}

-- Neighbor offsets: the first 4 are orthogonal, the last 4 are diagonal.
local NEIGHBOR_X = { 1, -1, 0, 0, 1, 1, -1, -1 }
local NEIGHBOR_Y = { 0, 0, 1, -1, 1, -1, 1, -1 }

local tiles = {}        -- tile type per index
local floorColors = {}  -- floor color per index
local flowDistance = {} -- walking distance to the player, in tiles
local queue = {}        -- BFS queue, reused between searches
local flowTarget = nil  -- tile index the flow field currently leads to

local Map = {
    width = COLS * TILE_SIZE,
    height = ROWS * TILE_SIZE,
    spawnPoints = {}, -- zombie spawn positions in world coordinates
}

---------------------------------------------------------------------------
-- Construction
---------------------------------------------------------------------------

local function tileIndex(tx, ty)
    return ty * COLS + tx + 1
end

local function tileCenter(tx, ty)
    return (tx + 0.5) * TILE_SIZE, (ty + 0.5) * TILE_SIZE
end

local function fillRect(rect, tileType, color)
    for ty = rect[2], rect[2] + rect[4] - 1 do
        for tx = rect[1], rect[1] + rect[3] - 1 do
            local index = tileIndex(tx, ty)
            tiles[index] = tileType
            floorColors[index] = color
        end
    end
end

function Map.load()
    fillRect({ 0, 0, COLS, ROWS }, WALL)
    for _, corridor in ipairs(CORRIDORS) do fillRect(corridor, FLOOR, COLOR_CORRIDOR) end
    for _, room in ipairs(ROOMS) do fillRect(room, FLOOR, room.color) end
    for _, crate in ipairs(CRATES) do fillRect(crate, CRATE) end

    Map.playerX, Map.playerY = tileCenter(PLAYER_SPAWN[1], PLAYER_SPAWN[2])
    for i, spawn in ipairs(ZOMBIE_SPAWNS) do
        local x, y = tileCenter(spawn[1], spawn[2])
        Map.spawnPoints[i] = { x = x, y = y }
    end
end

---------------------------------------------------------------------------
-- Collision
---------------------------------------------------------------------------

function Map.isSolidAt(x, y)
    local tx, ty = math.floor(x / TILE_SIZE), math.floor(y / TILE_SIZE)
    if tx < 0 or ty < 0 or tx >= COLS or ty >= ROWS then return true end
    return tiles[tileIndex(tx, ty)] ~= FLOOR
end

-- Testing the 4 corners is enough because every box is smaller than a tile.
local function boxHitsWall(x, y, half)
    return Map.isSolidAt(x - half, y - half) or Map.isSolidAt(x + half, y - half)
        or Map.isSolidAt(x - half, y + half) or Map.isSolidAt(x + half, y + half)
end

-- Moves one coordinate back so the box only touches the tile it ran into.
local function snapToTile(position, half, delta)
    if delta > 0 then
        return math.floor((position + half) / TILE_SIZE) * TILE_SIZE - half - SKIN
    end
    return (math.floor((position - half) / TILE_SIZE) + 1) * TILE_SIZE + half + SKIN
end

-- Axis-separated sliding collision: X and Y are moved and resolved one after
-- the other, so a wall only cancels the blocked axis and the box keeps sliding
-- along the other one. Requires steps shorter than one tile.
function Map.moveBox(x, y, half, dx, dy)
    local newX = x + dx
    if dx ~= 0 and boxHitsWall(newX, y, half) then
        newX = snapToTile(newX, half, dx)
    end

    local newY = y + dy
    if dy ~= 0 and boxHitsWall(newX, newY, half) then
        newY = snapToTile(newY, half, dy)
    end
    return newX, newY
end

---------------------------------------------------------------------------
-- Pathfinding
---------------------------------------------------------------------------

-- Flow field: one breadth-first search starting at the player gives every floor
-- tile its distance to the player. All zombies share the result, so the cost
-- does not grow with the horde. It only reruns when the player changes tile.
function Map.updateFlowField(targetX, targetY)
    local start = tileIndex(math.floor(targetX / TILE_SIZE), math.floor(targetY / TILE_SIZE))
    if start == flowTarget then return end
    flowTarget = start

    for i = 1, COLS * ROWS do flowDistance[i] = math.huge end
    flowDistance[start] = 0
    queue[1] = start
    local head, tail = 1, 1

    while head <= tail do
        local current = queue[head]
        head = head + 1
        for i = 1, 4 do
            -- The map border is always wall, so neighbors stay inside the grid.
            local neighbor = current + NEIGHBOR_X[i] + NEIGHBOR_Y[i] * COLS
            if tiles[neighbor] == FLOOR and flowDistance[neighbor] == math.huge then
                flowDistance[neighbor] = flowDistance[current] + 1
                tail = tail + 1
                queue[tail] = neighbor
            end
        end
    end
end

-- Center of the neighboring tile that is closest to the player.
local function nextFlowTile(x, y)
    local tx, ty = math.floor(x / TILE_SIZE), math.floor(y / TILE_SIZE)
    local index = tileIndex(tx, ty)
    local bestDistance, bestX, bestY = flowDistance[index], tx, ty

    for i = 1, 8 do
        local ox, oy = NEIGHBOR_X[i], NEIGHBOR_Y[i]
        local distance = flowDistance[index + ox + oy * COLS]
        -- A diagonal step needs both tiles beside it free (no corner cutting).
        local cutsCorner = tiles[index + ox] ~= FLOOR or tiles[index + oy * COLS] ~= FLOOR
        if distance < bestDistance and not (i > 4 and cutsCorner) then
            bestDistance, bestX, bestY = distance, tx + ox, ty + oy
        end
    end
    return tileCenter(bestX, bestY)
end

-- True if a box can travel in a straight line between the points.
local function hasClearPath(x1, y1, x2, y2, half)
    local distance = math.sqrt(Utils.distSq(x1, y1, x2, y2))
    local steps = math.ceil(distance / PATH_SAMPLE_STEP)
    for i = 1, steps do
        local t = i / steps
        if boxHitsWall(x1 + (x2 - x1) * t, y1 + (y2 - y1) * t, half) then return false end
    end
    return true
end

-- Point a chaser should walk to: the player itself when the way is clear,
-- otherwise the next tile of the flow field.
function Map.chasePoint(x, y, half, targetX, targetY)
    local index = tileIndex(math.floor(x / TILE_SIZE), math.floor(y / TILE_SIZE))
    local inRange = Utils.distSq(x, y, targetX, targetY) < DIRECT_CHASE_RANGE * DIRECT_CHASE_RANGE
    if index == flowTarget or (inRange and hasClearPath(x, y, targetX, targetY, half)) then
        return targetX, targetY
    end
    return nextFlowTile(x, y)
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------

local function drawTile(tx, ty)
    local x, y = tx * TILE_SIZE, ty * TILE_SIZE
    local index = tileIndex(tx, ty)
    local tile = tiles[index]

    if tile == FLOOR then
        love.graphics.setColor(floorColors[index])
        love.graphics.rectangle("fill", x, y, TILE_SIZE, TILE_SIZE)
        if (tx + ty) % 2 == 0 then
            love.graphics.setColor(COLOR_GRID)
            love.graphics.rectangle("fill", x, y, TILE_SIZE, TILE_SIZE)
        end
    elseif tile == CRATE then
        love.graphics.setColor(COLOR_CRATE_EDGE)
        love.graphics.rectangle("fill", x, y, TILE_SIZE, TILE_SIZE)
        love.graphics.setColor(COLOR_CRATE)
        love.graphics.rectangle("fill", x + 1, y + 1, TILE_SIZE - 2, TILE_SIZE - 4)
    else
        love.graphics.setColor(COLOR_WALL_TOP)
        love.graphics.rectangle("fill", x, y, TILE_SIZE, TILE_SIZE)
        -- Walls with open floor below show a darker front face.
        if ty < ROWS - 1 and tiles[index + COLS] ~= WALL then
            love.graphics.setColor(COLOR_WALL_FACE)
            love.graphics.rectangle("fill", x, y + TILE_SIZE - WALL_FACE_HEIGHT, TILE_SIZE, WALL_FACE_HEIGHT)
        end
    end
end

-- Draws only the tiles inside the given view rectangle.
function Map.draw(viewX, viewY, viewW, viewH)
    local firstCol = math.max(0, math.floor(viewX / TILE_SIZE))
    local firstRow = math.max(0, math.floor(viewY / TILE_SIZE))
    local lastCol = math.min(COLS - 1, math.floor((viewX + viewW) / TILE_SIZE))
    local lastRow = math.min(ROWS - 1, math.floor((viewY + viewH) / TILE_SIZE))

    for ty = firstRow, lastRow do
        for tx = firstCol, lastCol do
            drawTile(tx, ty)
        end
    end

    love.graphics.setColor(COLOR_SPAWN)
    for _, spawn in ipairs(Map.spawnPoints) do
        love.graphics.circle("fill", spawn.x, spawn.y, TILE_SIZE / 2)
    end
end

return Map
