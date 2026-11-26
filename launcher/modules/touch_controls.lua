-- Tactical translucent virtual touch controls for Intravenous on Android.
-- Features:
--   * Automatically hidden whenever a real physical gamepad is detected (Odin 3, Retroid, 476H, RG Rotate).
--   * Sleek translucent stealth-glass aesthetic (~22% opacity at rest), illuminating crisply ONLY when touched.
--   * Left 8-way directional D-Pad where ONLY the active movement arm(s) (Up/Down/Left/Right) highlight.
--   * Right twin-stick Aim Pad + ergonomic tactical action cluster wired directly into Intravenous's native gamepad engine.
--   * Adaptive scaling across 16:9, 4:3, and 1:1 screens, and automatic 0..1 / 0..255 color scaling.

local M = {
    mode = "auto", -- "auto", "on", "off"
    physical_gamepad_connected = false,
    visible = false,
    in_game = false,
    dpad = nil,
    aim_stick = nil,
    buttons = {},
    active_touches = {},
}

-- Virtual Joystick object implementing every method Intravenous's joystickHandler expects
local vjoy_axes = {
    leftx = 0, lefty = 0,
    rightx = 0, righty = 0,
    triggerleft = 0, triggerright = 0,
}
local vjoy_buttons = {}

local virtual_gamepad = {
    getID = function() return 999, 999 end,
    getName = function() return "Android Virtual Gamepad" end,
    getGUID = function() return "00000000000000000000000000000000" end,
    isConnected = function() return true end,
    isGamepad = function() return true end,
    isVibrationSupported = function() return true end,
    setVibration = function(_, left, right, dur)
        local strength = math.max(tonumber(left) or 0, tonumber(right) or 0)
        if strength <= 0.01 then
            if love.filesystem and love.filesystem._ivVibrate then
                pcall(love.filesystem._ivVibrate, 0, 0)
            end
            return true
        end
        local d = (type(dur) == "number" and dur > 0) and math.min(dur, 1.0) or 0.08
        local amp = math.max(36, math.min(255, math.floor(strength * 255)))
        if love.filesystem and love.filesystem._ivVibrate then
            pcall(love.filesystem._ivVibrate, d, amp)
        elseif love.system and love.system.vibrate then
            pcall(love.system.vibrate, d)
        end
        return true
    end,
    getGamepadAxis = function(_, axis)
        return vjoy_axes[axis] or 0
    end,
    isGamepadDown = function(_, ...)
        for i = 1, select("#", ...) do
            if vjoy_buttons[select(i, ...)] then return true end
        end
        return false
    end,
    getAxisCount = function() return 6 end,
    getButtonCount = function() return 16 end,
    getHatCount = function() return 0 end,
    getAxis = function() return 0 end,
    isDown = function() return false end,
}

M.virtual_gamepad = virtual_gamepad

local function set_col(r, g, b, a)
    -- Intravenous patches love.graphics.setColor to 0..255 once loaded
    if M.in_game then
        love.graphics.setColor(r * 255, g * 255, b * 255, a * 255)
    else
        love.graphics.setColor(r, g, b, a)
    end
end

local function emit_axis(axis, val)
    if math.abs((vjoy_axes[axis] or 0) - val) < 0.005 then
        return
    end
    vjoy_axes[axis] = val
    if M.in_game and love.gamepadaxis then
        pcall(love.gamepadaxis, virtual_gamepad, axis, val)
    end
end

local function emit_button(btn, down)
    local prev = vjoy_buttons[btn] == true
    if prev == down then return end
    vjoy_buttons[btn] = down
    if M.in_game then
        if down and love.gamepadpressed then
            pcall(love.gamepadpressed, virtual_gamepad, btn)
        elseif not down and love.gamepadreleased then
            pcall(love.gamepadreleased, virtual_gamepad, btn)
        end
    end
end

local function emit_trigger(axis, down)
    emit_axis(axis, down and 1.0 or 0.0)
end

-- Check only real gamepads (ignores Android accelerometer sensors exposed as non-gamepad joysticks)
local function detect_real_gamepad()
    if not love.joystick or not love.joystick.getJoysticks then
        return false
    end
    local sticks = love.joystick.getJoysticks()
    for _, j in ipairs(sticks) do
        if j ~= virtual_gamepad and j:isConnected() and j:isGamepad() then
            return true
        end
    end
    return false
