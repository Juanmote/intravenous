-- Intravenous Android Launcher (v1.0.0 — Standalone Engine + Launcher, zero copyrighted assets)
-- Features:
--   * Native Android file picker (SAF) + MicroSD external storage + uncompressed STORED ZIP fast-load
--   * Instant direct launch straight into Intravenous (0s splash); access options via Android App Shortcut
--   * Clean suspend/resume (OpenAL device pause + Lua focus guard) and full process exit on quit
--   * Configurable Aim Assist (OFF / SOFT / LOCK) using native Line-of-Sight + L3+R3 quick toggle
--   * Translucent tactical virtual touch controls with automatic hide when physical gamepad is detected

local exe_mounter    = require("modules.exe_mounter")
local bytecode_diag  = require("modules.bytecode_diag")
local steam_stub     = require("modules.steam_stub")
local shader_compat  = require("modules.shader_compat")
local android_compat = require("modules.android_compat")
local touch_controls = require("modules.touch_controls")
local aim_assist     = require("modules.aim_assist")
local i18n           = require("modules.i18n")
local post_fx        = require("modules.post_fx")
local game_extras    = require("modules.game_extras")

local SETTINGS_FILE = "launcher_settings.txt"

local state = {
    mode = "menu", -- "menu", "importing"
    candidates = {},
    selected_idx = 1,
    storage_dirs = {},
    storage_idx = 1,
    menu_idx = 1,
    status = "Select your Steam intravenous.exe (or .zip) to begin.",
    diag_lines = {},
    steam_stub_enabled = true,
    debug_hud = false,
    auto_launch = true,
    show_diag = false,
    runtime = nil,
    import_progress = 0,
    import_message = "",
    launched = false,
}

local function save_settings()
    local lines = {
        "touch_mode=" .. tostring(touch_controls.mode),
        "aim_assist=" .. tostring(aim_assist.mode),
        "debug_hud=" .. tostring(state.debug_hud),
        "auto_launch=" .. tostring(state.auto_launch),
        "storage_idx=" .. tostring(state.storage_idx),
        "video_filter=" .. tostring(post_fx.filter),
        "video_color=" .. tostring(post_fx.color),
        "cheat_invulnerable=" .. tostring(game_extras.cheats.invulnerable),
        "cheat_infinite_ammo=" .. tostring(game_extras.cheats.infinite_ammo),
        "cheat_unlock_weapons=" .. tostring(game_extras.cheats.unlock_weapons),
        "cheat_unlock_levels=" .. tostring(game_extras.cheats.unlock_levels),
    }
    pcall(love.filesystem.write, SETTINGS_FILE, table.concat(lines, "\n") .. "\n")
end

aim_assist.on_change = function()
    save_settings()
end

post_fx.on_change = function()
    save_settings()
end

game_extras.on_change = function()
    save_settings()
end

touch_controls.on_custom_action = function(code)
    if code == "aim_assist" then
        aim_assist.cycle_mode(true)
    end
end

local function load_settings()
    local data = love.filesystem.read(SETTINGS_FILE)
    if not data then return end
    for line in data:gmatch("[^\r\n]+") do
        local k, v = line:match("^([^=]+)=(.+)$")
        if k == "touch_mode" then
            touch_controls.set_mode(v)
        elseif k == "aim_assist" then
            aim_assist.set_mode(v, false)
        elseif k == "debug_hud" then
            state.debug_hud = (v == "true")
        elseif k == "auto_launch" then
            state.auto_launch = (v ~= "false")
        elseif k == "storage_idx" then
            state.storage_idx = math.max(1, tonumber(v) or 1)
        elseif k == "video_filter" then
            post_fx.set_filter(v)
        elseif k == "video_color" then
            post_fx.set_color(v)
        elseif k == "cheat_invulnerable" then
            game_extras.set_cheat("invulnerable", v == "true", true)
        elseif k == "cheat_infinite_ammo" then
            game_extras.set_cheat("infinite_ammo", v == "true", true)
        elseif k == "cheat_unlock_weapons" then
            game_extras.set_cheat("unlock_weapons", v == "true", true)
        elseif k == "cheat_unlock_levels" then
            game_extras.set_cheat("unlock_levels", v == "true", true)
        end
    end
end

