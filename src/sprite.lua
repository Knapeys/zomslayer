-- Animated character sheets: a PNG plus a JSON file describing its rows.
-- Every sheet is loaded once and shared by all entities that use it.

local CHARACTER_PATH = "assets/survivors_zombies/characters/"

-- Above 1 means looking sideways wins on diagonals. This stops characters that
-- walk at exactly 45 degrees from flickering between two directions.
local SIDEWAYS_BIAS = 1.1

local SHADOW_COLOR = { 0, 0, 0, 0.35 }

-- Colors of the pixel patterns used by Sprite.fromPixels. "." is transparent.
local PIXEL_COLORS = {
    k = { 0.06, 0.05, 0.08 }, -- outline
    d = { 0.25, 0.25, 0.30 }, -- dark metal
    g = { 0.45, 0.45, 0.50 }, -- metal
    l = { 0.72, 0.72, 0.76 }, -- bright metal
    b = { 0.42, 0.24, 0.12 }, -- wood
    B = { 0.62, 0.38, 0.18 }, -- bright wood
    w = { 0.95, 0.93, 0.86 }, -- white
    r = { 0.85, 0.14, 0.12 }, -- red
    G = { 0.24, 0.42, 0.26 }, -- green
    o = { 1.00, 0.50, 0.10 }, -- orange
    y = { 1.00, 0.85, 0.30 }, -- yellow
}

-- Blends the sprite towards a flat color (flash.a = strength) but keeps its shape.
local FLASH_SHADER = [[
    uniform vec4 flash;
    vec4 effect(vec4 color, Image texture, vec2 uv, vec2 screenPosition) {
        vec4 pixel = Texel(texture, uv);
        return vec4(mix(pixel.rgb, flash.rgb, flash.a), pixel.a) * color;
    }
]]

local Sprite = {}
Sprite.__index = Sprite

local cache = {} -- loaded sheets by character name
local flashShader

---------------------------------------------------------------------------
-- JSON parsing
---------------------------------------------------------------------------

-- Tiny recursive parser for the JSON subset used by the sheets: objects, strings
-- and numbers. "()" in a pattern captures the position where the match ended,
-- so each function returns the parsed value and the position to continue from.
local parseValue

local function parseObject(text, position)
    local object = {}
    local emptyEnd = text:match("^{%s*}()", position)
    if emptyEnd then return object, emptyEnd end

    local separator
    position = position + 1 -- skip "{"
    repeat
        local key, valueStart = text:match('^%s*"([^"]*)"%s*:%s*()', position)
        if not key then error("JSON: expected a key at position " .. position) end
        object[key], position = parseValue(text, valueStart)

        local nextPosition
        separator, nextPosition = text:match("^%s*([,}])()", position)
        if not separator then error("JSON: expected ',' or '}' at position " .. position) end
        position = nextPosition
    until separator == "}"
    return object, position
end

function parseValue(text, position)
    if text:sub(position, position) == "{" then return parseObject(text, position) end

    local str, stringEnd = text:match('^"([^"]*)"()', position)
    if str then return str, stringEnd end

    local number, numberEnd = text:match("^(-?[%d.]+)()", position)
    if number then return tonumber(number), numberEnd end

    error("JSON: unsupported value at position " .. position)
end

---------------------------------------------------------------------------
-- Loading
---------------------------------------------------------------------------

-- Cuts one sheet row into quads, e.g. { fps = 6, [1] = quad, [2] = quad, ... }.
local function buildClip(data, row, frameCount, fps, image)
    local clip = { fps = fps }
    for frame = 1, frameCount do
        clip[frame] = love.graphics.newQuad((frame - 1) * data.frame_width, row * data.frame_height,
            data.frame_width, data.frame_height, image)
    end
    return clip
end

-- Returns the (cached) sheet of a character such as "survivor_jake".
function Sprite.load(name)
    if cache[name] then return cache[name] end
    flashShader = flashShader or love.graphics.newShader(FLASH_SHADER)

    local text = assert(love.filesystem.read(CHARACTER_PATH .. name .. ".json"))
    local data = parseValue(text, text:find("{", 1, true))
    local image = love.graphics.newImage(CHARACTER_PATH .. data.image)

    -- "walk_down" becomes clips.walk.down. Rows without a direction are not used.
    local clips = {}
    for animation, info in pairs(data.animations) do
        local action, direction = animation:match("^(%a+)_(%a+)$")
        if action then
            local clip = buildClip(data, info.row, info.frames, data.fps[action], image)
            if action == "walk" then clip[4] = clip[2] end -- step cycle 0-1-2-1
            clips[action] = clips[action] or {}
            clips[action][direction] = clip
        end
    end

    cache[name] = setmetatable({
        image = image,
        clips = clips,
        width = data.frame_width,
        height = data.frame_height,
    }, Sprite)
    return cache[name]
end

-- Builds a small image from a list of strings with one character per pixel.
function Sprite.fromPixels(rows)
    local data = love.image.newImageData(#rows[1], #rows)
    for y, row in ipairs(rows) do
        for x = 1, #row do
            local color = PIXEL_COLORS[row:sub(x, x)]
            if color then data:setPixel(x - 1, y - 1, color[1], color[2], color[3], 1) end
        end
    end
    return love.graphics.newImage(data)
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------

-- The sheets show upright characters, so they are never rotated: the angle
-- selects one of the four drawn directions instead.
function Sprite.directionFromAngle(angle)
    local dx, dy = math.cos(angle), math.sin(angle)
    if math.abs(dx) * SIDEWAYS_BIAS > math.abs(dy) then
        return dx > 0 and "right" or "left"
    end
    return dy > 0 and "down" or "up"
end

-- Draws one animation frame with the feet at (x, feetY).
-- flashColor is optional and tints the sprite for hit feedback.
function Sprite:draw(action, direction, time, x, feetY, scale, flashColor)
    local clip = self.clips[action][direction]
    local quad = clip[math.floor(time * clip.fps) % #clip + 1]

    love.graphics.setColor(SHADOW_COLOR)
    love.graphics.ellipse("fill", x, feetY - 1, self.width * scale * 0.36, self.height * scale * 0.16)

    if flashColor then
        flashShader:send("flash", flashColor)
        love.graphics.setShader(flashShader)
    end
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(self.image, quad, x, feetY, 0, scale, scale, self.width / 2, self.height)
    if flashColor then love.graphics.setShader() end
end

return Sprite
