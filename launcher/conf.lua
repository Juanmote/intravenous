function love.conf(t)
    t.identity = "intravenous_android"
    t.appendidentity = true
    t.externalstorage = true
    t.version = "11.4"
    t.console = false

    t.window.title = "Intravenous"
    t.window.width = 0
    t.window.height = 0
    t.window.resizable = true
    t.window.fullscreen = true
    t.window.fullscreentype = "desktop"
    t.window.borderless = true
    t.window.highdpi = true
    t.window.usedpiscale = false

    t.modules.audio = true
    t.modules.data = true
    t.modules.event = true
    t.modules.font = true
    t.modules.graphics = true
    t.modules.image = true
    t.modules.joystick = true
    t.modules.keyboard = true
    t.modules.math = true
    t.modules.mouse = true
    t.modules.physics = true
    t.modules.sound = true
    t.modules.system = true
    t.modules.thread = true
    t.modules.timer = true
    t.modules.touch = true
    t.modules.video = false
    t.modules.window = true
end