end

function M.on_physical_gamepad_activity(joystick)
    if joystick == virtual_gamepad then return end
    M.physical_gamepad_connected = true
    if M.mode == "auto" then
        M.visible = false
    end
end

function M.refresh_gamepad_state()
    M.physical_gamepad_connected = detect_real_gamepad()
    if M.mode == "auto" then
        M.visible = not M.physical_gamepad_connected
    elseif M.mode == "on" then
        M.visible = true
    else
        M.visible = false
    end
end

function M.set_mode(mode)
    if mode == "auto" or mode == "on" or mode == "off" then
        M.mode = mode
    end
    M.refresh_gamepad_state()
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
    local aspect = w / math.max(1, h)
    local compact = (aspect < 1.35) -- 4:3 or 1:1 screens
    local pad = math.floor(unit * (compact and 0.045 or 0.055))
    local dpad_r = math.floor(unit * (compact and 0.145 or 0.165))
    local aim_r = math.floor(unit * (compact and 0.125 or 0.145))
    local btn_r = math.floor(unit * (compact and 0.054 or 0.060))
    local sm_r = math.floor(btn_r * 0.74)

    -- Left 8-way directional D-Pad (movement + menu navigation)
    M.dpad = {
        cx = pad + dpad_r + 8,
        cy = h - pad - dpad_r - 8,
        r = dpad_r,
        arm_w = math.floor(dpad_r * 0.54),
        up = false, down = false, left = false, right = false,
        dx = 0, dy = 0,
        touch_id = nil,
    }

    -- Right twin-stick Aim Pad
    local aim_cx = w - pad - aim_r - math.floor(btn_r * 2.15)
    local aim_cy = h - pad - aim_r - 6
    M.aim_stick = {
        cx = aim_cx,
        cy = aim_cy,
        r = aim_r,
        dx = 0, dy = 0,
        active = false,
        touch_id = nil,
    }

    -- Right tactical action arc + left/top utility pills (strictly non-overlapping!)
    local right_x = w - pad - btn_r
    local above_aim_y = aim_cy - aim_r - btn_r * 1.18
    local fire_y = aim_cy - math.floor(aim_r * 0.28)
    local left_x = pad + sm_r + 4

    M.buttons = {
        -- Primary right cluster (clean arc around Aim stick)
        { id = "fire",   label = "FIRE",  kind = "trigger", code = "triggerright", accent = "red",
          x = right_x, y = fire_y, r = math.floor(btn_r * 1.12), pressed = false },
        { id = "use",    label = "USE",   kind = "button",  code = "rightshoulder", accent = "teal",
          x = right_x, y = fire_y - btn_r * 2.40, r = btn_r * 0.90, pressed = false },
        { id = "melee",  label = "HIT",   kind = "button",  code = "x",            accent = "white",
          x = right_x, y = h - pad - sm_r - 4, r = sm_r, pressed = false },
        { id = "aim",    label = "AIM",   kind = "trigger", code = "triggerleft",  accent = "amber",
          x = aim_cx + aim_r * 0.48, y = above_aim_y, r = btn_r * 0.88, pressed = false },
        { id = "reload", label = "RLD",   kind = "button",  code = "b",            accent = "white",
          x = aim_cx - aim_r * 0.48, y = above_aim_y, r = sm_r, pressed = false },
        { id = "alt",    label = "ALT",   kind = "button",  code = "y",            accent = "white",
          x = aim_cx - aim_r * 1.32, y = above_aim_y + btn_r * 0.72, r = sm_r * 0.92, pressed = false },

        -- Left-side stealth utility buttons (above D-Pad)
        { id = "prone",  label = "PRONE", kind = "button",  code = "dpdown",       accent = "white",
          x = left_x, y = M.dpad.cy - dpad_r - btn_r * 1.35, r = sm_r, pressed = false },
        { id = "climb",  label = "CLMB",  kind = "button",  code = "leftshoulder", accent = "white",
          x = left_x + sm_r * 2.35, y = M.dpad.cy - dpad_r - btn_r * 1.35, r = sm_r, pressed = false },
        { id = "wpn",    label = "WPN",   kind = "button",  code = "leftstick",    accent = "amber",
          x = left_x + sm_r * 4.70, y = M.dpad.cy - dpad_r - btn_r * 0.75, r = sm_r * 0.95, pressed = false },

        -- Top-edge subtle tactical toggles
        { id = "aa",     label = "AA",    kind = "callback", code = "aim_assist",  accent = "teal",
          x = pad + sm_r, y = pad + sm_r * 0.8, r = sm_r * 0.85, pressed = false },
        { id = "nvg",    label = "NVG",   kind = "button",  code = "dpright",      accent = "teal",
          x = w - pad - sm_r, y = pad + sm_r * 0.8, r = sm_r * 0.85, pressed = false },
        { id = "whstl",  label = "OK/SH", kind = "button",  code = "a",            accent = "white",
          x = w - pad - sm_r * 3.1, y = pad + sm_r * 0.8, r = sm_r * 0.85, pressed = false },
        { id = "menu",   label = "MENU",  kind = "button",  code = "start",        accent = "white",
          x = w * 0.5, y = pad + sm_r * 0.65, r = sm_r * 0.82, pressed = false },
    }
