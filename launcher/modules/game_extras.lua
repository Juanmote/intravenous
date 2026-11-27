-- In-game Credits & Cheats module for Intravenous on Android.
-- Features:
--   1. Adds "- Ported by Juanmote -" to Intravenous's Credits (popup & end-of-game scroll).
--   2. Adds a native localized "Cheats" ("Trucos") entry to the Main Menu directly below Options.
--   3. Provides 4 toggleable cheats with full touch/mouse/gamepad navigation & persistence:
--        - Invulnerable
--        - Infinite ammo
--        - Unlock weapons
--        - Unlock levels

local i18n = require("modules.i18n")

local M = {
    cheats = {
        invulnerable   = false,
        infinite_ammo  = false,
        unlock_weapons = false,
        unlock_levels  = false,
    },
    on_change = nil,
    installed = false,
}

local active_cheats_frame = nil

local function is_player_actor(self)
    if type(self) ~= "table" then return false end
    if self.PLAYER == true then return true end
    local g = _G.game
    return g ~= nil and g.playerActor == self
end

local function apply_global_cheat_flags()
    if M.cheats.invulnerable then
        _G.GOD_MODE = true
    else
        _G.GOD_MODE = false
    end

    if M.cheats.unlock_weapons then
        _G.UNLOCK_WEAPONS = true
    else
        _G.UNLOCK_WEAPONS = false
    end
end

function M.set_cheat(name, enabled, silent)
    if M.cheats[name] == nil then return end
    M.cheats[name] = (enabled == true)
    apply_global_cheat_flags()
    if not silent and M.on_change then
        pcall(M.on_change, M.cheats)
    end
end

function M.toggle_cheat(name)
    if M.cheats[name] == nil then return end
    M.set_cheat(name, not M.cheats[name], false)
end

-- ---------------------------------------------------------------------------
-- 1. Credits injection ("- Ported by Juanmote -")
-- ---------------------------------------------------------------------------
local function install_credits()
    local g = _G.game
    if not g or type(g.CREDITS) ~= "table" then return end
    if g._iv_port_credit_added then return end

    table.insert(g.CREDITS, {
        header = i18n.t("IV_CREDITS_ANDROID_PORT", "Android port"),
        contents = { "- Ported by Juanmote -" },
    })
    g._iv_port_credit_added = true
end

