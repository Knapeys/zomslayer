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

/*
MIT License

Copyright (c) 2026 cktyakup, Knapeys

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
*/
