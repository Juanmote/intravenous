-- Aim Assist / Auto-Aim module for Intravenous on Android (works with physical gamepads & touch controls).
-- Uses Intravenous's native Line-of-Sight list (playerActor.losList) so it NEVER targets enemies through walls,
-- and filters out dead, unconscious, or non-hostile actors.
--
-- Modes:
--   * "off"  : Native unassisted aiming
--   * "soft" : Magnetic aim assist within a +/-32 deg cone of the right stick toward visible enemies
--   * "lock" : Full auto-aim lock-on to the best visible enemy when aiming or moving the right stick

local M = {
    mode = "off", -- "off", "soft", "lock"
    locked_target = nil,
    toast_text = nil,
    toast_timer = 0,
    on_change = nil, -- optional callback to persist settings
}

local SOFT_CONE_RAD = math.rad(32)
local SOFT_MAX_DIST = 720
local SOFT_STRENGTH = 0.78

local LOCK_CONE_RAD = math.rad(68)
local LOCK_MAX_DIST = 840

local function normalize_angle(a)
    while a > math.pi do a = a - 2 * math.pi end
    while a < -math.pi do a = a + 2 * math.pi end
    return a
end

local function angle_diff(from_a, to_a)
    return normalize_angle(to_a - from_a)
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

local function is_valid_enemy(obj, player)
    if not obj or obj == player then return false end
    if type(obj) ~= "table" then return false end

    -- Must be valid if method exists
    if type(obj.isValid) == "function" then
        local ok, v = pcall(obj.isValid, obj)
        if ok and not v then return false end
    end

    -- Must be hostile / enemy NPC
    local enemy = false
    if type(obj.isEnemy) == "function" then
        local ok, v = pcall(obj.isEnemy, obj)
        if ok then enemy = (v == true) end
    elseif obj.isEnemy == true or obj.registeredNPC == true then
        enemy = true
    end
    if not enemy then return false end

    -- Skip dead enemies
    if obj.dead == true then return false end
    if type(obj.isDead) == "function" then
        local ok, d = pcall(obj.isDead, obj)
        if ok and d then return false end
    end

    -- Skip unconscious / neutralized enemies
    if obj.unconscious == true or obj.passedOut == true then return false end
    if type(obj.isUnconscious) == "function" then
        local ok, u = pcall(obj.isUnconscious, obj)
        if ok and u then return false end
    end

    -- Check health > 0 if present
    if type(obj.health) == "number" and obj.health <= 0 then
        return false
    end

    return true
end

local function find_best_target(player, stick_ang, max_cone, max_dist)
    local los = player.losList
    if type(los) ~= "table" or #los == 0 then
        return nil, nil, nil
    end

    local px, py = get_entity_center(player)
    if not px then return nil, nil, nil end

    local best_obj = nil
    local best_ang = nil
    local best_score = math.huge

    for i = 1, #los do
        local obj = los[i]
        if is_valid_enemy(obj, player) then
            local ex, ey = get_entity_center(obj)
            if ex then
                local dx, dy = ex - px, ey - py
                local dist = math.sqrt(dx * dx + dy * dy)
                if dist > 8 and dist <= max_dist then
                    local ang = math.atan2(dy, dx)
                    local diff = stick_ang and math.abs(angle_diff(stick_ang, ang)) or 0
                    if diff <= max_cone then
                        -- Prefer targets closer to stick direction, with slight distance tie-breaker
                        local score = diff * 1.6 + (dist / max_dist) * 0.45
                        if score < best_score then
                            best_score = score
                            best_obj = obj
                            best_ang = ang
                        end
                    end
                end
            end
        end
    end

    return best_obj, best_ang, best_score
end

function M.set_mode(mode, show_toast)
    if mode == "off" or mode == "soft" or mode == "lock" then
        M.mode = mode
    end
    if M.mode == "off" then
        M.locked_target = nil
    end
    if show_toast then
        local label = (M.mode == "off" and "OFF")
            or (M.mode == "soft" and "SOFT (Asistente)")
            or "LOCK (Auto-Apuntado)"
        M.toast_text = "Aim Assist: " .. label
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

