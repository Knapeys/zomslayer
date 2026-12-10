-- ZomSlayer: entry point. Owns the game state and connects the modules.

love.graphics.setDefaultFilter("nearest", "nearest")

local Camera = require("src.camera")
local Map = require("src.map")
local Player = require("src.player")
local Zombie = require("src.zombie")
local Bullet = require("src.bullet")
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
    Camera.follow(player.x, player.y, Map.width, Map.height)
end

local function aimAtMouse()
    player:aimAt(Camera.toWorld(love.mouse.getPosition()))
end

function love.load()
    love.graphics.setLineStyle("rough")
    love.mouse.setVisible(false)
    Map.load()
    UI.load()
    reset()
end

function love.update(dt)
    if state ~= "playing" then return end
    dt = math.min(dt, MAX_DT)
    elapsed = elapsed + dt

    player:update(dt)
    Camera.follow(player.x, player.y, Map.width, Map.height)
    aimAtMouse()
    if love.mouse.isDown(FIRE_BUTTON) then player:shoot() end

    Bullet.updateAll(dt)
    Zombie.updateAll(dt, player, elapsed)

    if player:isDead() then state = "gameover" end
end

function love.draw()
    Camera.attach()
    Map.draw(Camera.x, Camera.y, Camera.viewSize())
    Bullet.drawAll()
    Zombie.drawAll()
    player:draw()
    Camera.detach()

    UI.drawHUD(player, Zombie.kills, elapsed, Zombie.threatLevel(elapsed))
    if state == "gameover" then UI.drawGameOver(Zombie.kills, elapsed) end
    UI.drawCrosshair(love.mouse.getPosition())
end

function love.keypressed(key)
    if key == "r" and state == "gameover" then reset() end
end

-- Catches clicks shorter than one frame; holding the button is handled in update.
function love.mousepressed(_, _, button)
    if button == FIRE_BUTTON and state == "playing" then
        aimAtMouse()
        player:shoot()
    end
end
