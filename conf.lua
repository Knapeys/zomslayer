function love.conf(t)
    t.identity = "zomslayer"
    t.version = "11.5"

    t.window.title = "ZomSlayer"
    t.window.width = 1280
    t.window.height = 720
    t.window.vsync = 1

    -- Unused engine modules
    t.modules.joystick = false
    t.modules.physics = false
    t.modules.video = false
end