end

local function update_dpad_from_point(d, x, y)
    local dx = x - d.cx
    local dy = y - d.cy
    local dist = math.sqrt(dx * dx + dy * dy)
    local dead = d.r * 0.18
    if dist < dead then
        d.dx, d.dy = 0, 0
        d.up, d.down, d.left, d.right = false, false, false, false
    else
        local clamped = math.min(dist, d.r)
        local nx = (dx / dist) * (clamped / d.r)
        local ny = (dy / dist) * (clamped / d.r)
        d.dx, d.dy = nx, ny
        -- Mark ONLY the active directional arms (supports crisp 8-way diagonals!)
        local thresh = 0.34
        d.left  = (dx / dist) < -thresh
        d.right = (dx / dist) >  thresh
        d.up    = (dy / dist) < -thresh
        d.down  = (dy / dist) >  thresh
    end
    emit_axis("leftx", d.dx)
    emit_axis("lefty", d.dy)
end

local function reset_dpad(d)
    d.dx, d.dy = 0, 0
    d.up, d.down, d.left, d.right = false, false, false, false
    d.touch_id = nil
    emit_axis("leftx", 0)
    emit_axis("lefty", 0)
end

local function update_aim_from_point(s, x, y)
    local dx = x - s.cx
    local dy = y - s.cy
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist < 2 then
        s.dx, s.dy = 0, 0
    else
        local clamped = math.min(dist, s.r)
        s.dx = (dx / dist) * (clamped / s.r)
        s.dy = (dy / dist) * (clamped / s.r)
    end
    s.active = true
    emit_axis("rightx", s.dx)
    emit_axis("righty", s.dy)
end

local function reset_aim(s)
    s.dx, s.dy = 0, 0
    s.active = false
    s.touch_id = nil
    emit_axis("rightx", 0)
    emit_axis("righty", 0)
end

function M.touchpressed(id, x, y)
    if not M.visible then return false end

    -- 1. Check action buttons first
    for _, b in ipairs(M.buttons) do
        local dx, dy = x - b.x, y - b.y
        if dx * dx + dy * dy <= (b.r * 1.25) ^ 2 then
            b.pressed = true
            M.active_touches[id] = { kind = "button", ref = b }
            if b.kind == "trigger" then
                emit_trigger(b.code, true)
            elseif b.kind == "callback" then
                if M.on_custom_action then pcall(M.on_custom_action, b.code) end
            else
                emit_button(b.code, true)
            end
            return true
        end
    end

    -- 2. Check left D-Pad
    if M.dpad then
        local d = M.dpad
        local dx, dy = x - d.cx, y - d.cy
        if dx * dx + dy * dy <= (d.r * 1.35) ^ 2 then
            d.touch_id = id
            update_dpad_from_point(d, x, y)
            M.active_touches[id] = { kind = "dpad", ref = d }
            return true
        end
    end

    -- 3. Check right Aim Stick
    if M.aim_stick then
        local s = M.aim_stick
        local dx, dy = x - s.cx, y - s.cy
        if dx * dx + dy * dy <= (s.r * 1.35) ^ 2 then
            s.touch_id = id
            update_aim_from_point(s, x, y)
            M.active_touches[id] = { kind = "aim", ref = s }
            return true
        end
    end

    return false
