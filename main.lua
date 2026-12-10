-- ZomSlayer: entry point. Owns the game state and connects the modules.

love.graphics.setDefaultFilter("nearest", "nearest")

local Camera = require("src.camera")
local Map = require("src.map")
local Player = require("src.player")
local Zombie = require("src.zombie")
local Bullet = require("src.bullet")
local Pickup = require("src.pickup")
local Effects = require("src.effects")
local Audio = require("src.audio")
local UI = require("src.ui")

local MAX_DT = 1 / 30 -- long frames are cut so nothing can jump through a wall
local FIRE_BUTTON = 1 -- left mouse button

local state   -- "playing" or "gameover"
local player
local elapsed -- survival time in seconds

local function reset()
    state = "playing"
    elapsed = 0
    player = Player.new(Map.playerX, Map.playerY)
    Zombie.reset()
    Bullet.reset()
    Pickup.reset()
    Effects.reset()
    Map.clearBlood()
    Camera.stopShake()
    Camera.follow(player.x, player.y, Map.width, Map.height)
end

local function aimAtMouse()
    player:aimAt(Camera.toWorld(love.mouse.getPosition()))
end

function love.load()
    love.graphics.setLineStyle("rough")
    love.mouse.setVisible(false)
    Map.load()
    Player.load()
    Pickup.load()
    Zombie.load()
    UI.load()
    Audio.load()
    reset()
end

function love.update(dt)
    dt = math.min(dt, MAX_DT)
    Camera.updateShake(dt) -- effects also finish on the Game Over screen
    Effects.updateAll(dt)
    Audio.setMusicBoost(state == "playing" and player:isStimmed())
    if state ~= "playing" then return end
    elapsed = elapsed + dt

    player:update(dt)
    Camera.follow(player.x, player.y, Map.width, Map.height)
    aimAtMouse()
    if love.mouse.isDown(FIRE_BUTTON) then player:shoot() end

    Pickup.updateAll(dt, player)
    Bullet.updateAll(dt)
    Zombie.updateAll(dt, player, elapsed)

    if player:isDead() then state = "gameover" end
end

function love.draw()
    Camera.attach()
    Map.draw()
    Effects.drawGround()
    Pickup.drawAll()
    Bullet.drawAll()
    Zombie.drawAll()
    player:draw()
    Effects.drawAir()
    Camera.detach()

    UI.drawHUD(player, Zombie.kills, elapsed, Zombie.threatLevel(elapsed))
    if state == "gameover" then UI.drawGameOver(Zombie.kills, elapsed) end
    UI.drawCrosshair(love.mouse.getPosition())
end

function love.keypressed(key)
    if key == "m" then Audio.toggleMute() end
    if state == "gameover" then
        if key == "r" then reset() end
        return
    end

    local slot = tonumber(key)
    if key == "r" then
        player:startReload()
    elseif slot then
        player:selectSlot(slot)
    end
end

function love.wheelmoved(_, y)
    if state == "playing" and y ~= 0 then player:cycleGun(y > 0 and -1 or 1) end
end

-- Catches clicks shorter than one frame; holding the button is handled in update.
function love.mousepressed(_, _, button)
    if button == FIRE_BUTTON and state == "playing" then
        aimAtMouse()
        player:shoot()
    end
end
