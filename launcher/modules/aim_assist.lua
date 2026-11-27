-- Aim Assist / Auto-Aim module for Intravenous on Android (v0.4.1).
-- Hooks directly into playerState:handleJoyCamera(dt) so aim steering runs INSIDE
-- Intravenous's own handleCamera(dt) right BEFORE camera:mousePosition(), actor:setLookDelta(),
-- actor:approachLookAngle(), and weapon firing — ensuring zero frame lag and zero overwrite
-- across ALL gamepad modes (default cursor, Aim Snap, Twin-Stick) and touch controls.
-- Discovers living, conscious enemies via both playerActor.losList and playerActor.quadtree
-- and verifies true Line-of-Sight using Intravenous's native player:runGenericRaycast()
-- (NEVER locks or shoots through walls).

local i18n = require("modules.i18n")

local M = {
    mode = "off", -- "off", "soft", "lock"
    locked_target = nil,
    locked_sx = nil,
    locked_sy = nil,
    toast_text = nil,
    toast_timer = 0,
    on_change = nil,
    menu_hook_installed = false,
    joy_hook_installed = false,
    applied_this_frame = false,
    active_menu_buttons = setmetatable({}, { __mode = "k" }),
    -- Lightweight diagnostics for optional Debug HUD
    dbg_los = 0,
    dbg_vis = 0,
    dbg_hook = 0,
    dbg_tgt = 0,
}

local SOFT_CONE_RAD = math.rad(38)
local SOFT_AIM_CONE_RAD = math.rad(48)
local SOFT_RETICLE_PX = 180
local SOFT_MAX_DIST = 1000

local LOCK_STICK_CONE_RAD = math.rad(85)
local LOCK_MAX_DIST = 1200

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
    if type(cam.convertToScreen) == "function" then
        local ok, sx, sy = pcall(cam.convertToScreen, cam, wx, wy)
        if ok and type(sx) == "number" and type(sy) == "number" then
            return sx, sy
        end
    end
    local sx = (wx - (cam.x or 0)) * (cam.scaleX or 1)
    local sy = (wy - (cam.y or 0)) * (cam.scaleY or 1)
    return sx, sy
end

local function is_valid_enemy(obj, player)
    if not obj or obj == player or type(obj) ~= "table" then return false end
    if obj.PLAYER == true then return false end
    if obj.removed == true or obj.destroyed == true then return false end

    if type(obj.isValid) == "function" then
        local ok, v = pcall(obj.isValid, obj)
        if ok and v == false then return false end
    end

    local enemy = false
    if type(obj.isEnemy) == "function" then
        local ok, v = pcall(obj.isEnemy, obj)
        if ok then enemy = (v == true) end
    elseif obj.ENEMY == true or obj.isEnemy == true then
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

local function has_clear_los(player, px, py, obj, ex, ey)
    if type(player.runGenericRaycast) ~= "function" then
        return true
    end
    local ok, hit = pcall(player.runGenericRaycast, player, px, py, ex, ey, obj)
    if not ok then
        return false
    end
    if not hit or not hit.fixture then
        return true
    end
    if hit.fraction == 1 then
        return true
    end
    if hit.fixture == obj.fixture then
        return true
    end
    if type(obj.getFixture) == "function" then
        local okf, fix = pcall(obj.getFixture, obj)
        if okf and fix ~= nil and hit.fixture == fix then
            return true
        end
    end
    return false
end

function M.get_label()
    if M.mode == "soft" then return "SOFT" end
    if M.mode == "lock" then return "LOCK" end
    return "OFF"
end

function M.get_localized_label()
    if M.mode == "soft" then return i18n.t("IV_AIM_ASSIST_SOFT", "Soft") end
    if M.mode == "lock" then return i18n.t("IV_AIM_ASSIST_LOCK", "Auto-Aim") end
    return i18n.t("IV_AIM_ASSIST_OFF", "Off")
end

function M.get_debug_string()
    return string.format("AA:%s h=%d l=%d v=%d t=%d",
        M.get_label(), M.dbg_hook, M.dbg_los, M.dbg_vis, M.dbg_tgt)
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
        M.dbg_tgt = 0
    end
    refresh_menu_buttons()
    if show_toast then
        M.toast_text = i18n.t("IV_OPTION_AIM_ASSIST", "Aim assist") .. ": " .. M.get_localized_label()
        M.toast_timer = 1.8
    end
    if M.on_change then
        pcall(M.on_change, M.mode)
    end
end

