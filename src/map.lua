-- Tilemap: room layout, wall collision and flow-field pathfinding.
-- Tile coordinates start at 0 and are stored in flat arrays (see tileIndex).

local Utils = require("src.utils")

local TILE_SIZE = 16
local COLS, ROWS = 60, 43

local FLOOR, WALL, OBSTACLE = 0, 1, 2

local SKIN = 0.01               -- tiny gap kept between a box and a wall
local DIRECT_CHASE_RANGE = 220  -- max distance for walking straight at the player
local PATH_SAMPLE_STEP = 8      -- spacing of the samples in hasClearPath

local ASSET_PATH = "assets/gas_station/"
local DECOR_SEED = 7            -- fixed seed, so the map looks the same every run
local PLAIN_TILE_CHANCE = 0.8   -- chance of the first, undamaged floor variant
local DIRT_NOISE_SCALE = 0.23   -- smaller values give larger dirt patches
local DIRT_NOISE_LIMIT = 0.62   -- higher values give fewer dirt patches

-- Tints darken the art. Concrete is much brighter than the other floors.
local TINT_FLOOR = { 0.95, 0.92, 0.95 }
local TINT_FLOOR_CONCRETE = { 0.62, 0.6, 0.62 }
local TINT_WALL = { 0.25, 0.24, 0.29 }
local TINT_DECAL = { 0.7, 0.7, 0.7 }
local COLOR_WALL_EDGE = { 0.05, 0.05, 0.07 }
local WALL_EDGE_WIDTH = 2

-- Blood splatters. intensity 1 is a normal kill, see Map.addBloodSplatter.
local BLOOD_DROPS = 40    -- number of drops
local BLOOD_SPREAD = 5    -- standard deviation of the drop positions, in pixels
local BLOOD_FLATTEN = 0.7 -- the ground is seen at an angle
local BLOOD_MAX_SIZE = 3
local BLOOD_COLORS = { { 0.30, 0.02, 0.04 }, { 0.38, 0.03, 0.05 }, { 0.22, 0.01, 0.03 } }

-- Floor variants as { column, row } in tiles/ground_basic.png. The first one is
-- the most common, the others add detail.
local FLOORS = {
    grass = { { 0, 0 }, { 1, 0 }, { 2, 0 }, { 3, 0 } },
    dirt = { { 4, 0 }, { 5, 0 }, { 0, 1 }, { 1, 1 } },
    asphalt = { { 2, 1 }, { 3, 1 }, { 4, 1 }, { 5, 1 }, { 0, 3 }, { 1, 3 } },
    concrete = { tint = TINT_FLOOR_CONCRETE, { 0, 2 }, { 1, 2 }, { 2, 2 }, { 3, 2 } },
    sidewalk = { tint = TINT_FLOOR_CONCRETE, { 4, 2 }, { 5, 2 } },
}

-- The map starts as solid wall. Rooms and corridors are carved out of it.
-- All rectangles are { x, y, width, height } in tiles.
-- floor is a key of FLOORS, or "wang" for asphalt with dirt patches.
local ROOMS = {
    { 3, 17, 12, 10, floor = "concrete" },      -- starting room (west)
    { 20, 14, 22, 16, floor = "wang" },         -- central arena
    { 47, 12, 12, 18, floor = "sidewalk" },     -- storage / gas mart (east)
    { 3, 3, 12, 9, floor = "dirt" },            -- north-west room
    { 20, 3, 14, 7, floor = "concrete" },       -- north room
    { 40, 3, 19, 6, floor = "grass" },          -- north-east room
    { 3, 31, 14, 11, floor = "grass" },         -- south-west room
    { 22, 34, 18, 8, floor = "dirt" },          -- south room
    { 46, 34, 13, 8, floor = "asphalt" },       -- south-east room
}

local CORRIDORS = {
    { 15, 20, 5, 4 }, { 42, 20, 5, 4 },                  -- start - arena - mart
    { 7, 12, 3, 5 }, { 7, 27, 3, 4 },                    -- start - west rooms
    { 25, 10, 4, 4 }, { 29, 30, 4, 4 },                  -- arena - north / south
    { 51, 9, 4, 3 }, { 51, 30, 4, 4 },                   -- mart - east rooms
    { 15, 5, 5, 3 }, { 34, 5, 6, 3 },                    -- northern passage
    { 17, 36, 5, 3 }, { 40, 36, 6, 3 },                  -- southern passage
}

