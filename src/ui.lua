-- Screen-space interface: HUD, crosshair, hit flash and Game Over overlay.

local ASSET_PATH = "assets/ui_kit/"

local MARGIN = 24
local BAR_SCALE = 4
local BAR_FILL_OFFSET = 2 -- border of the bar frame, in image pixels
local HEALTH_TEXT_GAP = 14
local HURT_OVERLAY_ALPHA = 0.3
local CROSSHAIR_SCALE = 3
local TITLE_SCALE = 4

local COLOR_TEXT = { 0.92, 0.9, 0.85 }
local COLOR_MUTED = { 0.65, 0.63, 0.6 }
local COLOR_ACCENT = { 1, 0.5, 0.1 }
local COLOR_HURT = { 0.8, 0, 0 }
local COLOR_OVERLAY = { 0.03, 0, 0, 0.75 }

local UI = {}

local smallFont, mediumFont
local barFrame, barFill, barFillQuad
local crosshair, gameOverTitle

local function loadImage(path)
    return love.graphics.newImage(ASSET_PATH .. path)
end

function UI.load()
    smallFont = love.graphics.newFont(18)
    mediumFont = love.graphics.newFont(26)

    barFrame = loadImage("bars/bar_frame_64.png")
    barFill = loadImage("bars/fill_health_60x6.png")
    barFillQuad = love.graphics.newQuad(0, 0, barFill:getWidth(), barFill:getHeight(), barFill)
    crosshair = loadImage("cursors/crosshair_1.png")
    gameOverTitle = loadImage("titles/game_over.png")
end

local function formatTime(seconds)
    return string.format("%02d:%02d", math.floor(seconds / 60), math.floor(seconds % 60))
end

local function printAligned(text, font, color, y, align)
    love.graphics.setFont(font)
    love.graphics.setColor(color)
    love.graphics.printf(text, MARGIN, y, love.graphics.getWidth() - 2 * MARGIN, align)
end

-- The fill image is cropped to the health ratio instead of being squeezed.
local function drawHealthBar(player)
    local fillWidth = math.ceil(barFill:getWidth() * player.health / player.maxHealth)
    barFillQuad:setViewport(0, 0, fillWidth, barFill:getHeight())

    local fillPosition = MARGIN + BAR_FILL_OFFSET * BAR_SCALE
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(barFrame, MARGIN, MARGIN, 0, BAR_SCALE)
    love.graphics.draw(barFill, barFillQuad, fillPosition, fillPosition, 0, BAR_SCALE)

    local textX = MARGIN + barFrame:getWidth() * BAR_SCALE + HEALTH_TEXT_GAP
    local textY = MARGIN + (barFrame:getHeight() * BAR_SCALE - mediumFont:getHeight()) / 2
    love.graphics.setFont(mediumFont)
    love.graphics.setColor(COLOR_TEXT)
    love.graphics.print(string.format("HP %d", player.health), textX, textY)
end

function UI.drawHUD(player, kills, elapsed, threatLevel)
    if player.hurtTimer > 0 then
        love.graphics.setColor(COLOR_HURT[1], COLOR_HURT[2], COLOR_HURT[3],
            HURT_OVERLAY_ALPHA * player:hurtRatio())
        love.graphics.rectangle("fill", 0, 0, love.graphics.getDimensions())
    end

    drawHealthBar(player)
    printAligned("KILLS " .. kills, mediumFont, COLOR_ACCENT, MARGIN - 4, "right")
    printAligned("TIME " .. formatTime(elapsed), smallFont, COLOR_TEXT, MARGIN + 30, "right")
    printAligned("THREAT " .. threatLevel, smallFont, COLOR_MUTED, MARGIN + 54, "right")
end

function UI.drawCrosshair(x, y)
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(crosshair, x, y, 0, CROSSHAIR_SCALE, CROSSHAIR_SCALE,
        crosshair:getWidth() / 2, crosshair:getHeight() / 2)
end

function UI.drawGameOver(kills, elapsed)
    local width, height = love.graphics.getDimensions()
    love.graphics.setColor(COLOR_OVERLAY)
    love.graphics.rectangle("fill", 0, 0, width, height)

    local centerY = height / 2
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(gameOverTitle, width / 2, centerY - 110, 0, TITLE_SCALE, TITLE_SCALE,
        gameOverTitle:getWidth() / 2, gameOverTitle:getHeight() / 2)
    printAligned("Zombies killed: " .. kills, mediumFont, COLOR_TEXT, centerY - 20, "center")
    printAligned("Time survived: " .. formatTime(elapsed), mediumFont, COLOR_TEXT, centerY + 20, "center")
    printAligned("Press R to restart", mediumFont, COLOR_ACCENT, centerY + 90, "center")
end

return UI