end

function M.touchmoved(id, x, y)
    local t = M.active_touches[id]
    if not t then return false end
    if t.kind == "dpad" then
        update_dpad_from_point(t.ref, x, y)
        return true
    elseif t.kind == "aim" then
        update_aim_from_point(t.ref, x, y)
        return true
    end
    return true
end

function M.touchreleased(id)
    local t = M.active_touches[id]
    if not t then return false end
    if t.kind == "button" then
        local b = t.ref
        b.pressed = false
        if b.kind == "trigger" then
            emit_trigger(b.code, false)
        elseif b.kind ~= "callback" then
            emit_button(b.code, false)
        end
    elseif t.kind == "dpad" then
        reset_dpad(t.ref)
    elseif t.kind == "aim" then
        reset_aim(t.ref)
    end
    M.active_touches[id] = nil
    return true
end

local function accent_rgb(accent)
    if accent == "red" then return 0.92, 0.24, 0.26 end
    if accent == "teal" then return 0.24, 0.88, 0.68 end
    if accent == "amber" then return 0.95, 0.72, 0.24 end
    return 0.88, 0.92, 0.96
end

-- Draws a single directional arm of the D-pad: translucent smoked glass at rest,
-- brightly illuminated with directional arrow chevron ONLY when active!
local function draw_dpad_arm(x, y, w, h, active, dir)
    local r, g, b = 0.24, 0.88, 0.68
    if active then
        set_col(r, g, b, 0.58)
        love.graphics.rectangle("fill", x, y, w, h, 7, 7)
        set_col(0.85, 1.0, 0.95, 0.92)
        love.graphics.setLineWidth(2.0)
        love.graphics.rectangle("line", x, y, w, h, 7, 7)
    else
        set_col(0.06, 0.08, 0.10, 0.22)
        love.graphics.rectangle("fill", x, y, w, h, 7, 7)
        set_col(1.0, 1.0, 1.0, 0.22)
        love.graphics.setLineWidth(1.2)
        love.graphics.rectangle("line", x, y, w, h, 7, 7)
    end

    -- Minimal directional chevron arrow
    local cx, cy = x + w * 0.5, y + h * 0.5
    local sz = math.min(w, h) * 0.24
    set_col(1.0, 1.0, 1.0, active and 0.95 or 0.32)
    if dir == "up" then
        love.graphics.polygon("fill", cx, cy - sz, cx - sz, cy + sz * 0.65, cx + sz, cy + sz * 0.65)
    elseif dir == "down" then
        love.graphics.polygon("fill", cx, cy + sz, cx - sz, cy - sz * 0.65, cx + sz, cy - sz * 0.65)
    elseif dir == "left" then
        love.graphics.polygon("fill", cx - sz, cy, cx + sz * 0.65, cy - sz, cx + sz * 0.65, cy + sz)
    elseif dir == "right" then
        love.graphics.polygon("fill", cx + sz, cy, cx - sz * 0.65, cy - sz, cx - sz * 0.65, cy + sz)
    end
end