-- Obstacles block movement and bullets. prop is an image in props/, repeated to
-- fill the rectangle (barricade_wood and barrier_concrete are 2 tiles wide).
local OBSTACLES = {
    { 25, 18, 2, 2, prop = "crate" }, { 35, 18, 2, 2, prop = "barrel_rusty" },        -- arena cover
    { 25, 24, 2, 2, prop = "barrel_toxic" }, { 35, 24, 2, 2, prop = "crate" },
    { 50, 15, 6, 1, prop = "crate" }, { 50, 18, 6, 1, prop = "barricade_wood" },      -- mart shelves
    { 50, 25, 6, 1, prop = "barrel_rusty" }, { 50, 28, 4, 1, prop = "barricade_wood" },
    { 4, 18, 2, 1, prop = "crate" }, { 12, 25, 2, 1, prop = "barricade_wood" },       -- starting room
    { 11, 4, 2, 2, prop = "barrel_toxic" }, { 30, 4, 2, 1, prop = "barricade_wood" }, -- northern rooms
    { 48, 5, 3, 1, prop = "crate" },
    { 11, 34, 2, 2, prop = "crate" }, { 28, 38, 3, 1, prop = "barrel_rusty" },        -- southern rooms
    { 50, 37, 2, 2, prop = "barrel_toxic" },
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
local flowDistance = {} -- walking distance to the player, in tiles
local queue = {}        -- BFS queue, reused between searches
local flowTarget = nil  -- tile index the flow field currently leads to
local cleanCanvas       -- the map without blood, drawn once by renderCleanMap
local canvas            -- the visible map: a copy of cleanCanvas plus all blood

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
Map.tileCenter = tileCenter

local function fillRect(rect, tileType)
    for ty = rect[2], rect[2] + rect[4] - 1 do
        for tx = rect[1], rect[1] + rect[3] - 1 do
            tiles[tileIndex(tx, ty)] = tileType
        end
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

local function loadImage(path)
    return love.graphics.newImage(ASSET_PATH .. path)
end

-- Points a quad at one tile of a tileset and draws it on the given map tile.
local function drawTile(image, quad, column, row, tx, ty)
    quad:setViewport(column * TILE_SIZE, row * TILE_SIZE, TILE_SIZE, TILE_SIZE)
    love.graphics.draw(image, quad, tx * TILE_SIZE, ty * TILE_SIZE)
end

local function drawFloor(rect, variants, image, random)
    local quad = love.graphics.newQuad(0, 0, TILE_SIZE, TILE_SIZE, image)
    love.graphics.setColor(variants.tint or TINT_FLOOR)
    for ty = rect[2], rect[2] + rect[4] - 1 do
        for tx = rect[1], rect[1] + rect[3] - 1 do
            local plain = random:random() < PLAIN_TILE_CHANCE
            local variant = variants[plain and 1 or random:random(#variants)]
            drawTile(image, quad, variant[1], variant[2], tx, ty)
        end
    end
end

-- 1 if the tile corner is asphalt, 0 if it lies in a dirt patch.
local function asphaltCorner(cornerX, cornerY)
    local noise = love.math.noise(cornerX * DIRT_NOISE_SCALE, cornerY * DIRT_NOISE_SCALE)
    return noise < DIRT_NOISE_LIMIT and 1 or 0
end

-- Wang tiles: the terrain is chosen per tile corner and the 4 corners together
-- form a 4-bit index into the 4x4 tileset. Neighboring tiles share corners, so
-- the dirt and asphalt edges always line up.
local function drawWangFloor(rect, image)
    local quad = love.graphics.newQuad(0, 0, TILE_SIZE, TILE_SIZE, image)
    love.graphics.setColor(TINT_FLOOR)
    for ty = rect[2], rect[2] + rect[4] - 1 do
        for tx = rect[1], rect[1] + rect[3] - 1 do
            local index = asphaltCorner(tx, ty) + asphaltCorner(tx + 1, ty) * 2
                + asphaltCorner(tx, ty + 1) * 4 + asphaltCorner(tx + 1, ty + 1) * 8
            drawTile(image, quad, index % 4, math.floor(index / 4), tx, ty)
        end
    end
end

local function drawFloors(random)
    local ground = loadImage("tiles/ground_basic.png")
    local wang = loadImage("tiles/wang_dirt_asphalt.png")
    for _, corridor in ipairs(CORRIDORS) do drawFloor(corridor, FLOORS.asphalt, ground, random) end
    for _, room in ipairs(ROOMS) do
        if room.floor == "wang" then
            drawWangFloor(room, wang)
        else
            drawFloor(room, FLOORS[room.floor], ground, random)
        end
    end
end

local function isWall(tx, ty)
    if tx < 0 or ty < 0 or tx >= COLS or ty >= ROWS then return true end
    return tiles[tileIndex(tx, ty)] == WALL
end

-- Dark outline on every side of a wall tile that borders open floor.
local function drawWallEdges(tx, ty)
    local x, y = tx * TILE_SIZE, ty * TILE_SIZE
    local far = TILE_SIZE - WALL_EDGE_WIDTH
    love.graphics.setColor(COLOR_WALL_EDGE)
    if not isWall(tx, ty - 1) then love.graphics.rectangle("fill", x, y, TILE_SIZE, WALL_EDGE_WIDTH) end
    if not isWall(tx, ty + 1) then love.graphics.rectangle("fill", x, y + far, TILE_SIZE, WALL_EDGE_WIDTH) end
    if not isWall(tx - 1, ty) then love.graphics.rectangle("fill", x, y, WALL_EDGE_WIDTH, TILE_SIZE) end
    if not isWall(tx + 1, ty) then love.graphics.rectangle("fill", x + far, y, WALL_EDGE_WIDTH, TILE_SIZE) end
end

-- Walls are dark concrete. Where the floor lies south of a wall its front is
-- visible and covered with concrete barriers (2 tiles wide, drawn as 2 halves).
local function drawWalls()
    local concrete = loadImage("tiles/block_concrete_on_grass.png")
    local barrier = loadImage("props/barrier_concrete.png")
    local concreteQuad = love.graphics.newQuad(0, 0, TILE_SIZE, TILE_SIZE, concrete)
    local barrierQuad = love.graphics.newQuad(0, 0, TILE_SIZE, TILE_SIZE, barrier)

    for ty = 0, ROWS - 1 do
        local frontTiles = 0 -- length of the current run of visible wall fronts
        for tx = 0, COLS - 1 do
            if isWall(tx, ty) then
                love.graphics.setColor(TINT_WALL)
                drawTile(concrete, concreteQuad, 1, 1, tx, ty) -- center of the 3x3 block
                drawWallEdges(tx, ty)
            end
            if isWall(tx, ty) and not isWall(tx, ty + 1) then
                love.graphics.setColor(1, 1, 1)
                drawTile(barrier, barrierQuad, frontTiles % 2, 0, tx, ty)
                frontTiles = frontTiles + 1
            else
                frontTiles = 0
            end
        end
    end
end

local function drawObstacles()
    love.graphics.setColor(1, 1, 1)
    for _, rect in ipairs(OBSTACLES) do
        local image = loadImage("props/" .. rect.prop .. ".png")
        for ty = rect[2], rect[2] + rect[4] - 1 do
            for tx = rect[1], rect[1] + rect[3] - 1, image:getWidth() / TILE_SIZE do
                love.graphics.draw(image, tx * TILE_SIZE, ty * TILE_SIZE)
            end
        end
    end
end

-- Blood stains mark the places where zombies appear.
local function drawSpawnDecals(random)
    local decals = loadImage("decals/ground_decals.png")
    local quad = love.graphics.newQuad(0, 0, TILE_SIZE, TILE_SIZE, decals)
    local bloodVariants = decals:getWidth() / TILE_SIZE -- the first row is all blood
    love.graphics.setColor(TINT_DECAL)
    for _, spawn in ipairs(ZOMBIE_SPAWNS) do
        drawTile(decals, quad, random:random(bloodVariants) - 1, 0, spawn[1], spawn[2])
    end
end

-- Walls and floors never change, so they are painted once into a canvas. Each
-- frame then needs a single draw call instead of one per tile.
local function renderCleanMap()
    local random = love.math.newRandomGenerator(DECOR_SEED)
    cleanCanvas = love.graphics.newCanvas(Map.width, Map.height)
    love.graphics.setCanvas(cleanCanvas)
    drawFloors(random)
    drawSpawnDecals(random)
    drawWalls()
    drawObstacles()
    love.graphics.setCanvas()
end

-- Removes all blood by copying the clean map over the visible one.
function Map.clearBlood()
    love.graphics.setCanvas(canvas)
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(cleanCanvas)
    love.graphics.setCanvas()
end

-- Paints blood permanently into the map canvas. The stains become part of the
-- map image, so any number of them costs nothing when the map is drawn.
function Map.addBloodSplatter(x, y, intensity)
    local spread = BLOOD_SPREAD * math.sqrt(intensity)
    love.graphics.setCanvas(canvas)
    for _ = 1, math.ceil(BLOOD_DROPS * intensity) do
        local size = love.math.random(BLOOD_MAX_SIZE)
        local dropX = math.floor(love.math.randomNormal(spread, x))
        local dropY = math.floor(love.math.randomNormal(spread * BLOOD_FLATTEN, y))
        -- Only drops that lie completely on the floor, never on walls or crates
        local far = size - 1
        if not (Map.isSolidAt(dropX, dropY) or Map.isSolidAt(dropX + far, dropY)
            or Map.isSolidAt(dropX, dropY + far) or Map.isSolidAt(dropX + far, dropY + far)) then
            love.graphics.setColor(BLOOD_COLORS[love.math.random(#BLOOD_COLORS)])
            love.graphics.rectangle("fill", dropX, dropY, size, size)
        end
    end
    love.graphics.setCanvas()
end

function Map.draw()
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(canvas)
end

---------------------------------------------------------------------------
-- Loading
---------------------------------------------------------------------------

function Map.load()
    fillRect({ 0, 0, COLS, ROWS }, WALL)
    for _, corridor in ipairs(CORRIDORS) do fillRect(corridor, FLOOR) end
    for _, room in ipairs(ROOMS) do fillRect(room, FLOOR) end
    for _, obstacle in ipairs(OBSTACLES) do fillRect(obstacle, OBSTACLE) end

    Map.playerX, Map.playerY = tileCenter(PLAYER_SPAWN[1], PLAYER_SPAWN[2])
    for i, spawn in ipairs(ZOMBIE_SPAWNS) do
        local x, y = tileCenter(spawn[1], spawn[2])
        Map.spawnPoints[i] = { x = x, y = y }
    end
    renderCleanMap()
    canvas = love.graphics.newCanvas(Map.width, Map.height)
    Map.clearBlood()
end

return Map