local function get_selected_storage()
    if #state.storage_dirs == 0 then
        return { removable = false, label = "App Save Dir", path = love.filesystem.getSaveDirectory() }
    end
    local idx = math.min(state.storage_idx, #state.storage_dirs)
    return state.storage_dirs[idx]
end

local function build_menu_items()
    local stor = get_selected_storage()
    local items = {}
    if exe_mounter.mounted then
        table.insert(items, { id = "launch", label = "PLAY INTRAVENOUS", primary = true })
    end
    if exe_mounter.has_native_picker() then
        table.insert(items, { id = "pick", label = exe_mounter.mounted and "Re-import / Unpack intravenous.exe (Fastest Boot)" or "SELECT intravenous.exe / .zip", primary = not exe_mounter.mounted })
    else
        table.insert(items, { id = "scan_mount", label = "Scan & Mount intravenous.exe", primary = not exe_mounter.mounted })
    end
    table.insert(items, { id = "storage", label = "Storage: " .. stor.label })
    if love.filesystem._ivExportSaves then
        table.insert(items, { id = "export_saves", label = "Export Saves (Backup .zip)" })
        table.insert(items, { id = "import_saves", label = "Import Saves (Restore .zip)" })
    end
    if love.filesystem._ivImportMod then
        table.insert(items, { id = "import_mod", label = "Import Local Mod (.zip)" })
    end
    table.insert(items, { id = "aimassist", label = "Aim Assist (also in Game Options): " .. aim_assist.get_localized_label() })
    table.insert(items, { id = "touch", label = "Touch Controls: " .. touch_controls.mode:upper() .. (touch_controls.physical_gamepad_connected and " (Gamepad)" or "") })
    table.insert(items, { id = "autolaunch", label = "Direct Launch (Skip Menu): " .. (state.auto_launch and "ON" or "OFF") })
    table.insert(items, { id = "debughud", label = "Debug FPS/Res HUD: " .. (state.debug_hud and "ON" or "OFF") })
    table.insert(items, { id = "diag", label = state.show_diag and "Hide Diagnostics" or "Bytecode Diagnostics" })
    if state.show_diag then
        table.insert(items, { id = "copy_log", label = "Copy Diagnostic Log" })
    end
    table.insert(items, { id = "exit", label = "Exit / Salir" })
    return items
end

local function refresh_scan_and_automount(mount_point)
    state.storage_dirs = exe_mounter.get_storage_dirs()
    if state.storage_idx > #state.storage_dirs then
        state.storage_idx = 1
    end
    state.candidates = exe_mounter.scan()
    if #state.candidates > 0 then
        state.selected_idx = 1
        local best = state.candidates[1]
        local mp = (mount_point ~= nil) and mount_point or exe_mounter.MOUNT_POINT
        local ok, msg = exe_mounter.mount_candidate(best, mp, get_selected_storage().path)
        if ok then
            state.status = "Ready (" .. best.storage_label .. ")"
            return true
        else
            state.status = "Found file but mount failed: " .. tostring(msg)
        end
    else
        state.status = "No intravenous.exe configured yet. Select your Steam copy below."
    end
    return false
end

local function save_and_copy_error(tag, tb, extra_trace)
    local parts = { "=== " .. tag .. " ===", tostring(tb) }
    if extra_trace and #extra_trace > 0 then
        table.insert(parts, "")
        table.insert(parts, "=== REQUIRE TRACE (last calls) ===")
        local start_i = math.max(1, #extra_trace - 29)
        for i = start_i, #extra_trace do
            table.insert(parts, extra_trace[i])
        end
    end
    local report = table.concat(parts, "\n") .. "\n"
    pcall(love.filesystem.write, "launch_error.txt", report)
    pcall(love.system.setClipboardText, report)
    for line in report:gmatch("[^\r\n]+") do
        table.insert(state.diag_lines, line)
    end
end

local orig_setColor_01 = love.graphics and love.graphics.setColor or nil
local last_boot_draw_t = -1

local function draw_boot_progress(pct, msg, force)
    if not love.graphics or not love.graphics.isActive or not love.graphics.isActive() then
        return
    end
    local now = love.timer and love.timer.getTime and love.timer.getTime() or 0
    if not force and last_boot_draw_t >= 0 and (now - last_boot_draw_t) < 0.25 then
        return
    end
    last_boot_draw_t = now
    pcall(function()
        local setCol = orig_setColor_01 or love.graphics.setColor
        local w, h = love.graphics.getDimensions()
        if w <= 0 or h <= 0 then return end
        local p = math.max(0.02, math.min(1.0, tonumber(pct) or 0))

        love.graphics.push("all")
        love.graphics.origin()
        love.graphics.setShader()
        love.graphics.setCanvas()
        love.graphics.setScissor()
        love.graphics.setBlendMode("alpha")
        love.graphics.clear(0.05, 0.06, 0.08, 1)

        local cy = h * 0.45
        setCol(0.88, 0.22, 0.24, 1)
        love.graphics.printf("INTRAVENOUS", 0, cy - 38, w, "center")

        local bw = math.min(420, w * 0.68)
        local bh = 12
        local bx = (w - bw) * 0.5
        local by = cy + 6

        setCol(0.14, 0.17, 0.22, 1)
        love.graphics.rectangle("fill", bx, by, bw, bh, 5, 5)
        setCol(0.88, 0.22, 0.24, 1)
        love.graphics.rectangle("fill", bx, by, bw * p, bh, 5, 5)
        setCol(0.35, 0.42, 0.50, 0.7)
        love.graphics.setLineWidth(1.2)
        love.graphics.rectangle("line", bx, by, bw, bh, 5, 5)

        setCol(0.76, 0.82, 0.88, 1)
        love.graphics.printf(string.format("%s  (%d%%)", tostring(msg or "Cargando..."), math.floor(p * 100)),
            0, by + 22, w, "center")
        love.graphics.pop()
        love.graphics.present()
    end)
end

local function do_launch_game()
    if state.launched then return end
    if not exe_mounter.mounted then
        state.status = "Select intravenous.exe first!"
        state.mode = "menu"
        return
    end

    orig_setColor_01 = orig_setColor_01 or (love.graphics and love.graphics.setColor)
    draw_boot_progress(0.08, "Inicializando entorno...")

    if state.steam_stub_enabled then
        steam_stub.install({ force_preload = false })
    end
    shader_compat.install()
    android_compat.install()
    _G.ffi_OpenGL_lib = _G.ffi_OpenGL_lib or "GLESv2"
    _G.arg = _G.arg or {}

    local saved_loaded = {}
    for k, v in pairs(package.loaded) do
        saved_loaded[k] = v
    end

    draw_boot_progress(0.14, "Montando archivos del juego...")
    if not exe_mounter.remount_at_root() then
        state.status = "[ERR] Failed to mount archive at root"
        state.mode = "menu"
        return
    end

    local boot_active = true
    local boot_req_count = 0
    local boot_shader_count = 0
    local req_trace = {}
    local req_trace_idx = 0
    local orig_require = _G.require
    _G.require = function(modname)
        req_trace_idx = (req_trace_idx % 25) + 1
        req_trace[req_trace_idx] = tostring(modname)
        if boot_active then
            boot_req_count = boot_req_count + 1
            if boot_req_count % 30 == 0 then
                local pct = 0.16 + math.min(0.46, (boot_req_count / 380) * 0.46)
                draw_boot_progress(pct, "Cargando modulos...")
            end
        end
        return orig_require(modname)
    end

    local orig_newShader = love.graphics and love.graphics.newShader
    if orig_newShader then
        love.graphics.newShader = function(...)
            local sh = orig_newShader(...)
            if boot_active then
                boot_shader_count = boot_shader_count + 1
                if boot_shader_count == 1 or boot_shader_count % 8 == 0 then
                    local pct = 0.62 + math.min(0.32, (boot_shader_count / 49) * 0.32)
                    draw_boot_progress(pct, string.format("Compilando shaders (%d/49)...", math.min(49, boot_shader_count)))
                end
            end
            return sh
        end
    end

    local orig_errorhandler = love.errorhandler or love.errhand
    love.errorhandler = function(msg)
        local tb = debug.traceback("Error: " .. tostring(msg), 2)
        save_and_copy_error("RUNTIME ERROR (copied to clipboard)", tb, req_trace)
        if orig_errorhandler then
            return orig_errorhandler(msg .. "\n\n[Traceback copied to clipboard]")
        end
    end

    local orig_co_resume = coroutine.resume
    coroutine.resume = function(co, ...)
        local res = { orig_co_resume(co, ...) }
        if res[1] == false then
            local tb = tostring(res[2]) .. "\n" .. debug.traceback(co)
            save_and_copy_error("COROUTINE ERROR (copied to clipboard)", tb, req_trace)
        end
        return unpack(res)
    end

    local cb_names = {
        "update", "draw", "resize", "keypressed", "keyreleased",
        "mousepressed", "mousereleased", "mousemoved",
        "touchpressed", "touchmoved", "touchreleased",
        "gamepadpressed", "gamepadreleased", "gamepadaxis",
        "joystickadded", "joystickremoved",
    }
    local saved_cbs = {}
    for _, name in ipairs(cb_names) do
        saved_cbs[name] = love[name]
        love[name] = nil
    end

    package.loaded["main"] = nil
    package.loaded["conf"] = nil

    local ok, err = xpcall(function()
        if love.filesystem.getInfo("conf.lua") then
            local conf_chunk, cerr = love.filesystem.load("conf.lua")
            if not conf_chunk then error("Failed to load conf.lua: " .. tostring(cerr)) end
            conf_chunk()
        end

        local main_chunk, lerr = love.filesystem.load("main.lua")
        if not main_chunk then error("Failed to load main.lua: " .. tostring(lerr)) end
        main_chunk()

        local last_err_banner = nil
        local prev_co = coroutine.resume
        coroutine.resume = function(co, ...)
            local res = { prev_co(co, ...) }
            if res[1] == false then
                last_err_banner = "COROUTINE ERR: " .. tostring(res[2])
            end
            return unpack(res)
        end

        local game_threaderror = love.threaderror
        love.threaderror = function(thread, errstr)
            last_err_banner = "THREAD ERR: " .. tostring(errstr)
            save_and_copy_error("THREAD ERROR (copied to clipboard)", tostring(errstr), req_trace)
            if game_threaderror then return game_threaderror(thread, errstr) end
        end

        if love.load then
            love.load(_G.arg)
        end

        -- Persist learned shader strategies in a single write so next boot compiles with 0 retries
        pcall(shader_compat.flush_cache)

        draw_boot_progress(0.98, "Iniciando Intravenous...", true)
        boot_active = false
        if orig_newShader then
            love.graphics.newShader = orig_newShader
        end

        -- Inject multi-language strings (8 languages) into Intravenous's translation table
        pcall(i18n.install_into_game)

        -- Inject native localized "Aim assist" option into Options -> Gamepad
        pcall(aim_assist.install_menu_hook)

        -- Inject native localized Filter & Colors options into Options -> General (below Brightness)
        pcall(post_fx.install)

        -- Inject "- Ported by Juanmote -" into Credits & native "Cheats" menu below Options
        pcall(game_extras.install)

        -- Enforce native edge-to-edge fullscreen resolution across 16:9, 4:3, and 1:1
        android_compat.enforceFullscreenResolution()

        -- Wire virtual touch controls + physical gamepad auto-hide into Intravenous
        touch_controls.in_game = true
        touch_controls.refresh_gamepad_state()
        touch_controls.layout(love.graphics.getDimensions())

        local game_resize = love.resize
        love.resize = function(w, h)
            if game_resize then game_resize(w, h) end
            android_compat.enforceFullscreenResolution()
            touch_controls.layout(w, h)
        end

        local game_joyadd = love.joystickadded
        love.joystickadded = function(j)
            touch_controls.refresh_gamepad_state()
            if game_joyadd then game_joyadd(j) end
        end

        local game_joyrem = love.joystickremoved
        love.joystickremoved = function(j)
            touch_controls.refresh_gamepad_state()
            if game_joyrem then game_joyrem(j) end
        end

        local game_gpp = love.gamepadpressed
        love.gamepadpressed = function(j, btn)
            touch_controls.on_physical_gamepad_activity(j)
            if aim_assist.on_gamepadpressed(j, btn) then return end
            if game_gpp then game_gpp(j, btn) end
        end

        local game_gpa = love.gamepadaxis
        love.gamepadaxis = function(j, axis, val)
            if math.abs(val or 0) > 0.25 then
                touch_controls.on_physical_gamepad_activity(j)
            end
            if game_gpa then game_gpa(j, axis, val) end
        end

        local game_tp = love.touchpressed
        love.touchpressed = function(id, x, y, dx, dy, pressure)
            if touch_controls.touchpressed(id, x, y) then return end
            if game_tp then game_tp(id, x, y, dx, dy, pressure) end
        end

        local game_tm = love.touchmoved
        love.touchmoved = function(id, x, y, dx, dy, pressure)
            if touch_controls.touchmoved(id, x, y) then return end
            if game_tm then game_tm(id, x, y, dx, dy, pressure) end
        end

        local game_tr = love.touchreleased
        love.touchreleased = function(id, x, y, dx, dy, pressure)
            if touch_controls.touchreleased(id) then return end
            if game_tr then game_tr(id, x, y, dx, dy, pressure) end
        end

        -- Prevent synthetic touch clicks on virtual controls from also clicking Intravenous UI underneath
        local game_mp = love.mousepressed
        love.mousepressed = function(x, y, button, istouch, presses)
            if istouch and touch_controls.visible then
                for _, t in pairs(touch_controls.active_touches) do
                    if t then return end
                end
            end
            if game_mp then game_mp(x, y, button, istouch, presses) end
        end

        -- Clean suspend/resume when console sleeps or app is minimized
        local app_paused = false
        local paused_sources = nil
        local saved_master_vol = nil

        local function set_app_paused(paused)
            if paused == app_paused then return end
            app_paused = paused
            if paused then
                if love.audio then
                    if love.audio.getVolume then
                        local okv, vol = pcall(love.audio.getVolume)
                        if okv then saved_master_vol = vol end
                    end
                    if love.audio.pause then
                        local okp, srcs = pcall(love.audio.pause)
                        if okp then paused_sources = srcs end
                    end
                    if love.audio.setVolume then
                        pcall(love.audio.setVolume, 0)
                    end
                end
            else
                if love.audio then
                    if saved_master_vol ~= nil and love.audio.setVolume then
                        pcall(love.audio.setVolume, saved_master_vol)
                    end
                    if paused_sources and #paused_sources > 0 and love.audio.play then
                        pcall(love.audio.play, paused_sources)
                    end
                    paused_sources = nil
                    saved_master_vol = nil
                end
            end
        end

        local game_focus = love.focus
        love.focus = function(focused)
            set_app_paused(not focused)
            if game_focus then game_focus(focused) end
        end

        local game_visible = love.visible
        love.visible = function(visible)
            set_app_paused(not visible)
            if game_visible then game_visible(visible) end
        end

        -- Ensure full clean process exit on Android when quitting Intravenous
        local game_quit = love.quit
        love.quit = function()
            local abort = false
            if game_quit then
                local okq, resq = pcall(game_quit)
                if okq and resq == true then
                    abort = true
                end
            end
            if abort then return true end
            if love.audio and love.audio.stop then
                pcall(love.audio.stop)
            end
            if love.filesystem and love.filesystem._ivForceExit then
                pcall(love.filesystem._ivForceExit)
            end
            return false
        end

        local dbg_frames = 0
        local show_dbg = state.debug_hud
        local last_w, last_h = love.graphics.getDimensions()
        local game_update = love.update
        local game_draw = love.draw

        love.update = function(dt)
            if app_paused then return end
            dbg_frames = dbg_frames + 1
            local cw, ch = love.graphics.getDimensions()
            if cw > 0 and ch > 0 and (cw ~= last_w or ch ~= last_h) then
                last_w, last_h = cw, ch
                android_compat.enforceFullscreenResolution()
                touch_controls.layout(cw, ch)
            end
            if game_update then
                local oku, erru = xpcall(function() game_update(dt) end, function(e) return debug.traceback(tostring(e), 2) end)
                if not oku and not last_err_banner then
                    last_err_banner = "UPDATE ERR: " .. tostring(erru)
                    save_and_copy_error("UPDATE ERROR (copied to clipboard)", erru, req_trace)
                end
            end
            pcall(aim_assist.post_update, dt)
            pcall(game_extras.post_update, dt)
        end

        love.draw = function()
            if game_draw then
                local okc, captured = pcall(post_fx.begin_capture)
                local did_capture = (okc and captured == true)
                local okd, errd = xpcall(function() game_draw() end, function(e) return debug.traceback(tostring(e), 2) end)
                if did_capture then
                    pcall(post_fx.end_capture_and_present, orig_setColor_01)
                end
                if not okd and not last_err_banner then
                    last_err_banner = "DRAW ERR: " .. tostring(errd)
                    save_and_copy_error("DRAW ERROR (copied to clipboard)", errd, req_trace)
                end
            end

            -- Draw translucent virtual touch controls (auto-hidden when physical gamepad connected)
            touch_controls.draw()

            -- Draw Aim Assist mode toast if active
            pcall(aim_assist.draw)

            -- Optional debug HUD or fatal error banner (Intravenous uses 0..255 setColor)
            if last_err_banner or show_dbg then
                love.graphics.push("all")
                love.graphics.origin()
                love.graphics.setShader()
                love.graphics.setCanvas()
                love.graphics.setScissor()
                love.graphics.setBlendMode("alpha")
                if last_err_banner then
                    love.graphics.setColor(210, 25, 25, 235)
                    love.graphics.rectangle("fill", 8, 8, love.graphics.getWidth() - 16, 130)
                    love.graphics.setColor(255, 255, 255, 255)
                    love.graphics.printf(last_err_banner, 14, 14, love.graphics.getWidth() - 28, "left")
                elseif show_dbg then
                    love.graphics.setColor(0, 0, 0, 155)
                    love.graphics.rectangle("fill", 6, 6, 420, 22)
                    love.graphics.setColor(80, 255, 160, 255)
                    love.graphics.print(string.format("FPS:%d %dx%d Touch:%s %s",
                        love.timer.getFPS(), love.graphics.getWidth(), love.graphics.getHeight(),
                        touch_controls.visible and "ON" or "OFF", aim_assist.get_debug_string()), 10, 9)
                end
                love.graphics.pop()
            end
        end
    end, function(e)
        return debug.traceback(tostring(e), 2)
    end)

    if ok then
        state.launched = true
        _G.require = orig_require
    else
        _G.require = orig_require
        for _, name in ipairs(cb_names) do
            love[name] = saved_cbs[name]
        end
        for k in pairs(package.loaded) do
            if saved_loaded[k] == nil then package.loaded[k] = nil end
        end
        for k, v in pairs(saved_loaded) do
            package.loaded[k] = v
        end
        exe_mounter.restore_launcher_mount()
        touch_controls.in_game = false
        save_and_copy_error("LAUNCH ERROR (copied to clipboard)", err, req_trace)
        state.show_diag = true
        state.mode = "menu"
        state.status = "Launch error — traceback copied to clipboard."
    end
end

local function trigger_action(id)
    if id == "launch" then
        do_launch_game()
    elseif id == "pick" then
        local stor = get_selected_storage()
        state.mode = "importing"
        state.import_progress = 0
        state.import_message = "Opening Android file picker..."
        exe_mounter.open_native_picker(stor.path)
    elseif id == "scan_mount" then
        if refresh_scan_and_automount() then
            state.status = "Mounted successfully! Ready to play."
        end
    elseif id == "storage" then
        if #state.storage_dirs > 1 then
            state.storage_idx = (state.storage_idx % #state.storage_dirs) + 1
            save_settings()
            state.status = "Target storage: " .. get_selected_storage().label
        else
            state.status = "Only one storage volume detected: " .. get_selected_storage().path
        end
    elseif id == "export_saves" then
        if love.filesystem._ivExportSaves then
            state.save_transfer_active = true
            state.status = "Opening Android file picker to export saves..."
            love.filesystem._ivExportSaves(love.filesystem.getSaveDirectory())
        end
    elseif id == "import_saves" then
        if love.filesystem._ivImportSaves then
            state.save_transfer_active = true
            state.status = "Opening Android file picker to import saves..."
            love.filesystem._ivImportSaves(love.filesystem.getSaveDirectory())
        end
    elseif id == "import_mod" then
        if love.filesystem._ivImportMod then
            state.save_transfer_active = true
            state.status = "Opening Android file picker to install local mod..."
            love.filesystem._ivImportMod(love.filesystem.getSaveDirectory())
        end
    elseif id == "exit" then
        if love.filesystem and love.filesystem._ivForceExit then
            pcall(love.filesystem._ivForceExit)
        end
        love.event.quit()
    elseif id == "aimassist" then
        aim_assist.cycle_mode(false)
        save_settings()
        state.status = "Aim Assist: " .. aim_assist.get_localized_label() .. " (also in Game Options -> Gamepad / L3+R3)"
    elseif id == "touch" then
        touch_controls.cycle_mode()
        save_settings()
        state.status = "Touch Controls: " .. touch_controls.mode:upper()
    elseif id == "autolaunch" then
        state.auto_launch = not state.auto_launch
        save_settings()
        state.status = "Direct Launch: " .. (state.auto_launch and "ON (Skip Menu)" or "OFF")
    elseif id == "debughud" then
        state.debug_hud = not state.debug_hud
        save_settings()
        state.status = "Debug HUD: " .. (state.debug_hud and "ON" or "OFF")
    elseif id == "diag" then
        state.show_diag = not state.show_diag
        if state.show_diag then
            state.diag_lines = bytecode_diag.run_mounted_diagnostics(exe_mounter.mounted and (exe_mounter.mounted_at_root and "" or exe_mounter.MOUNT_POINT) or nil)
        end
    elseif id == "copy_log" then
        local text = table.concat(state.diag_lines, "\n") .. "\nSaveDir: " .. love.filesystem.getSaveDirectory()
        love.system.setClipboardText(text)
        state.status = "Diagnostic log copied to clipboard!"
    end
end

function love.load()
    love.graphics.setBackgroundColor(0.06, 0.07, 0.09)
    if love.system.getOS() == "Android" and love.window and love.window.setFullscreen then
        pcall(love.window.setFullscreen, true, "desktop")
    end
    orig_setColor_01 = orig_setColor_01 or (love.graphics and love.graphics.setColor)
    load_settings()
    state.runtime = bytecode_diag.get_runtime_info()
    touch_controls.refresh_gamepad_state()
    touch_controls.layout(love.graphics.getDimensions())

    local open_launcher = love.filesystem._ivShouldOpenLauncher and love.filesystem._ivShouldOpenLauncher() or false
    if not open_launcher and state.auto_launch then
        draw_boot_progress(0.05, "Iniciando Intravenous...", true)
        -- Instant fast-path: mount saved path directly without scanning 15+ locations
        if exe_mounter.try_fast_mount("") or refresh_scan_and_automount("") then
            do_launch_game()
            return
        end
    else
        refresh_scan_and_automount(exe_mounter.MOUNT_POINT)
    end
    state.mode = "menu"
end

function love.resize(w, h)
    touch_controls.layout(w, h)
end

function love.joystickadded()
    touch_controls.refresh_gamepad_state()
end

function love.joystickremoved()
    touch_controls.refresh_gamepad_state()
end

function love.update(dt)
    if state.save_transfer_active and love.filesystem._ivGetSaveTransferStatus then
        local raw = love.filesystem._ivGetSaveTransferStatus() or "idle|"
        local st, msg = raw:match("^([^|]*)|(.*)$")
        if msg and msg ~= "" then
            state.status = msg
        end
        if st == "done" or st == "error" or st == "cancelled" then
            state.save_transfer_active = false
            if st == "done" then
                load_settings()
            end
        end
    end
    if state.mode == "importing" then
        local st = exe_mounter.get_import_status()
        state.import_progress = st.progress or 0
        state.import_message = st.message or ""
        if st.state == "done" and st.result_path ~= "" then
            state.status = "Installed! Launching Intravenous..."
            local ok, msg = exe_mounter.mount_candidate(
                { path = st.result_path, storage_label = get_selected_storage().label },
                "",
                get_selected_storage().path
            )
            if ok then
                do_launch_game()
            else
                state.mode = "menu"
                state.status = "Import saved, mount error: " .. tostring(msg)
            end
        elseif st.state == "error" or st.state == "cancelled" then
            state.mode = "menu"
            state.status = st.message ~= "" and st.message or "Import cancelled."
        end
    end
end

local button_rects = {}

function love.keypressed(key)
    if state.mode ~= "menu" then return end
    local items = build_menu_items()
    if key == "up" or key == "w" then
        state.menu_idx = ((state.menu_idx - 2) % #items) + 1
    elseif key == "down" or key == "s" then
        state.menu_idx = (state.menu_idx % #items) + 1
    elseif key == "return" or key == "space" then
        local it = items[state.menu_idx]
        if it then trigger_action(it.id) end
    elseif key == "escape" then
        if love.filesystem and love.filesystem._ivForceExit then
            pcall(love.filesystem._ivForceExit)
        end
        love.event.quit()
    end
end

function love.gamepadpressed(j, button)
    touch_controls.on_physical_gamepad_activity(j)
    if state.mode ~= "menu" then return end
    local items = build_menu_items()
    if button == "dpup" then
        state.menu_idx = ((state.menu_idx - 2) % #items) + 1
    elseif button == "dpdown" then
        state.menu_idx = (state.menu_idx % #items) + 1
    elseif button == "a" then
        local it = items[state.menu_idx]
        if it then trigger_action(it.id) end
    end
end

local function handle_tap(x, y)
    if state.mode ~= "menu" then return false end
    for i, r in ipairs(button_rects) do
        if x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h then
            state.menu_idx = i
            trigger_action(r.id)
            return true
        end
    end
    return false
end

function love.mousepressed(x, y, btn, istouch)
    if btn ~= 1 or istouch then return end
    handle_tap(x, y)
end

function love.touchpressed(id, x, y)
    if handle_tap(x, y) then return end
    touch_controls.touchpressed(id, x, y)
end

function love.touchmoved(id, x, y)
    touch_controls.touchmoved(id, x, y)
end

function love.touchreleased(id)
    touch_controls.touchreleased(id)
end

function love.draw()
    local w, h = love.graphics.getDimensions()
    local pad = math.max(16, math.floor(math.min(w, h) * 0.035))

    -- Subtle dark tactical background
    love.graphics.setColor(0.06, 0.07, 0.09)
    love.graphics.rectangle("fill", 0, 0, w, h)

    if state.mode == "importing" then
        local cy = h * 0.42
        love.graphics.setColor(0.88, 0.22, 0.24)
        love.graphics.printf("INSTALLING GAME DATA", 0, cy - 34, w, "center")
        love.graphics.setColor(0.85, 0.90, 0.95)
        love.graphics.printf(state.import_message, pad, cy, w - pad * 2, "center")

        local bw = math.min(460, w * 0.72)
        local bh = 16
        local bx = (w - bw) * 0.5
        local by = cy + 38
        love.graphics.setColor(0.15, 0.18, 0.23)
        love.graphics.rectangle("fill", bx, by, bw, bh, 6, 6)
        love.graphics.setColor(0.24, 0.88, 0.68)
        love.graphics.rectangle("fill", bx, by, bw * math.max(0.03, math.min(1, state.import_progress)), bh, 6, 6)
        love.graphics.setColor(0.70, 0.76, 0.84)
        love.graphics.printf(string.format("%d%%  —  Target: %s", math.floor(state.import_progress * 100), get_selected_storage().label),
            pad, by + 26, w - pad * 2, "center")
        return
    end

    -- Menu / Setup Screen
    local y = pad
    love.graphics.setColor(0.88, 0.22, 0.24)
    love.graphics.print("INTRAVENOUS — ANDROID LAUNCHER (v1.0.1)", pad, y)
    y = y + 22

    love.graphics.setColor(0.65, 0.72, 0.80)
    love.graphics.print(string.format("Screen: %dx%d | Gamepad: %s | Touch: %s | Aim Assist: %s",
        w, h,
        touch_controls.physical_gamepad_connected and "CONNECTED" or "None",
        touch_controls.mode:upper(),
        aim_assist.get_label()), pad, y)
    y = y + 24

    -- Status bar
    love.graphics.setColor(0.12, 0.15, 0.20)
    love.graphics.rectangle("fill", pad, y, w - pad * 2, 34, 6, 6)
    love.graphics.setColor(0.95, 0.86, 0.45)
    love.graphics.printf(state.status, pad + 10, y + 9, w - pad * 2 - 20, "left")
    y = y + 44

    local items = build_menu_items()
    if state.menu_idx > #items then state.menu_idx = #items end
    local is_wide = (w >= h * 1.15) and state.show_diag
    local menu_w = is_wide and math.floor((w - pad * 3) * 0.44) or math.min(540, w - pad * 2)
    local menu_x = is_wide and pad or math.floor((w - menu_w) * 0.5)
    local btn_h = math.max(34, math.min(44, math.floor((h - y - pad - 24 - (#items * 6)) / math.max(1, #items))))
    button_rects = {}

    for i, item in ipairs(items) do
        local by = y + (i - 1) * (btn_h + 6)
        local selected = (i == state.menu_idx)
        if item.primary then
            love.graphics.setColor(selected and 0.78 or 0.58, selected and 0.18 or 0.14, selected and 0.20 or 0.16)
        elseif selected then
            love.graphics.setColor(0.18, 0.34, 0.30)
        else
            love.graphics.setColor(0.12, 0.15, 0.19)
        end
        love.graphics.rectangle("fill", menu_x, by, menu_w, btn_h, 7, 7)

        if item.primary then
            love.graphics.setColor(0.96, 0.34, 0.36)
        elseif selected then
            love.graphics.setColor(0.30, 0.90, 0.70)
        else
            love.graphics.setColor(0.28, 0.33, 0.40)
        end
        love.graphics.rectangle("line", menu_x, by, menu_w, btn_h, 7, 7)

        love.graphics.setColor(1, 1, 1)
        local fh = love.graphics.getFont():getHeight()
        love.graphics.printf(item.label, menu_x + 12, by + (btn_h - fh) * 0.5, menu_w - 24, item.primary and "center" or "left")

        button_rects[i] = { x = menu_x, y = by, w = menu_w, h = btn_h, id = item.id }
    end

    -- Optional diagnostics panel
    if state.show_diag then
        local dx = is_wide and (pad * 2 + menu_w) or pad
        local dy = is_wide and y or (y + #items * (btn_h + 6) + 10)
        local dw = is_wide and (w - dx - pad) or (w - pad * 2)
        local dh = math.max(80, h - dy - pad)

        love.graphics.setColor(0.09, 0.11, 0.14)
        love.graphics.rectangle("fill", dx, dy, dw, dh, 6, 6)
        love.graphics.setColor(0.24, 0.30, 0.38)
        love.graphics.rectangle("line", dx, dy, dw, dh, 6, 6)

        love.graphics.setScissor(dx + 6, dy + 6, dw - 12, dh - 12)
        love.graphics.setColor(0.82, 0.90, 0.85)
        local ly = dy + 8
        for _, line in ipairs(state.diag_lines) do
            love.graphics.print(line, dx + 10, ly)
            ly = ly + 16
        end
        love.graphics.setScissor()
    end

    -- Footer hint
    if not state.show_diag then
        love.graphics.setColor(0.45, 0.52, 0.60)
        love.graphics.printf("Tip: Long-press the app icon -> 'Opciones del Launcher' to reopen this menu anytime", pad, h - pad - 14, w - pad * 2, "center")
    end
end
