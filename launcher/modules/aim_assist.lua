-- Aim Assist / Auto-Aim module for Intravenous on Android (v0.3.0).
-- Directly steers Intravenous's native aiming reticle (camera:setMousePosition) toward
-- living, conscious, hostile enemies in playerActor.losList (native Line-of-Sight: NEVER shoots through walls).
-- Works across ALL gamepad modes (default cursor, Aim Snap, Twin-Stick) and touch controls,
-- and integrates natively into Intravenous's in-game Options -> Gamepad menu!

local M = {
    mode = "off", -- "off", "soft", "lock"
    locked_target = nil,
    locked_sx = nil,
    locked_sy = nil,
    toast_text = nil,
    toast_timer = 0,
    on_change = nil,
    menu_hook_installed = false,
    active_menu_buttons = setmetatable({}, { __mode = "k" }),
}

local SOFT_CONE_RAD = math.rad(28)
local SOFT_RETICLE_PX = 160
local SOFT_MAX_DIST = 780

local LOCK_CONE_RAD = math.rad(72)
local LOCK_MAX_DIST = 920

local function normalize_angle(a)
    while a > math.pi do a = a - 2 * math.pi end
    while a < -math.pi do a = a + 2 * math.pi end
    return a
end

local function angle_diff(from_a, to_a)
    return normalize_angle(to_a - from_a)
end

local function lerp(a, b, t)
    return a + (b - a) * t
end

local function get_entity_center(obj)
    if not obj then return nil, nil end
    if type(obj.getCenter) == "function" then
        local ok, cx, cy = pcall(obj.getCenter, obj)
        if ok and type(cx) == "number" and type(cy) == "number" then
            return cx, cy
        end
    end
    if type(obj.getPos) == "function" then
        local ok, x, y = pcall(obj.getPos, obj)
        if ok and type(x) == "number" and type(y) == "number" then
            return x, y
        end
    end
    if type(obj.x) == "number" and type(obj.y) == "number" then
        return obj.x, obj.y
    end
    return nil, nil
end

local function world_to_screen(cam, wx, wy)
    local sx = (wx - (cam.x or 0)) * (cam.scaleX or 1)
    local sy = (wy - (cam.y or 0)) * (cam.scaleY or 1)
    return sx, sy
end

local function is_valid_enemy(obj, player)
    if not obj or obj == player or type(obj) ~= "table" then return false end

    if type(obj.isValid) == "function" then
        local ok, v = pcall(obj.isValid, obj)
        if ok and not v then return false end
    end

    local enemy = false
    if type(obj.isEnemy) == "function" then
        local ok, v = pcall(obj.isEnemy, obj)
        if ok then enemy = (v == true) end
    elseif obj.isEnemy == true then
        enemy = true
    end
    if not enemy then return false end

    if obj.dead == true then return false end
    if type(obj.isDead) == "function" then
        local ok, d = pcall(obj.isDead, obj)
        if ok and d then return false end
    end

    if obj.unconscious == true or obj.passedOut == true then return false end
    if type(obj.isUnconscious) == "function" then
        local ok, u = pcall(obj.isUnconscious, obj)
        if ok and u then return false end
    end

    if type(obj.health) == "number" and obj.health <= 0 then
        return false
    end

    return true
end

function M.get_label()
    if M.mode == "soft" then return "SOFT" end
    if M.mode == "lock" then return "LOCK" end
    return "OFF"
end

function M.get_localized_label()
    if M.mode == "soft" then return "Suave" end
    if M.mode == "lock" then return "Auto-Apuntado" end
    return "Desactivado"
end

local function refresh_menu_buttons()
    for btn in pairs(M.active_menu_buttons) do
        if btn and type(btn.updateText) == "function" then
            pcall(btn.updateText, btn)
        end
    end
end

function M.set_mode(mode, show_toast)
    if mode == "off" or mode == "soft" or mode == "lock" then
        M.mode = mode
    end
    if M.mode == "off" then
        M.locked_target = nil
        M.locked_sx = nil
        M.locked_sy = nil
    end
    refresh_menu_buttons()
    if show_toast then
        M.toast_text = "Aim Assist: " .. M.get_localized_label()
        M.toast_timer = 1.8
    end
    if M.on_change then
        pcall(M.on_change, M.mode)
    end
