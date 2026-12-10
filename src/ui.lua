-- Screen-space interface: HUD, crosshair, hit flash and Game Over overlay.

local Player = require("src.player")
local Audio = require("src.audio")

local ASSET_PATH = "assets/ui_kit/"

local MARGIN = 24
local BAR_SCALE = 4
local BAR_FILL_OFFSET = 2 -- border of the bar frame, in image pixels
local HEALTH_TEXT_GAP = 14
local HURT_OVERLAY_ALPHA = 0.3
local CROSSHAIR_SCALE = 3
local TITLE_SCALE = 4

local SLOT_WIDTH, SLOT_HEIGHT, SLOT_GAP = 136, 72, 8
local SLOT_ICON_SCALE = 3
local SLOT_LABEL_HEIGHT = 24
local LOCKED_ALPHA = 0.35
local AMMO_TEXT_OFFSET = 46 -- distance of the ammo text above the slots
local RELOAD_BAR_WIDTH, RELOAD_BAR_HEIGHT = 160, 14
local STIM_BAR_WIDTH, STIM_BAR_HEIGHT = 320, 22
local VIGNETTE_WIDTH, VIGNETTE_HEIGHT = 64, 36 -- low resolution, stretched smoothly
local VIGNETTE_EDGE = 0.35                     -- width of the tinted border, 0 to 1
local VIGNETTE_ALPHA = 0.4

local COLOR_TEXT = { 0.92, 0.9, 0.85 }
local COLOR_MUTED = { 0.65, 0.63, 0.6 }
local COLOR_ACCENT = { 1, 0.5, 0.1 }
local COLOR_HURT = { 0.8, 0, 0 }
local COLOR_OVERLAY = { 0.03, 0, 0, 0.75 }
local COLOR_PANEL = { 0.05, 0.05, 0.07, 0.75 }
local COLOR_STIM = { 1, 0.1, 0.15 }

local UI = {}

local tinyFont, smallFont, mediumFont
local barFrame, barFill, barFillQuad
local crosshair, gameOverTitle, vignette

local function loadImage(path)
    return love.graphics.newImage(ASSET_PATH .. path)
end

-- White border that fades out towards the center. It is colored when drawn.
local function createVignette()
    local data = love.image.newImageData(VIGNETTE_WIDTH, VIGNETTE_HEIGHT)
    data:mapPixel(function(x, y)
        local dx = math.abs((x + 0.5) / VIGNETTE_WIDTH * 2 - 1) -- 0 in the center, 1 at the edge
        local dy = math.abs((y + 0.5) / VIGNETTE_HEIGHT * 2 - 1)
        local strength = math.max(0, (math.max(dx, dy) - (1 - VIGNETTE_EDGE)) / VIGNETTE_EDGE)
        return 1, 1, 1, strength * strength
    end)
    local image = love.graphics.newImage(data)
    image:setFilter("linear", "linear")
    return image
end

function UI.load()
    tinyFont = love.graphics.newFont(14)
    smallFont = love.graphics.newFont(18)
    mediumFont = love.graphics.newFont(26)

    barFrame = loadImage("bars/bar_frame_64.png")
    barFill = loadImage("bars/fill_health_60x6.png")
    barFillQuad = love.graphics.newQuad(0, 0, barFill:getWidth(), barFill:getHeight(), barFill)
    crosshair = loadImage("cursors/crosshair_1.png")
    gameOverTitle = loadImage("titles/game_over.png")
    vignette = createVignette()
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

local function drawSlot(slot, player, x, y)
    local weapon = Player.WEAPONS[Player.WEAPON_ORDER[slot]]
    local unlocked = player.guns[Player.WEAPON_ORDER[slot]] ~= nil
    local active = player.gun.slot == slot
    local alpha = unlocked and 1 or LOCKED_ALPHA

    love.graphics.setColor(COLOR_PANEL)
    love.graphics.rectangle("fill", x, y, SLOT_WIDTH, SLOT_HEIGHT)
    local border = active and COLOR_ACCENT or COLOR_MUTED
    love.graphics.setColor(border[1], border[2], border[3], alpha)
    love.graphics.setLineWidth(active and 4 or 2)
    love.graphics.rectangle("line", x, y, SLOT_WIDTH, SLOT_HEIGHT)
    love.graphics.setLineWidth(1)

    love.graphics.setFont(tinyFont)
    love.graphics.setColor(COLOR_TEXT[1], COLOR_TEXT[2], COLOR_TEXT[3], alpha)
    love.graphics.print("[" .. slot .. "] " .. weapon.label, x + 8, y + 5)

    local centerX, centerY = x + SLOT_WIDTH / 2, y + (SLOT_HEIGHT + SLOT_LABEL_HEIGHT) / 2
    if unlocked then
        local image = weapon.image
        love.graphics.setColor(1, 1, 1)
        love.graphics.draw(image, centerX, centerY, 0, SLOT_ICON_SCALE, SLOT_ICON_SCALE,
            image:getWidth() / 2, image:getHeight() / 2)
    else
        love.graphics.printf("LOCKED", x, centerY - tinyFont:getHeight() / 2, SLOT_WIDTH, "center")
    end