function M.get_label()
    if M.mode == "soft" then return "SOFT" end
    if M.mode == "lock" then return "LOCK" end
    return "OFF"
end

local function ensure_player_hook(player)
    if not player or player._iv_aim_assist_hooked then return end
    if type(player.setCameraDirection) ~= "function" then return end

    local orig_setCamDir = player.setCameraDirection
    player._iv_orig_setCameraDirection = orig_setCamDir
    player._iv_aim_assist_hooked = true

    player.setCameraDirection = function(self, xDir, yDir, ...)
        if M.mode == "off" then
            M.locked_target = nil
            return orig_setCamDir(self, xDir, yDir, ...)
        end

        local x = tonumber(xDir) or 0
        local y = tonumber(yDir) or 0
        local mag = math.sqrt(x * x + y * y)

        if M.mode == "soft" then
            if mag > 0.15 then
                local stick_ang = math.atan2(y, x)
                local cone = self.aiming and (SOFT_CONE_RAD * 1.25) or SOFT_CONE_RAD
                local target, target_ang = find_best_target(self, stick_ang, cone, SOFT_MAX_DIST)
                if target and target_ang then
                    M.locked_target = target
                    local blended = stick_ang + angle_diff(stick_ang, target_ang) * SOFT_STRENGTH
                    return orig_setCamDir(self, math.cos(blended) * mag, math.sin(blended) * mag, ...)
                end
            end
            M.locked_target = nil
            return orig_setCamDir(self, xDir, yDir, ...)
        elseif M.mode == "lock" then
            local stick_ang = (mag > 0.12) and math.atan2(y, x) or nil
            local cone = stick_ang and LOCK_CONE_RAD or math.pi
            if stick_ang or self.aiming then
                local target, target_ang = find_best_target(self, stick_ang, cone, LOCK_MAX_DIST)
                if target and target_ang then
                    M.locked_target = target
                    local out_mag = math.max(mag, 0.90)
                    return orig_setCamDir(self, math.cos(target_ang) * out_mag, math.sin(target_ang) * out_mag, ...)
                end
            end
            M.locked_target = nil
            return orig_setCamDir(self, xDir, yDir, ...)
        end

        return orig_setCamDir(self, xDir, yDir, ...)
    end
end

function M.update(dt)
    if M.toast_timer > 0 then
        M.toast_timer = math.max(0, M.toast_timer - (dt or 0))
        if M.toast_timer == 0 then
            M.toast_text = nil
        end
    end

    local game = _G.game
    local player = game and game.playerActor
    if not player then
        M.locked_target = nil
        return
    end

    ensure_player_hook(player)

    -- In LOCK mode, while holding AIM even with neutral stick, continuously track the closest visible enemy
    if M.mode == "lock" and player.aiming and player._iv_orig_setCameraDirection then
        local cx = tonumber(player.camDirX) or 0
        local cy = tonumber(player.camDirY) or 0
        local mag = math.sqrt(cx * cx + cy * cy)
        local stick_ang = (mag > 0.15) and math.atan2(cy, cx) or nil
        local cone = stick_ang and LOCK_CONE_RAD or math.pi
        local target, target_ang = find_best_target(player, stick_ang, cone, LOCK_MAX_DIST)
        if target and target_ang then
            M.locked_target = target
            local out_mag = math.max(mag, 0.90)
            pcall(player._iv_orig_setCameraDirection, player, math.cos(target_ang) * out_mag, math.sin(target_ang) * out_mag)
        else
            M.locked_target = nil
        end
    elseif M.locked_target and not is_valid_enemy(M.locked_target, player) then
        M.locked_target = nil
    end
end

-- Check quick-toggle gamepad combo: L3 + R3 (leftstick + rightstick)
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
    if not M.toast_text then return end
    love.graphics.push("all")
    love.graphics.origin()
    love.graphics.setShader()
    love.graphics.setCanvas()
    love.graphics.setScissor()
    love.graphics.setBlendMode("alpha")

    local w = love.graphics.getWidth()
    local alpha = math.min(1, M.toast_timer * 2.2)
    local bw, bh = 270, 32
    local bx = (w - bw) * 0.5
    local by = 16

    -- Intravenous patches setColor to 0..255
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
    love.graphics.pop()
end

return M