end

function M.cycle_mode(show_toast)
    if M.mode == "off" then
        M.set_mode("soft", show_toast)
    elseif M.mode == "soft" then
        M.set_mode("lock", show_toast)
    else
        M.set_mode("off", show_toast)
    end
end

-- Injects a native "Asistente de apuntado" option directly inside Intravenous's
-- Options -> Gamepad menu (right between "Aim snap mode" and "Twin stick mode").
function M.install_menu_hook()
    if M.menu_hook_installed then return end
    local gui = _G.gui
    if not gui or type(gui.register) ~= "function" or type(gui.create) ~= "function" then
        return
    end

    -- 1. Register native Button class matching Intravenous's exact UI style
    local btn_cls = {}
    btn_cls.hoverText = {
        {
            font = "pixellari18",
            text = "Asistente de apuntado hacia enemigos visibles en linea de vision (sin atravesar paredes). Modos: Desactivado / Suave / Auto-Apuntado. Tambien conmutable con L3+R3.",
            textColor = _G.game and _G.game.UI_COLORS and _G.game.UI_COLORS.GENERIC_TEXT_COLOR or nil,
            wrapWidth = 300,
        }
    }

    function btn_cls:init()
        if _G.fonts and type(_G.fonts.get) == "function" then
            pcall(self.setFont, self, _G.fonts.get("pixellari22"))
        end
        M.active_menu_buttons[self] = true
        self:updateText()
    end

    function btn_cls:updateText()
        pcall(self.setText, self, M.get_localized_label())
    end

    function btn_cls:onClick()
        M.cycle_mode(false)
        self:updateText()
    end

    local ok_reg = pcall(gui.register, "IvAimAssistButton", btn_cls, "Button")
    if not ok_reg then return end

    -- 2. Wrap gui.create to insert our native row right before JoyTwinStickCheckbox in Options -> Gamepad
    local orig_create = gui.create
    gui.create = function(className, ...)
        local elem = orig_create(className, ...)
        if elem and className == "JoyTwinStickCheckbox" and type(elem.setParent) == "function" then
            local orig_setParent = elem.setParent
            elem.setParent = function(self, parent, ...)
                if type(parent) == "table" then
                    parent._iv_insert_aim_assist_before = true
                end
                return orig_setParent(self, parent, ...)
            end
        elseif elem and className == "ScrollbarPanel" and type(elem.addItem) == "function" then
            local orig_addItem = elem.addItem
            elem.addItem = function(panel, item, ...)
                if type(item) == "table" and item._iv_insert_aim_assist_before then
                    item._iv_insert_aim_assist_before = nil
                    pcall(function()
                        local mm = _G.mainMenu
                        if not mm or type(mm.createLabel) ~= "function" then return end
                        local aa_btn = orig_create("IvAimAssistButton")
                        if not aa_btn then return end
                        aa_btn:setSize(mm.optionWidth or 220, 25)
                        local aa_label = mm:createLabel("Asistente de apuntado", nil, mm.controlWidth, mm.controlHeight)
                        aa_btn:setParent(aa_label)
                        aa_label:positionElement(aa_btn)
                        orig_addItem(panel, aa_label)
                        if type(panel.interactItems) == "table" then
                            table.insert(panel.interactItems, aa_btn)
                        end
                    end)
                end
                return orig_addItem(panel, item, ...)
            end
        end
        return elem
    end

    M.menu_hook_installed = true
end

local function is_gameplay_active(player)
    if not player then return false end
    if player.inputEnabled == false then return false end
    local mm = _G.mainMenu
    if mm and (mm.active == true or mm.isOpen == true) then
        return false
    end
    local fc = _G.frameController
    if fc and type(fc.getFrameCount) == "function" then
        local ok, cnt = pcall(fc.getFrameCount, fc)
        if ok and type(cnt) == "number" and cnt > 0 then
            return false
        end
    end
    return true
