-- Screen-space interface: HUD, crosshair, hit flash and Game Over overlay.

local MARGIN = 24
local BAR_WIDTH, BAR_HEIGHT = 260, 24
local BAR_BORDER = 3
local HURT_OVERLAY_ALPHA = 0.3
local CROSSHAIR_GAP, CROSSHAIR_SIZE = 5, 13

local COLOR_TEXT = { 0.92, 0.9, 0.85 }
local COLOR_MUTED = { 0.65, 0.63, 0.6 }
local COLOR_ACCENT = { 1, 0.5, 0.1 }
local COLOR_DANGER = { 0.85, 0.12, 0.1 }
local COLOR_PANEL = { 0.05, 0.05, 0.06, 0.85 }
local COLOR_OVERLAY = { 0.03, 0, 0, 0.75 }

local UI = {}

local smallFont, mediumFont, titleFont

function UI.load()
    smallFont = love.graphics.newFont(18)
    mediumFont = love.graphics.newFont(26)
    titleFont = love.graphics.newFont(88)
end

local function formatTime(seconds)
    return string.format("%02d:%02d", math.floor(seconds / 60), math.floor(seconds % 60))
end

local function printAligned(text, font, color, y, align)
    love.graphics.setFont(font)
    love.graphics.setColor(color)
    love.graphics.printf(text, MARGIN, y, love.graphics.getWidth() - 2 * MARGIN, align)
end

local function drawHealthBar(player)
    local ratio = player.health / player.maxHealth
    love.graphics.setColor(COLOR_PANEL)
    love.graphics.rectangle("fill", MARGIN - BAR_BORDER, MARGIN - BAR_BORDER,
        BAR_WIDTH + 2 * BAR_BORDER, BAR_HEIGHT + 2 * BAR_BORDER)
    love.graphics.setColor(COLOR_DANGER)
    love.graphics.rectangle("fill", MARGIN, MARGIN, BAR_WIDTH * ratio, BAR_HEIGHT)

    love.graphics.setFont(smallFont)
    love.graphics.setColor(COLOR_TEXT)
    love.graphics.printf(string.format("HP %d / %d", player.health, player.maxHealth),
        MARGIN, MARGIN + 1, BAR_WIDTH, "center")
end

function UI.drawHUD(player, kills, elapsed, threatLevel)
    if player.hurtTimer > 0 then
        love.graphics.setColor(0.8, 0, 0, HURT_OVERLAY_ALPHA * player:hurtRatio())
        love.graphics.rectangle("fill", 0, 0, love.graphics.getDimensions())
    end

    drawHealthBar(player)
    printAligned("KILLS " .. kills, mediumFont, COLOR_ACCENT, MARGIN - 4, "right")
    printAligned("TIME " .. formatTime(elapsed), smallFont, COLOR_TEXT, MARGIN + 30, "right")
    printAligned("THREAT " .. threatLevel, smallFont, COLOR_MUTED, MARGIN + 54, "right")
end

function UI.drawCrosshair(x, y)
    love.graphics.setColor(COLOR_ACCENT)
    love.graphics.setLineWidth(2)
    love.graphics.line(x - CROSSHAIR_SIZE, y, x - CROSSHAIR_GAP, y)
    love.graphics.line(x + CROSSHAIR_GAP, y, x + CROSSHAIR_SIZE, y)
    love.graphics.line(x, y - CROSSHAIR_SIZE, x, y - CROSSHAIR_GAP)
    love.graphics.line(x, y + CROSSHAIR_GAP, x, y + CROSSHAIR_SIZE)
    love.graphics.setLineWidth(1)
end

function UI.drawGameOver(kills, elapsed)
    local width, height = love.graphics.getDimensions()
    love.graphics.setColor(COLOR_OVERLAY)
    love.graphics.rectangle("fill", 0, 0, width, height)

    local centerY = height / 2
    printAligned("GAME OVER", titleFont, COLOR_DANGER, centerY - 150, "center")
    printAligned("Zombies killed: " .. kills, mediumFont, COLOR_TEXT, centerY - 20, "center")
    printAligned("Time survived: " .. formatTime(elapsed), mediumFont, COLOR_TEXT, centerY + 20, "center")
    printAligned("Press R to restart", mediumFont, COLOR_ACCENT, centerY + 90, "center")
end

return UI