-- ---------------------------------------------------------------------------
-- 2. Runtime cheat hooks (Invulnerable, Infinite Ammo, Unlock Weapons, Unlock Levels)
-- ---------------------------------------------------------------------------
local function install_runtime_cheat_hooks()
    local g = _G.game
    local act = _G.actor
    local pa = _G.playerActor
    local mm = _G.mainMenu

    -- Invulnerable safety hooks (in addition to native _G.GOD_MODE in playerActor:takeDamage)
    if type(act) == "table" then
        if type(act.changeHealth) == "function" and not act._iv_orig_changeHealth then
            act._iv_orig_changeHealth = act.changeHealth
            act.changeHealth = function(self, delta, ...)
                if M.cheats.invulnerable and is_player_actor(self) and type(delta) == "number" and delta < 0 then
                    return
                end
                return act._iv_orig_changeHealth(self, delta, ...)
            end
        end

        if type(act.die) == "function" and not act._iv_orig_die then
            act._iv_orig_die = act.die
            act.die = function(self, ...)
                if M.cheats.invulnerable and is_player_actor(self) then
                    return
                end
                return act._iv_orig_die(self, ...)
            end
        end

        -- Infinite ammo: prevent reserve ammo removal for player
        if type(act.removeAmmo) == "function" and not act._iv_orig_removeAmmo then
            act._iv_orig_removeAmmo = act.removeAmmo
            act.removeAmmo = function(self, ammoType, amount, ...)
                if M.cheats.infinite_ammo and is_player_actor(self) then
                    return
                end
                return act._iv_orig_removeAmmo(self, ammoType, amount, ...)
            end
        end
    end

    -- Infinite ammo: prevent magazine removal & top up mag right after firing
    if type(pa) == "table" then
        if type(pa.removeMag) == "function" and not pa._iv_orig_removeMag then
            pa._iv_orig_removeMag = pa.removeMag
            pa.removeMag = function(self, ...)
                if M.cheats.infinite_ammo and is_player_actor(self) then
                    return
                end
                return pa._iv_orig_removeMag(self, ...)
            end
        end

        if type(pa.removeMags) == "function" and not pa._iv_orig_removeMags then
            pa._iv_orig_removeMags = pa.removeMags
            pa.removeMags = function(self, ...)
                if M.cheats.infinite_ammo and is_player_actor(self) then
                    return
                end
                return pa._iv_orig_removeMags(self, ...)
            end
        end

        if type(pa.onFiredWeapon) == "function" and not pa._iv_orig_onFiredWeapon then
            pa._iv_orig_onFiredWeapon = pa.onFiredWeapon
            pa.onFiredWeapon = function(self, wep, ...)
                local res = pa._iv_orig_onFiredWeapon(self, wep, ...)
                if M.cheats.infinite_ammo and is_player_actor(self) and type(wep) == "table" then
                    if type(wep.magSize) == "number" and wep.magSize > 0 then
                        wep.mag = math.max(wep.mag or 0, wep.magSize)
                    end
                    if type(wep.maxCharge) == "number" and wep.maxCharge > 0 then
                        wep.charge = wep.maxCharge
                    end
                end
                return res
            end
        end
    end

    -- Unlock weapons: complement native _G.UNLOCK_WEAPONS even when playthrough is nil
    if type(g) == "table" and type(g.getWeaponUnlocked) == "function" and not g._iv_orig_getWeaponUnlocked then
        g._iv_orig_getWeaponUnlocked = g.getWeaponUnlocked
        g.getWeaponUnlocked = function(weaponID, ...)
            if M.cheats.unlock_weapons and weaponID ~= nil then
                local w = _G.weapons
                if w and type(w.registeredByID) == "table" and w.registeredByID[weaponID] then
                    return true
                end
            end
            return g._iv_orig_getWeaponUnlocked(weaponID, ...)
        end
    end

    -- Unlock levels: bypass campaign completion lock non-destructively in level select
    local function wrap_campaign_limit(camp)
        if type(camp) ~= "table" then return end
        if type(camp.getLimitCompletedLevels) == "function" and not camp._iv_orig_getLimitCompletedLevels then
            camp._iv_orig_getLimitCompletedLevels = camp.getLimitCompletedLevels
            camp.getLimitCompletedLevels = function(self, ...)
                if M.cheats.unlock_levels then
                    return false
                end
                return camp._iv_orig_getLimitCompletedLevels(self, ...)
            end
        end
    end

    if type(g) == "table" then
        if type(g.campaigns) == "table" then
            for _, c in ipairs(g.campaigns) do
                wrap_campaign_limit(c)
                local mt = getmetatable(c)
                if type(mt) == "table" and type(mt.__index) == "table" then
                    wrap_campaign_limit(mt.__index)
                end
            end
        end
        if type(g.registerCampaign) == "function" and not g._iv_orig_registerCampaign then
            g._iv_orig_registerCampaign = g.registerCampaign
            g.registerCampaign = function(data, ...)
                local res = g._iv_orig_registerCampaign(data, ...)
                wrap_campaign_limit(data)
                return res
            end
        end
    end

    if type(mm) == "table" and type(mm._fillLevels) == "function" and not mm._iv_orig_fillLevels then
        mm._iv_orig_fillLevels = mm._fillLevels
        mm._fillLevels = function(self, levelList, addedMap, category, campaign, buttonList, ...)
            if M.cheats.unlock_levels and type(campaign) == "table" then
                wrap_campaign_limit(campaign)
            end
            return mm._iv_orig_fillLevels(self, levelList, addedMap, category, campaign, buttonList, ...)
        end
    end

    apply_global_cheat_flags()
end