end

local function find_best_target(player, cam, mx, my, psx, psy, px, py, max_cone, max_dist, reticle_px)
    local los = player.losList
    if type(los) ~= "table" or #los == 0 then
        return nil, nil, nil
    end

    local aim_ang = math.atan2(my - psy, mx - psx)
    local sw, sh = love.graphics.getDimensions()
    local margin = 48

    local best_obj = nil
    local best_sx, best_sy = nil, nil
    local best_score = math.huge

    for i = 1, #los do
        local obj = los[i]
        if is_valid_enemy(obj, player) then
            local ex, ey = get_entity_center(obj)
            if ex then
                local wdx, wdy = ex - px, ey - py
                local wdist = math.sqrt(wdx * wdx + wdy * wdy)
                if wdist > 8 and wdist <= max_dist then
                    local tsx, tsy = world_to_screen(cam, ex, ey)
                    if tsx >= -margin and tsx <= sw + margin and tsy >= -margin and tsy <= sh + margin then
                        local ang = math.atan2(tsy - psy, tsx - psx)
                        local ang_diff = math.abs(angle_diff(aim_ang, ang))
                        local rdx, rdy = tsx - mx, tsy - my
                        local rdist = math.sqrt(rdx * rdx + rdy * rdy)

                        local in_cone = (ang_diff <= max_cone)
                        local in_reticle = (reticle_px and rdist <= reticle_px)
                        if in_cone or in_reticle then
                            local score = ang_diff * 1.8 + (rdist / math.max(1, sw)) * 0.9 + (wdist / max_dist) * 0.35
                            if score < best_score then
                                best_score = score
                                best_obj = obj
                                best_sx, best_sy = tsx, tsy
                            end
                        end
                    end
                end
            end
        end
    end

    return best_obj, best_sx, best_sy
end

-- Called right AFTER game_update(dt) so we magnetize/lock the aiming reticle (camera:setMousePosition)
-- cleanly in all gamepad modes (cursor, Aim Snap, Twin-Stick) and touch controls.
function M.post_update(dt)
    if M.toast_timer > 0 then
        M.toast_timer = math.max(0, M.toast_timer - (dt or 0))
        if M.toast_timer == 0 then
            M.toast_text = nil
        end
    end

    if not M.menu_hook_installed then
        M.install_menu_hook()
    end

    if M.mode == "off" then
        M.locked_target = nil
        M.locked_sx = nil
        M.locked_sy = nil
        return
    end

    local game = _G.game
    local player = game and game.playerActor
    local cam = _G.camera
    if not is_gameplay_active(player) or not cam or type(cam.setMousePosition) ~= "function" then
        M.locked_target = nil
        M.locked_sx = nil
        M.locked_sy = nil
        return
    end

    local px, py = get_entity_center(player)
    if not px then return end
    local psx, psy = world_to_screen(cam, px, py)

    local mx = tonumber(cam.mouseX) or psx
    local my = tonumber(cam.mouseY) or psy

    local is_aiming = (player.aiming == true)
    if type(player.getAiming) == "function" then
        local oka, va = pcall(player.getAiming, player)
        if oka then is_aiming = (va == true) end
    end

    local cam_force = 0
    if type(player.getCameraDirection) == "function" then
        local okc, _, f = pcall(player.getCameraDirection, player)
        if okc and type(f) == "number" then cam_force = f end
    end

    local active = is_aiming or (cam_force > 0.10)
    if not active then
        M.locked_target = nil
        M.locked_sx = nil
        M.locked_sy = nil
        return
    end

    local dt_clamped = math.min(0.05, math.max(0.001, dt or 0.016))

    if M.mode == "soft" then
        local cone = is_aiming and (SOFT_CONE_RAD * 1.25) or SOFT_CONE_RAD
        local target, tsx, tsy = find_best_target(player, cam, mx, my, psx, psy, px, py, cone, SOFT_MAX_DIST, SOFT_RETICLE_PX)
        if target and tsx then
            M.locked_target = target
            M.locked_sx, M.locked_sy = tsx, tsy
            local rate = math.min(1, dt_clamped * (is_aiming and 20 or 14))
            local nx = lerp(mx, tsx, rate)
            local ny = lerp(my, tsy, rate)
            pcall(cam.setMousePosition, cam, nx, ny)
        else
            M.locked_target = nil
            M.locked_sx, M.locked_sy = nil, nil
        end
    elseif M.mode == "lock" then
        -- When holding AIM with neutral stick, scan full 360 deg of visible LOS enemies; otherwise +/-72 deg cone
        local cone = (cam_force > 0.15) and LOCK_CONE_RAD or math.pi
        local target, tsx, tsy = find_best_target(player, cam, mx, my, psx, psy, px, py, cone, LOCK_MAX_DIST, 240)
        if target and tsx then
            M.locked_target = target
            M.locked_sx, M.locked_sy = tsx, tsy
            local rate = math.min(1, dt_clamped * 34)
            local nx = lerp(mx, tsx, rate)
            local ny = lerp(my, tsy, rate)
            pcall(cam.setMousePosition, cam, nx, ny)
        else
            M.locked_target = nil
            M.locked_sx, M.locked_sy = nil, nil
        end
    end