function M.cycle_mode(show_toast, dir)
    local order = { "off", "soft", "lock" }
    local idx = 1
    for i = 1, #order do
        if order[i] == M.mode then
            idx = i
            break
        end
    end
    local step = (dir == -1) and -1 or 1
    local next_idx = ((idx - 1 + step) % #order) + 1
    M.set_mode(order[next_idx], show_toast)
end

-- Injects a native localized "Aim assist" option directly inside Intravenous's
-- Options -> Gamepad menu (right before "Twin stick mode").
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
            text = i18n.t("IV_AIM_ASSIST_DESC"),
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
        M.cycle_mode(false, 1)
        self:updateText()
    end

    function btn_cls:onJoyClick(key, joyKey)
        if joyKey == "dpleft" then
            M.cycle_mode(false, -1)
        else
            M.cycle_mode(false, 1)
        end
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
                        local aa_label = mm:createLabel(i18n.t("IV_OPTION_AIM_ASSIST", "Aim assist"), nil, mm.controlWidth, mm.controlHeight)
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
    if player.dead == true then return false end
    if type(player.isDead) == "function" then
        local okd, d = pcall(player.isDead, player)
        if okd and d then return false end
    end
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

-- Gather all living, conscious enemies within max_dist that have clear Line-of-Sight
-- (union of player.losList and player.quadtree:query verified via player:runGenericRaycast).
local function gather_visible_enemies(player, cam, px, py, max_dist)
    local sw, sh = love.graphics.getDimensions()
    local margin = 56
    local seen = {}
    local visible = {}

    local function consider(obj, already_in_los)
        if not obj or seen[obj] then return end
        seen[obj] = true
        if not is_valid_enemy(obj, player) then return end

        local ex, ey = get_entity_center(obj)
        if not ex then return end

        local wdx, wdy = ex - px, ey - py
        local wdist = math.sqrt(wdx * wdx + wdy * wdy)
        if wdist <= 6 or wdist > max_dist then return end

        local tsx, tsy = world_to_screen(cam, ex, ey)
        if tsx < -margin or tsx > sw + margin or tsy < -margin or tsy > sh + margin then
            return
        end

        if not already_in_los then
            if not has_clear_los(player, px, py, obj, ex, ey) then
                return
            end
        end

        visible[#visible + 1] = {
            obj = obj,
            ex = ex,
            ey = ey,
            sx = tsx,
            sy = tsy,
            wdist = wdist,
        }
    end

    -- 1. Enemies already confirmed in player's forward LOS list
    local los = player.losList
    local los_map = player.losMap
    local los_count = (type(los) == "table") and #los or 0
    M.dbg_los = los_count
    if los_count > 0 then
        for i = 1, los_count do
            local obj = los[i]
            local in_los = (type(los_map) ~= "table") or (los_map[obj] ~= false)
            consider(obj, in_los)
        end
    end

    -- 2. Nearby enemies in player's quadtree (handles 360-degree Auto-Aim & enemies outside narrow FOV cone)
    local qt = player.quadtree
    if qt and type(qt.query) == "function" then
        local okq, results = pcall(qt.query, qt, px - max_dist, py - max_dist, max_dist * 2, max_dist * 2)
        if okq and type(results) == "table" then
            local n = #results
            for i = 1, n do
                local obj = results[i]
                results[i] = nil -- Intravenous reuses the quadtree query table
                if obj then
                    consider(obj, false)
                end
            end
        end
    end

    M.dbg_vis = #visible
    return visible, sw
end

local function pick_best_from_list(visible, sw, mx, my, psx, psy, aim_ang, max_cone, max_dist, reticle_px)
    local best = nil
    local best_score = math.huge

    for i = 1, #visible do
        local c = visible[i]
        local ang = math.atan2(c.sy - psy, c.sx - psx)
        local ang_diff = math.abs(angle_diff(aim_ang, ang))
        local rdx, rdy = c.sx - mx, c.sy - my
        local rdist = math.sqrt(rdx * rdx + rdy * rdy)

        local in_cone = (max_cone == nil) or (ang_diff <= max_cone)
        local in_reticle = (reticle_px ~= nil) and (rdist <= reticle_px)
        if in_cone or in_reticle then
            local score = ang_diff * 1.6 + (rdist / math.max(1, sw)) * 0.85 + (c.wdist / max_dist) * 0.55
            if score < best_score then
                best_score = score
                best = c
            end
        end
    end

    return best
end

-- Core aim-assist step: called directly after playerState:handleJoyCamera(dt) inside
-- Intravenous's own handleCamera(dt) (or via post_update fallback if state doesn't call it).
function M.apply_aim_assist(dt)
    if M.mode == "off" then
        M.locked_target = nil
        M.locked_sx = nil
        M.locked_sy = nil
        M.dbg_tgt = 0
        return
    end

    local game = _G.game
    local player = game and game.playerActor
    local cam = _G.camera
    if not is_gameplay_active(player) or not cam or type(cam.setMousePosition) ~= "function" then
        M.locked_target = nil
        M.locked_sx = nil
        M.locked_sy = nil
        M.dbg_tgt = 0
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

    local cam_ang, cam_force = nil, 0
    if type(player.getCameraDirection) == "function" then
        local okc, a, f = pcall(player.getCameraDirection, player)
        if okc then
            if type(a) == "number" then cam_ang = a end
            if type(f) == "number" then cam_force = f end
        end
    end

    local aim_ang = (cam_force > 0.12 and cam_ang) or math.atan2(my - psy, mx - psx)
    local dt_clamped = math.min(0.05, math.max(0.001, dt or 0.016))

    M.applied_this_frame = true

    if M.mode == "lock" then
        -- Auto-Apuntado: ALWAYS active whenever a living, visible enemy is in clear LOS on screen.
        -- If right stick is tilted, prioritize enemies in that direction (easy target switching),
        -- falling back to full 360-degree visible LOS scan.
        local visible, sw = gather_visible_enemies(player, cam, px, py, LOCK_MAX_DIST)
        local target = nil
        if #visible > 0 then
            if cam_force > 0.18 then
                target = pick_best_from_list(visible, sw, mx, my, psx, psy, aim_ang, LOCK_STICK_CONE_RAD, LOCK_MAX_DIST, 220)
            end
            if not target then
                target = pick_best_from_list(visible, sw, mx, my, psx, psy, aim_ang, nil, LOCK_MAX_DIST, nil)
            end
        end

        if target then
            M.locked_target = target.obj
            M.locked_sx, M.locked_sy = target.sx, target.sy
            M.dbg_tgt = 1
            local dx, dy = target.sx - mx, target.sy - my
            local nx, ny
            if (dx * dx + dy * dy) <= 100 then
                nx, ny = target.sx, target.sy
            else
                local rate = math.min(1, dt_clamped * 40)
                nx = lerp(mx, target.sx, rate)
                ny = lerp(my, target.sy, rate)
            end
            pcall(cam.setMousePosition, cam, nx, ny)
        else
            M.locked_target = nil
            M.locked_sx, M.locked_sy = nil, nil
            M.dbg_tgt = 0
        end
    elseif M.mode == "soft" then
        -- Suave: magnetizes reticle when aiming, tilting right stick, or when reticle passes near an enemy.
        local visible, sw = gather_visible_enemies(player, cam, px, py, SOFT_MAX_DIST)
        local target = nil
        if #visible > 0 then
            if is_aiming or cam_force > 0.08 then
                local cone = is_aiming and SOFT_AIM_CONE_RAD or SOFT_CONE_RAD
                target = pick_best_from_list(visible, sw, mx, my, psx, psy, aim_ang, cone, SOFT_MAX_DIST, SOFT_RETICLE_PX)
            else
                -- Passive gentle magnetism only when crosshair is already close to an enemy
                target = pick_best_from_list(visible, sw, mx, my, psx, psy, aim_ang, -1, SOFT_MAX_DIST, SOFT_RETICLE_PX * 0.75)
            end
        end

        if target then
            M.locked_target = target.obj
            M.locked_sx, M.locked_sy = target.sx, target.sy
            M.dbg_tgt = 1
            local rate = math.min(1, dt_clamped * (is_aiming and 24 or 16))
            local nx = lerp(mx, target.sx, rate)
            local ny = lerp(my, target.sy, rate)
            pcall(cam.setMousePosition, cam, nx, ny)
        else
            M.locked_target = nil
            M.locked_sx, M.locked_sy = nil, nil
            M.dbg_tgt = 0
        end
    end
