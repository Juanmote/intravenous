-- Virtual touch controls with automatic hide when a physical gamepad is detected.
-- Adapts layout to 16:9, 4:3, and 1:1 handheld/mobile screens.

local M = {
    mode = "auto", -- "auto", "on", "off"
    physical_gamepad_connected = false,
    visible = false,
    buttons = {},
    sticks = {},
    active_touches = {},
}

function M.refresh_gamepad_state()
    local count = love.joystick.getJoystickCount()
    M.physical_gamepad_connected = (count > 0)
    if M.mode == "auto" then
        M.visible = not M.physical_gamepad_connected
    elseif M.mode == "on" then
        M.visible = true
    else
        M.visible = false
    end
end

function M.cycle_mode()
    if M.mode == "auto" then
        M.mode = "on"
    elseif M.mode == "on" then
        M.mode = "off"
    else
        M.mode = "auto"
    end
    M.refresh_gamepad_state()
end

function M.layout(w, h)
    local unit = math.min(w, h)
    local stick_r = math.floor(unit * 0.14)
    local btn_r = math.floor(unit * 0.065)
    local pad = math.floor(unit * 0.06)

    M.sticks = {
        move = { x = pad + stick_r, y = h - pad - stick_r, r = stick_r, dx = 0, dy = 0, touch_id = nil, label = "MOVE" },
        aim  = { x = w - pad - stick_r, y = h - pad - stick_r, r = stick_r, dx = 0, dy = 0, touch_id = nil, label = "AIM" },
    }

    M.buttons = {
        { id = "shoot",    label = "FIRE", x = w - pad - btn_r,           y = h - pad - stick_r * 2 - btn_r * 1.4, r = btn_r, pressed = false },
        { id = "reload",   label = "RLD",  x = w - pad - btn_r * 3.4,     y = h - pad - stick_r * 2 - btn_r * 0.6, r = btn_r, pressed = false },
        { id = "crouch",   label = "CRCH", x = pad + btn_r,               y = h - pad - stick_r * 2 - btn_r * 1.4, r = btn_r, pressed = false },
        { id = "interact", label = "USE",  x = pad + btn_r * 3.4,         y = h - pad - stick_r * 2 - btn_r * 0.6, r = btn_r, pressed = false },
        { id = "pause",    label = "MENU", x = w * 0.5,                   y = pad + btn_r * 0.6,                   r = btn_r * 0.75, pressed = false },
    }
end

function M.touchpressed(id, x, y)
    if not M.visible then return false end
    for _, b in ipairs(M.buttons) do
        local dx, dy = x - b.x, y - b.y
        if dx * dx + dy * dy <= b.r * b.r * 1.3 then
            b.pressed = true
            M.active_touches[id] = { kind = "button", ref = b }
            return true
        end
    end
    for _, s in pairs(M.sticks) do
        local dx, dy = x - s.x, y - s.y
        if dx * dx + dy * dy <= s.r * s.r * 1.5 then
            s.touch_id = id
            local dist = math.sqrt(dx * dx + dy * dy)
            local clamped = math.min(dist, s.r)
            s.dx = dist > 0 and (dx / dist) * (clamped / s.r) or 0
            s.dy = dist > 0 and (dy / dist) * (clamped / s.r) or 0
            M.active_touches[id] = { kind = "stick", ref = s }
            return true
        end
    end
    return false
end

function M.touchmoved(id, x, y)
    local t = M.active_touches[id]
    if not t or t.kind ~= "stick" then return false end
    local s = t.ref
    local dx, dy = x - s.x, y - s.y
    local dist = math.sqrt(dx * dx + dy * dy)
    local clamped = math.min(dist, s.r)
    s.dx = dist > 0 and (dx / dist) * (clamped / s.r) or 0
    s.dy = dist > 0 and (dy / dist) * (clamped / s.r) or 0
    return true
end

function M.touchreleased(id)
    local t = M.active_touches[id]
    if not t then return false end
    if t.kind == "button" then
        t.ref.pressed = false
    elseif t.kind == "stick" then
        t.ref.dx = 0
        t.ref.dy = 0
        t.ref.touch_id = nil
    end
    M.active_touches[id] = nil
    return true
end

function M.draw()
    if not M.visible then return end
    love.graphics.push("all")
    for _, s in pairs(M.sticks) do
        love.graphics.setColor(1, 1, 1, 0.18)
        love.graphics.circle("fill", s.x, s.y, s.r)
        love.graphics.setColor(1, 1, 1, 0.45)
        love.graphics.circle("line", s.x, s.y, s.r)
        local kx = s.x + s.dx * s.r * 0.65
        local ky = s.y + s.dy * s.r * 0.65
        love.graphics.setColor(0.3, 0.85, 0.6, 0.55)
        love.graphics.circle("fill", kx, ky, s.r * 0.38)
    end
    for _, b in ipairs(M.buttons) do
        love.graphics.setColor(b.pressed and 0.3 or 1, b.pressed and 0.85 or 1, b.pressed and 0.6 or 1, b.pressed and 0.55 or 0.22)
        love.graphics.circle("fill", b.x, b.y, b.r)
        love.graphics.setColor(1, 1, 1, 0.55)
        love.graphics.circle("line", b.x, b.y, b.r)
        love.graphics.setColor(1, 1, 1, 0.85)
        love.graphics.printf(b.label, b.x - b.r, b.y - 7, b.r * 2, "center")
    end
    love.graphics.pop()
end

return M