end

-- Keep legacy M.update alias just in case
M.update = M.post_update

-- Quick-toggle gamepad combo: L3 + R3 (leftstick + rightstick)
function M.on_gamepadpressed(joystick, button)
    if not joystick or not joystick.isGamepadDown then return false end
    if (button == "rightstick" and joystick:isGamepadDown("leftstick"))
    or (button == "leftstick" and joystick:isGamepadDown("rightstick")) then
        M.cycle_mode(true)
        return true
    end
    return false
end

function M.draw()
    local draw_reticle = (M.mode ~= "off" and M.locked_target ~= nil and M.locked_sx ~= nil and M.locked_sy ~= nil)
    if not draw_reticle and not M.toast_text then return end

    love.graphics.push("all")
    love.graphics.origin()
    love.graphics.setShader()
    love.graphics.setCanvas()
    love.graphics.setScissor()
    love.graphics.setBlendMode("alpha")

    -- Subtle tactical lock-on diamond on the assisted/locked enemy (Intravenous uses 0..255 setColor)
    if draw_reticle then
        local cam = _G.camera
        local tx, ty = M.locked_sx, M.locked_sy
        if cam and M.locked_target then
            local ex, ey = get_entity_center(M.locked_target)
            if ex then
                tx, ty = world_to_screen(cam, ex, ey)
            end
        end
        local r = (M.mode == "lock") and 16 or 14
        if M.mode == "lock" then
            love.graphics.setColor(245, 70, 75, 220)
        else
            love.graphics.setColor(64, 230, 175, 195)
        end
        love.graphics.setLineWidth(1.8)
        love.graphics.polygon("line", tx, ty - r, tx + r, ty, tx, ty + r, tx - r, ty)
        love.graphics.circle("fill", tx, ty, 2.2)
    end

    -- Mode switch toast banner
    if M.toast_text then
        local w = love.graphics.getWidth()
        local alpha = math.min(1, M.toast_timer * 2.2)
        local bw, bh = 280, 32
        local bx = (w - bw) * 0.5
        local by = 16

        love.graphics.setColor(14, 18, 24, 215 * alpha)
        love.graphics.rectangle("fill", bx, by, bw, bh, 7, 7)
        if M.mode == "lock" then
            love.graphics.setColor(240, 72, 76, 235 * alpha)
        elseif M.mode == "soft" then
            love.graphics.setColor(64, 224, 174, 235 * alpha)
        else
            love.graphics.setColor(160, 175, 190, 210 * alpha)
        end
        love.graphics.setLineWidth(1.5)
        love.graphics.rectangle("line", bx, by, bw, bh, 7, 7)
        love.graphics.setColor(255, 255, 255, 245 * alpha)
        local font = love.graphics.getFont()
        local fh = font and font:getHeight() or 14
        love.graphics.printf(M.toast_text, bx, by + (bh - fh) * 0.5, bw, "center")
    end

    love.graphics.pop()
end

return M