end

-- Wrap playerState:handleJoyCamera on the base prototype so Aim Assist runs
-- inside Intravenous's handleCamera(dt) right before actor:setLookDelta() & weapon fire.
local function ensure_joy_camera_hook(player)
    local st = player and player.state
    if type(st) ~= "table" then return end

    local owner = st
    local visited = {}
    while type(owner) == "table" and not visited[owner] do
        visited[owner] = true
        local fn = rawget(owner, "handleJoyCamera")
        if type(fn) == "function" then
            if not owner._iv_aim_assist_hooked then
                owner.handleJoyCamera = function(self, dt, ...)
                    local res = fn(self, dt, ...)
                    local g = _G.game
                    if g and self.actor == g.playerActor then
                        pcall(M.apply_aim_assist, dt)
                    end
                    return res
                end
                owner._iv_aim_assist_hooked = true
                M.joy_hook_installed = true
                M.dbg_hook = 1
            end
            return
        end
        local mt = getmetatable(owner)
        owner = (type(mt) == "table") and mt.__index or nil
    end
end

-- Called right AFTER game_update(dt): maintains hooks, toast timer, and acts as fallback
-- for any player state that did not invoke handleJoyCamera this frame.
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

    local game = _G.game
    local player = game and game.playerActor
    if player then
        ensure_joy_camera_hook(player)
    end

    if M.applied_this_frame then
        M.applied_this_frame = false
        return
    end

    M.apply_aim_assist(dt)
    M.applied_this_frame = false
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