function M.draw()
    if not M.visible then return end
    love.graphics.push("all")
    love.graphics.origin()
    love.graphics.setShader()
    love.graphics.setCanvas()
    love.graphics.setScissor()
    love.graphics.setBlendMode("alpha")

    -- 1. Left 8-way Tactical D-Pad (ONLY pressed movement directions illuminate!)
    if M.dpad then
        local d = M.dpad
        local aw = d.arm_w
        local half_aw = aw * 0.5
        local arm_len = d.r - half_aw

        -- Outer subtle boundary halo
        set_col(0.04, 0.05, 0.07, 0.10)
        love.graphics.circle("fill", d.cx, d.cy, d.r * 1.05)
        set_col(1.0, 1.0, 1.0, 0.12)
        love.graphics.setLineWidth(1.0)
        love.graphics.circle("line", d.cx, d.cy, d.r * 1.05)

        -- Center hub (stays subtle so only the directional arms stand out)
        set_col(0.06, 0.08, 0.10, 0.20)
        love.graphics.rectangle("fill", d.cx - half_aw, d.cy - half_aw, aw, aw, 4, 4)

        -- 4 directional arms
        draw_dpad_arm(d.cx - half_aw, d.cy - d.r,     aw,      arm_len, d.up,    "up")
        draw_dpad_arm(d.cx - half_aw, d.cy + half_aw, aw,      arm_len, d.down,  "down")
        draw_dpad_arm(d.cx - d.r,     d.cy - half_aw, arm_len, aw,      d.left,  "left")
        draw_dpad_arm(d.cx + half_aw, d.cy - half_aw, arm_len, aw,      d.right, "right")
    end

    -- 2. Right Twin-Stick Aim Pad (translucent reticle ring; glows with vector on touch)
    if M.aim_stick then
        local s = M.aim_stick
        set_col(0.06, 0.08, 0.10, s.active and 0.30 or 0.18)
        love.graphics.circle("fill", s.cx, s.cy, s.r)
        set_col(s.active and 0.95 or 1.0, s.active and 0.32 or 1.0, s.active and 0.34 or 1.0, s.active and 0.72 or 0.22)
        love.graphics.setLineWidth(s.active and 2.0 or 1.2)
        love.graphics.circle("line", s.cx, s.cy, s.r)

        -- Crosshair ticks
        local tick = s.r * 0.16
        set_col(1.0, 1.0, 1.0, s.active and 0.45 or 0.18)
        love.graphics.line(s.cx - s.r + 4, s.cy, s.cx - s.r + 4 + tick, s.cy)
        love.graphics.line(s.cx + s.r - 4 - tick, s.cy, s.cx + s.r - 4, s.cy)
        love.graphics.line(s.cx, s.cy - s.r + 4, s.cx, s.cy - s.r + 4 + tick)
        love.graphics.line(s.cx, s.cy + s.r - 4 - tick, s.cx, s.cy + s.r - 4)

        local kx = s.cx + s.dx * s.r * 0.68
        local ky = s.cy + s.dy * s.r * 0.68
        if s.active then
            set_col(0.95, 0.28, 0.30, 0.45)
            love.graphics.setLineWidth(2.0)
            love.graphics.line(s.cx, s.cy, kx, ky)
            set_col(0.95, 0.28, 0.30, 0.68)
            love.graphics.circle("fill", kx, ky, s.r * 0.32)
            set_col(1.0, 0.90, 0.90, 0.95)
            love.graphics.circle("line", kx, ky, s.r * 0.32)
        else
            set_col(1.0, 1.0, 1.0, 0.20)
            love.graphics.circle("line", s.cx, s.cy, s.r * 0.26)
        end
    end

    -- 3. Tactical Action Buttons (translucent glass at rest, glowing cleanly when pressed)
    for _, b in ipairs(M.buttons) do
        local ar, ag, ab = accent_rgb(b.accent)
        if b.pressed then
            set_col(ar, ag, ab, 0.62)
            love.graphics.circle("fill", b.x, b.y, b.r)
            set_col(1.0, 1.0, 1.0, 0.95)
            love.graphics.setLineWidth(2.2)
            love.graphics.circle("line", b.x, b.y, b.r)
            set_col(1.0, 1.0, 1.0, 0.98)
        else
            set_col(0.06, 0.08, 0.10, 0.22)
            love.graphics.circle("fill", b.x, b.y, b.r)
            set_col(ar, ag, ab, 0.30)
            love.graphics.setLineWidth(1.2)
            love.graphics.circle("line", b.x, b.y, b.r)
            set_col(1.0, 1.0, 1.0, 0.38)
        end
        local font = love.graphics.getFont()
        local fh = font and font:getHeight() or 12
        love.graphics.printf(b.label, b.x - b.r, b.y - fh * 0.5, b.r * 2, "center")
    end

    love.graphics.pop()
end

return M