end

local function drawBar(x, y, width, height, ratio, color)
    love.graphics.setColor(COLOR_PANEL)
    love.graphics.rectangle("fill", x - 2, y - 2, width + 4, height + 4)
    love.graphics.setColor(color)
    love.graphics.rectangle("fill", x, y, width * ratio, height)
    love.graphics.rectangle("line", x - 2, y - 2, width + 4, height + 4)
end

-- Magazine and reserve of the active gun, followed by the reload progress.
local function drawAmmo(player, y)
    local gun = player.gun
    local isEmpty = gun.magazine == 0 and gun.reserve == 0 and not gun.infinite
    local text = string.format("%d / %s", gun.magazine, gun.infinite and "∞" or gun.reserve)
    if player:isStimmed() then text = "∞" end

    love.graphics.setFont(mediumFont)
    love.graphics.setColor(isEmpty and COLOR_STIM or COLOR_TEXT)
    love.graphics.print(text, MARGIN, y)

    local statusX = MARGIN + SLOT_WIDTH + SLOT_GAP
    love.graphics.setFont(tinyFont)
    if player:isReloading() then
        drawBar(statusX, y + 18, RELOAD_BAR_WIDTH, RELOAD_BAR_HEIGHT, player:reloadRatio(), COLOR_ACCENT)
        love.graphics.setColor(COLOR_TEXT)
        love.graphics.print("RELOADING", statusX, y - 3)
    elseif isEmpty and not player:isStimmed() then
        love.graphics.print("NO AMMO", statusX, y + 9)
    end
end

local function drawWeapons(player)
    local y = love.graphics.getHeight() - MARGIN - SLOT_HEIGHT
    for slot = 1, #Player.WEAPON_ORDER do
        drawSlot(slot, player, MARGIN + (slot - 1) * (SLOT_WIDTH + SLOT_GAP), y)
    end
    drawAmmo(player, y - AMMO_TEXT_OFFSET)
end

local function drawStim(player)
    local width, height = love.graphics.getDimensions()
    love.graphics.setColor(COLOR_STIM[1], COLOR_STIM[2], COLOR_STIM[3], VIGNETTE_ALPHA)
    love.graphics.draw(vignette, 0, 0, 0, width / VIGNETTE_WIDTH, height / VIGNETTE_HEIGHT)

    drawBar((width - STIM_BAR_WIDTH) / 2, MARGIN, STIM_BAR_WIDTH, STIM_BAR_HEIGHT,
        player:stimRatio(), COLOR_STIM)
    printAligned(string.format("COMBAT STIM  %.1fs", player.stimTimer), tinyFont, COLOR_TEXT,
        MARGIN + (STIM_BAR_HEIGHT - tinyFont:getHeight()) / 2, "center")
end

function UI.drawHUD(player, kills, elapsed, threatLevel)
    if player.hurtTimer > 0 then
        love.graphics.setColor(COLOR_HURT[1], COLOR_HURT[2], COLOR_HURT[3],
            HURT_OVERLAY_ALPHA * player:hurtRatio())
        love.graphics.rectangle("fill", 0, 0, love.graphics.getDimensions())
    end

    if player:isStimmed() then drawStim(player) end
    drawHealthBar(player)
    drawWeapons(player)
    printAligned("KILLS " .. kills, mediumFont, COLOR_ACCENT, MARGIN - 4, "right")
    printAligned("TIME " .. formatTime(elapsed), smallFont, COLOR_TEXT, MARGIN + 30, "right")
    printAligned("THREAT " .. threatLevel, smallFont, COLOR_MUTED, MARGIN + 54, "right")
    printAligned(Audio.isMuted() and "[M] SOUND: OFF" or "[M] SOUND: ON", tinyFont, COLOR_MUTED,
        MARGIN + 82, "right")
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
