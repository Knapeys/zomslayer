-- Pickup class (metatable-based): weapons, medkits, ammo and the Combat Stim.
-- Every pickup has a fixed place and reappears some time after it was taken.

local Utils = require("src.utils")
local Map = require("src.map")
local Player = require("src.player")
local Sprite = require("src.sprite")
local Audio = require("src.audio")

local MEDKIT_HEALTH = 35
local SHOTGUN_AMMO = 12
local SMG_AMMO = 45

local PICKUP_RADIUS = 7
local RESPAWN_MIN, RESPAWN_MAX = 25, 30 -- seconds
local BOB_SPEED, BOB_HEIGHT = 3.5, 1.5
local HOVER_HEIGHT = 3

-- Weapon pickups reuse the image of the weapon. The returned table contains a
-- closure: apply remembers the weapon name it was created with.
local function weaponType(name)
    return {
        weapon = name,
        glow = { 1, 0.6, 0.15 },
        apply = function(player) return player:giveWeapon(name) end,
    }
end

-- apply(player) returns false if the item is useless right now. It then stays
-- on the ground instead of being wasted.
local TYPES = {
    weapon_shotgun = weaponType("shotgun"),
    weapon_smg = weaponType("smg"),
    medkit = {
        glow = { 0.95, 0.3, 0.3 },
        apply = function(player) return player:heal(MEDKIT_HEALTH) end,
        pixels = {
            "...kkkkk...",
            "...k...k...",
            "kkkkkkkkkkk",
            "kwwwwrwwwwk",
            "kwwwwrwwwwk",
            "kwwrrrrrwwk",
            "kwwwwrwwwwk",
            "kwwwwrwwwwk",
            "kkkkkkkkkkk",
        },
    },
    ammo = {
        glow = { 0.4, 0.9, 0.4 },
        apply = function(player)
            local tookShells = player:addAmmo("shotgun", SHOTGUN_AMMO)
            local tookRounds = player:addAmmo("smg", SMG_AMMO)
            return tookShells or tookRounds
        end,
        pixels = {
            ".kkk.kkk.kkk",
            ".kyk.kyk.kyk",
            "kkykkkykkkyk",
            "kGGGGGGGGGGk",
            "kGyyyyyyyyGk",
            "kGyyyyyyyyGk",
            "kGGGGGGGGGGk",
            "kkkkkkkkkkkk",
        },
    },
    stim = {
        sound = "stim",
        glow = { 1, 0.1, 0.25 },
        apply = function(player) return player:giveStim() end,
        pixels = {
            "..........kk.",
            ".........klk.",
            ".......kklk..",
            "......krrkk..",
            ".....krwrrk..",
            "....krwrrk...",
            "...krwrrk....",
            "..kkrrrk.....",
            ".kllkkk......",
            "kllkk........",
            "kkk..........",
        },
    },
}

-- Places as { type, column, row } in map tiles
local PLACES = {
    { "weapon_shotgun", 31, 21 }, { "weapon_shotgun", 6, 7 }, -- arena, north-west
    { "weapon_smg", 53, 21 }, { "weapon_smg", 8, 37 },        -- gas mart, south-west
    { "medkit", 13, 18 }, { "medkit", 24, 6 }, { "medkit", 55, 5 }, { "medkit", 25, 36 },
    { "ammo", 22, 21 }, { "ammo", 39, 27 }, { "ammo", 56, 16 }, { "ammo", 14, 39 },
    { "ammo", 36, 7 }, { "ammo", 55, 39 },
    { "stim", 43, 6 }, { "stim", 36, 38 }, { "stim", 4, 25 },
}

local Pickup = {}
Pickup.__index = Pickup

local pickups = {}
local time = 0 -- drives the bobbing animation

function Pickup.new(typeName, x, y)
    return setmetatable({
        type = TYPES[typeName],
        x = x,
        y = y,
        respawnTimer = 0, -- 0 while the item lies on the map
    }, Pickup)
end

function Pickup:update(dt, player)
    if self.respawnTimer > 0 then
        self.respawnTimer = math.max(0, self.respawnTimer - dt)
    elseif Utils.boxesOverlap(self.x, self.y, PICKUP_RADIUS, player.x, player.y, player.radius)
        and self.type.apply(player) then
        self.respawnTimer = love.math.random(RESPAWN_MIN, RESPAWN_MAX)
        Audio.play(self.type.sound or "pickup")
    end
end

function Pickup:draw()
    if self.respawnTimer > 0 then return end
    local image, glow = self.type.image, self.type.glow

    love.graphics.setColor(glow[1], glow[2], glow[3], 0.25)
    love.graphics.ellipse("fill", self.x, self.y + PICKUP_RADIUS, PICKUP_RADIUS + 2, 4)
    love.graphics.setColor(glow[1], glow[2], glow[3], 0.8)
    love.graphics.ellipse("line", self.x, self.y + PICKUP_RADIUS, PICKUP_RADIUS + 2, 4)

    -- The x position shifts the phase, so the items do not move in unison.
    local bob = math.sin(time * BOB_SPEED + self.x) * BOB_HEIGHT
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(image, self.x, self.y - HOVER_HEIGHT + bob, 0, 1, 1,
        math.floor(image:getWidth() / 2), math.floor(image:getHeight() / 2))
end

-- Needs Player.load() first, because it creates the weapon images.
function Pickup.load()
    for _, kind in pairs(TYPES) do
        kind.image = kind.weapon and Player.WEAPONS[kind.weapon].image or Sprite.fromPixels(kind.pixels)
    end
    for i, place in ipairs(PLACES) do
        pickups[i] = Pickup.new(place[1], Map.tileCenter(place[2], place[3]))
    end
end

function Pickup.reset()
    for _, pickup in ipairs(pickups) do pickup.respawnTimer = 0 end
end

function Pickup.updateAll(dt, player)
    time = time + dt
    for _, pickup in ipairs(pickups) do pickup:update(dt, player) end
end

function Pickup.drawAll()
    for _, pickup in ipairs(pickups) do pickup:draw() end
end

return Pickup