-- Runs every frame inside love.update() to maintain active cheats cleanly
function M.post_update(dt)
    if M.cheats.invulnerable then
        _G.GOD_MODE = true
    end
    if M.cheats.unlock_weapons then
        _G.UNLOCK_WEAPONS = true
    end

    local g = _G.game
    local player = g and g.playerActor
    if type(player) ~= "table" then return end

    if M.cheats.invulnerable and not player.dead then
        if type(player.maxHealth) == "number" and type(player.health) == "number" and player.health < player.maxHealth then
            player.health = player.maxHealth
        end
    end

    if M.cheats.infinite_ammo and not player.dead then
        local function refill_weapon(wep)
            if type(wep) ~= "table" then return end
            if type(wep.magSize) == "number" and wep.magSize > 0 then
                if (wep.mag or 0) < wep.magSize then
                    wep.mag = wep.magSize
                end
            end
            if type(wep.maxCharge) == "number" and wep.maxCharge > 0 then
                if (wep.charge or 0) < wep.maxCharge then
                    wep.charge = wep.maxCharge
                end
            end
            local atype = wep.ammoType
            if atype and type(player.ammo) == "table" then
                local cur = player.ammo[atype] or 0
                local min_reserve = math.max(tonumber(wep.ammoOnGive) or 0, (tonumber(wep.magSize) or 1) * 2, 3)
                local lim = type(player.ammoLimit) == "table" and tonumber(player.ammoLimit[atype]) or nil
                if lim and lim > 0 then
                    min_reserve = math.min(min_reserve, lim)
                end
                if cur < min_reserve then
                    player.ammo[atype] = min_reserve
                end
            end
        end

        refill_weapon(player.weapon)
        if type(player.weapons) == "table" then
            for i = 1, #player.weapons do
                refill_weapon(player.weapons[i])
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- 3. Native Cheats Modal Window + Main Menu button directly below Options
-- ---------------------------------------------------------------------------
local CHEAT_DEFS = {
    {
        id = "invulnerable",
        class_name = "IvCheatInvulnerableCheckbox",
        label_key = "IV_CHEAT_INVULNERABLE",
        label_fb = "Invulnerable",
        desc_key = "IV_CHEAT_INVULNERABLE_DESC",
    },
    {
        id = "infinite_ammo",
        class_name = "IvCheatInfiniteAmmoCheckbox",
        label_key = "IV_CHEAT_INFINITE_AMMO",
        label_fb = "Infinite ammo",
        desc_key = "IV_CHEAT_INFINITE_AMMO_DESC",
    },
    {
        id = "unlock_weapons",
        class_name = "IvCheatUnlockWeaponsCheckbox",
        label_key = "IV_CHEAT_UNLOCK_WEAPONS",
        label_fb = "Unlock weapons",
        desc_key = "IV_CHEAT_UNLOCK_WEAPONS_DESC",
    },
    {
        id = "unlock_levels",
        class_name = "IvCheatUnlockLevelsCheckbox",
        label_key = "IV_CHEAT_UNLOCK_LEVELS",
        label_fb = "Unlock levels",
        desc_key = "IV_CHEAT_UNLOCK_LEVELS_DESC",
    },
}

local function open_cheats_menu()
    local gui = _G.gui
    local mm = _G.mainMenu
    local fc = _G.frameController
    if not gui or not mm then return end

    if active_cheats_frame and type(active_cheats_frame.isValid) == "function" then
        local okv, valid = pcall(active_cheats_frame.isValid, active_cheats_frame)
        if okv and valid then
            pcall(active_cheats_frame.kill, active_cheats_frame)
            active_cheats_frame = nil
            return
        end
    end

    if type(gui.isLimitingClicks) == "function" and gui:isLimitingClicks() and type(gui.disableClickIDs) == "function" then
        pcall(gui.disableClickIDs, gui)
    end

    local _S = _G._S or function(v) return v end
    local frame_w = 480
    local pad = 10
    local row_w = frame_w - pad * 2
    local row_h = 34
    local row_gap = 8
    local header_h = 38
    local close_h = 30
    local frame_h = header_h + (#CHEAT_DEFS * (row_h + row_gap)) + close_h + 24

    local frame = gui.create("Frame")
    frame:setAnimated(false)
    frame:setAlphaTarget(1)
    frame:setSize(frame_w, frame_h)
    frame:setFont("pixellari22")
    frame:setTitle(i18n.t("IV_MENU_CHEATS", "Cheats"))
    frame:bringUp(-2000)

    local interact_items = {}
    local cur_y = _S(header_h)
    local base_depth = (type(frame.getDepth) == "function" and frame:getDepth()) or frame.depth or 0

    for row_idx, def in ipairs(CHEAT_DEFS) do
        local label_text = i18n.t(def.label_key, def.label_fb)
        local label = mm:createLabel(label_text, frame, row_w, row_h)
        label:setPos(_S(pad), cur_y)
        if type(label.setDepth) == "function" then
            label:setDepth(base_depth + row_idx * 2)
        end
        if type(label.setElementOffset) == "function" then
            label:setElementOffset(36)
        end

        -- ControlElement:draw() relies on caller color state; when siblings (Button/Checkbox)
        -- change love.graphics color or modulation, textObject can render black/invisible.
        -- Always reset color & modulation before drawing the label text.
        local orig_label_draw = label.draw
        label.draw = function(self, w, h)
            local r, g, b, a = love.graphics.getColor()
            if love.graphics.setColorModulation then
                pcall(love.graphics.setColorModulation, 1, 1, 1, 1)
            end
            love.graphics.setColor(255, 255, 255, 255)
            if self.textObject and orig_label_draw then
                orig_label_draw(self, w, h)
            elseif self.fontObject and self.text then
                love.graphics.setFont(self.fontObject)
                love.graphics.setColor(229, 233, 221, 255)
                love.graphics.print(self.text, self.textX or _S(32), self.textY or _S(6))
            end
            love.graphics.setColor(r, g, b, a)
        end

        local cb = gui.create(def.class_name)
        cb:setSize(24, 24)
        cb:setText("")
        cb:setParent(label)
        if type(cb.setDepth) == "function" then
            cb:setDepth(base_depth + row_idx * 2 + 1)
        end
        if type(label.positionElement) == "function" then
            label:positionElement(cb)
        end
        -- Vertically center checkbox inside its row
        if type(cb.getPos) == "function" and type(cb.setPos) == "function" then
            local cx = cb:getPos()
            local cy = math.floor(((label.h or _S(row_h)) - (cb.h or _S(24))) * 0.5)
            cb:setPos(cx, math.max(0, cy))
        end

        -- Allow tapping anywhere on the row label (touchscreen-friendly) to toggle the checkbox
        label.onClick = function(_, x, y, key)
            if cb and type(cb.onClick) == "function" then
                cb:onClick(x, y, key)
            end
        end

        table.insert(interact_items, cb)
        cur_y = cur_y + _S(row_h + row_gap)
    end

    -- Native Close button at bottom
    local close_btn = gui.create("Button", frame)
    close_btn:setSize(160, close_h)
    close_btn:setFont("pixellari20")
    local close_text = (_G._T and _G._T("CLOSE", "Close")) or "Close"
    close_btn:setText(close_text)
    close_btn:setPos(math.floor((_S(frame_w) - (close_btn.w or _S(160))) * 0.5), cur_y + _S(4))
    if type(close_btn.setDepth) == "function" then
        close_btn:setDepth(base_depth + (#CHEAT_DEFS + 1) * 2)
    end
    close_btn.onClick = function()
        if frame and type(frame.kill) == "function" then
            pcall(frame.kill, frame)
        end
    end
    close_btn.onJoyClick = function()
        if frame and type(frame.kill) == "function" then
            pcall(frame.kill, frame)
        end
    end
    table.insert(interact_items, close_btn)

    -- Gamepad navigation inside Cheats frame (dpup/dpdown/stick, a/dpleft/dpright, b)
    frame._iv_cur_idx = 0
    local function cycle_item(f, dir)
        local n = #interact_items
        if n == 0 then return end
        local idx = (f._iv_cur_idx or 0) + dir
        if idx < 1 then idx = n elseif idx > n then idx = 1 end
        f._iv_cur_idx = idx
        local item = interact_items[idx]
        if item and type(gui.setElementHovered) == "function" then
            gui.setElementHovered(item)
        end
    end

    local function trigger_hovered(key)
        local hov = gui.elementHovered
        if hov then
            if type(hov.onJoyClick) == "function" then
                hov:onJoyClick(gui.mouseKeys and gui.mouseKeys.LEFT, key)
            elseif type(hov.onClick) == "function" then
                hov:onClick(0, 0, gui.mouseKeys and gui.mouseKeys.LEFT)
            end
        end
        return true
    end

    local joy_controls = {
        dpup = function(f) cycle_item(f, -1); return true end,
        dpdown = function(f) cycle_item(f, 1); return true end,
        a = function(_, key) return trigger_hovered(key) end,
        dpleft = function(_, key) return trigger_hovered(key) end,
        dpright = function(_, key) return trigger_hovered(key) end,
        b = function(f) f:kill(); return true end,
    }
    if type(frame.wrapKeyPressMethod) == "function" then
        pcall(frame.wrapKeyPressMethod, frame, joy_controls)
    end
    if type(frame.addStickHandler) == "function" then
        local ref = mm.optionsVertStickHandler
        local handler = {
            inputID = (type(ref) == "table" and ref.inputID) or "lefty",
            cycleInterval = type(ref) == "table" and ref.cycleInterval or nil,
            cutoffValue = type(ref) == "table" and ref.cutoffValue or nil,
            cycleMethod = function(_, f, val)
                if type(val) == "number" and val ~= 0 then
                    cycle_item(f, val > 0 and 1 or -1)
                end
            end,
        }
        pcall(frame.addStickHandler, frame, handler)
    end

    local orig_onKill = frame.onKill
    frame.onKill = function(self, ...)
        if active_cheats_frame == self then
            active_cheats_frame = nil
        end
        if orig_onKill then
            return orig_onKill(self, ...)
        end
    end

    frame:center()
    if fc and type(fc.push) == "function" then
        fc:push(frame)
    end
    active_cheats_frame = frame
end

local function register_cheats_gui_classes()
    local gui = _G.gui
    if not gui or type(gui.register) ~= "function" then return false end

    local ui_text_color = _G.game and _G.game.UI_COLORS and _G.game.UI_COLORS.GENERIC_TEXT_COLOR or nil

    -- 1. Register the 4 native Checkbox subclasses
    for _, def in ipairs(CHEAT_DEFS) do
        local cls = {}
        cls.hoverText = {
            {
                font = "pixellari18",
                text = i18n.t(def.desc_key),
                textColor = ui_text_color,
                wrapWidth = 300,
            }
        }
        function cls:isOnFunc()
            return M.cheats[def.id] == true
        end
        function cls:checkCallback()
            M.toggle_cheat(def.id)
        end
        pcall(gui.register, def.class_name, cls, "Checkbox")
    end

    -- 2. Register Main Menu button class matching OpenOptionsMenuButton
    local open_btn = {}
    function open_btn:onClick(x, y, key)
        if not key or (gui.mouseKeys and key == gui.mouseKeys.LEFT) then
            open_cheats_menu()
        end
    end
    local ok = pcall(gui.register, "IvOpenCheatsMenuButton", open_btn, "MainMenuButton")
    return ok
end

local function install_main_menu_button()
    local mm = _G.mainMenu
    local gui = _G.gui
    if not mm or not gui or type(mm.menuCreators) ~= "table" then return end
    if mm._iv_cheats_menu_installed then return end

    local function create_cheats_button(self, data, frame)
        local btn = gui.create("IvOpenCheatsMenuButton", frame)
        if not btn then return end
        btn:setSize(self.buttonWidth, self.buttonHeight)
        btn:setFont("pixellari22")
        btn:setText(i18n.t("IV_MENU_CHEATS", "Cheats"))
        btn:addDepth(50)
        table.insert(self.menuElements, { btn, data and data[2] or nil })
    end

    -- Insert immediately below Options (createOptionsButton)
    local insert_pos = nil
    for i, entry in ipairs(mm.menuCreators) do
        if type(entry) == "table" and entry[1] == mm.createOptionsButton then
            insert_pos = i + 1
            break
        end
    end
    if insert_pos then
        table.insert(mm.menuCreators, insert_pos, { create_cheats_button, nil })
    else
        table.insert(mm.menuCreators, { create_cheats_button, nil })
    end

    mm._iv_cheats_menu_installed = true

    -- If the main menu is already open, rebuild it so the Cheats button appears immediately
    if mm.active and type(mm.open) == "function" then
        pcall(mm.open, mm)
    end
end

function M.install()
    if M.installed then return end
    install_credits()
    install_runtime_cheat_hooks()
    if register_cheats_gui_classes() then
        install_main_menu_button()
    end
    M.installed = true
end

return M
