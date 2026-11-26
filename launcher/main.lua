-- Intravenous Android Launcher (Engine + Launcher approach, zero copyrighted assets)
-- Supports handhelds (16:9, 4:3, 1:1) with gamepad navigation + touch screens.

local exe_mounter    = require("modules.exe_mounter")
local bytecode_diag  = require("modules.bytecode_diag")
local steam_stub     = require("modules.steam_stub")
local shader_compat  = require("modules.shader_compat")
local android_compat = require("modules.android_compat")
local touch_controls = require("modules.touch_controls")

local state = {
    candidates = {},
    selected_idx = 1,
    menu_idx = 1,
    status = "Ready. Place your Steam intravenous.exe in /sdcard/Intravenous/ or the LÖVE save folder.",
    diag_lines = {},
    steam_stub_enabled = true,
    show_touch_preview = false,
    runtime = nil,
    scroll_y = 0,
}

local menu_actions = {
    { id = "scan",     label = "1. Scan for intravenous.exe" },
    { id = "mount",    label = "2. Mount selected intravenous.exe" },
    { id = "diag",     label = "3. Run Bytecode Diagnostics" },
    { id = "copy_log", label = "4. Copy Log to Clipboard" },
    { id = "steam",    label = "5. Toggle Steam Stub" },
    { id = "touch",    label = "6. Touch Controls Mode" },
    { id = "launch",   label = "7. Experimental Launch (main.lua)" },
}

local function refresh_scan()
    state.candidates = exe_mounter.scan()
    if #state.candidates > 0 then
        state.selected_idx = 1
        state.status = string.format("Found %d candidate(s). Selected: %s", #state.candidates, state.candidates[1].path)
    else
        state.status = "No intravenous.exe found. Copy it to: " .. love.filesystem.getSaveDirectory() .. "/ or /sdcard/Intravenous/"
    end
end

local function do_mount()
    local entry = state.candidates[state.selected_idx]
    if not entry then
        state.status = "Nothing selected. Run Scan first."
        return
    end
    state.status = "Mounting " .. entry.path .. "..."
    local ok, msg = exe_mounter.mount_candidate(entry)
    state.status = (ok and "[OK] " or "[ERR] ") .. tostring(msg)
    if ok then
        state.diag_lines = bytecode_diag.run_mounted_diagnostics(exe_mounter.MOUNT_POINT)
    end
end

local function do_diag()
    local mp = exe_mounter.mounted and exe_mounter.MOUNT_POINT or nil
    state.diag_lines = bytecode_diag.run_mounted_diagnostics(mp)
    state.status = "Diagnostics complete (saved to diag_log.txt)."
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
    love.filesystem.write("launch_error.txt", report)
    pcall(love.system.setClipboardText, report)
    table.insert(state.diag_lines, "")
    for line in report:gmatch("[^\r\n]+") do
        table.insert(state.diag_lines, line)
    end
    love.filesystem.write("diag_log.txt", table.concat(state.diag_lines, "\n") .. "\n")
end

local function do_experimental_launch()
    if not exe_mounter.mounted or not exe_mounter.mounted_source then
        state.status = "Mount intravenous.exe first!"
        return
    end
    if state.steam_stub_enabled then
        steam_stub.install({ force_preload = false })
    end
    shader_compat.install()
    android_compat.install()
    -- Android uses GLESv2/GLESv3 instead of desktop GL
    _G.ffi_OpenGL_lib = _G.ffi_OpenGL_lib or "GLESv2"
    -- Ensure arg table exists (used by Intravenous conf.lua & main.lua)
    _G.arg = _G.arg or {}

    -- Snapshot package.loaded so retries never hit stale "loop or previous error" sentinels
    local saved_loaded = {}
    for k, v in pairs(package.loaded) do
        saved_loaded[k] = v
    end

    -- Remount archive at root ("") with appendToPath=false so all game paths
    -- (require, love.filesystem.read, newImage, newShader, newSource) resolve natively!
    local src = exe_mounter.mounted_source
    love.filesystem.unmount(src)
    local ok_root = love.filesystem.mount(src, "", false)
    if not ok_root then
        love.filesystem.mount(src, exe_mounter.MOUNT_POINT, true)
        state.status = "[ERR] Failed to remount archive at root"
        return
    end

    -- Trace require() calls to pinpoint the exact first failing module
    local req_trace = {}
    local orig_require = _G.require
    _G.require = function(modname)
        table.insert(req_trace, "-> require('" .. tostring(modname) .. "')")
        local ok_r, res = xpcall(function()
            return orig_require(modname)
        end, function(e)
            return debug.traceback(tostring(e), 2)
        end)
        if not ok_r then
            table.insert(req_trace, "!! FAIL require('" .. tostring(modname) .. "'): " .. tostring(res))
            error(res, 0)
        end
        return res
    end

    -- Install global error handler that copies any runtime traceback to clipboard + launch_error.txt
    local orig_errorhandler = love.errorhandler or love.errhand
    love.errorhandler = function(msg)
        local tb = debug.traceback("Error: " .. tostring(msg), 2)
        save_and_copy_error("RUNTIME ERROR (copied to clipboard)", tb, req_trace)
        if orig_errorhandler then
            return orig_errorhandler(msg .. "\n\n[Traceback copied to clipboard & saved to launch_error.txt]")
        end
    end

    -- Catch silent coroutine errors (e.g. inside loadingScreen) and copy traceback to clipboard
    local orig_co_resume = coroutine.resume
    coroutine.resume = function(co, ...)
        local res = { orig_co_resume(co, ...) }
        if res[1] == false then
            local tb = tostring(res[2]) .. "\n" .. debug.traceback(co)
            save_and_copy_error("COROUTINE ERROR (copied to clipboard)", tb, req_trace)
        end
        return unpack(res)
    end

    -- Snapshot & clear launcher callbacks so invisible launcher buttons can't fire inside Intravenous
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

    -- Clear launcher's own main/conf from package.loaded
    package.loaded["main"] = nil
    package.loaded["conf"] = nil

    local ok, err = xpcall(function()
        -- Intravenous conf.lua initializes GAME_VERSION and engine/resolution_handler
        if love.filesystem.getInfo("conf.lua") then
            local conf_chunk, cerr = love.filesystem.load("conf.lua")
            if not conf_chunk then
                error("Failed to load conf.lua: " .. tostring(cerr))
            end
            conf_chunk()
        end

        local main_chunk, lerr = love.filesystem.load("main.lua")
        if not main_chunk then
            error("Failed to load main.lua: " .. tostring(lerr))
        end
        main_chunk()
        local last_err_banner = nil
        -- Also surface silent coroutine errors in the on-screen red banner
        local prev_co_resume = coroutine.resume
        coroutine.resume = function(co, ...)
            local res = { prev_co_resume(co, ...) }
            if res[1] == false then
                last_err_banner = "COROUTINE ERR: " .. tostring(res[2])
            end
            return unpack(res)
        end
        local game_threaderror = love.threaderror
        love.threaderror = function(thread, errstr)
            last_err_banner = "THREAD ERR: " .. tostring(errstr)
            save_and_copy_error("THREAD ERROR (copied to clipboard)", tostring(errstr), req_trace)
            if game_threaderror then
                return game_threaderror(thread, errstr)
            end
        end
        if love.load then
            love.load(_G.arg)
        end
        local dbg_frames = 0
        local game_update = love.update
        local game_draw = love.draw
        love.update = function(dt)
            dbg_frames = dbg_frames + 1
            if game_update then
                local oku, erru = xpcall(function() game_update(dt) end, function(e) return debug.traceback(tostring(e), 2) end)
                if not oku and not last_err_banner then
                    last_err_banner = "UPDATE ERR: " .. tostring(erru)
                    save_and_copy_error("UPDATE ERROR (copied to clipboard)", erru, req_trace)
                end
            end
        end
        love.draw = function()
            if game_draw then
                local okd, errd = xpcall(function() game_draw() end, function(e) return debug.traceback(tostring(e), 2) end)
                if not okd and not last_err_banner then
                    last_err_banner = "DRAW ERR: " .. tostring(errd)
                    save_and_copy_error("DRAW ERROR (copied to clipboard)", errd, req_trace)
                end
            end
            -- NOTE: Intravenous monkey-patches love.graphics.setColor to 0..255!
            love.graphics.push("all")
            love.graphics.origin()
            love.graphics.setShader()
            love.graphics.setCanvas()
            love.graphics.setScissor()
            love.graphics.setBlendMode("alpha")
            if last_err_banner then
                love.graphics.setColor(210, 25, 25, 235)
                love.graphics.rectangle("fill", 8, 8, love.graphics.getWidth() - 16, 140)
                love.graphics.setColor(255, 255, 255, 255)
                love.graphics.printf(last_err_banner, 14, 14, love.graphics.getWidth() - 28, "left")
            else
                love.graphics.setColor(0, 0, 0, 170)
                love.graphics.rectangle("fill", 6, 6, 360, 24)
                love.graphics.setColor(80, 255, 160, 255)
                love.graphics.print(string.format("IV v0.0.4 F:%d T:%.1f %dx%d intro:%s",
                    dbg_frames, tonumber(curTime) or 0,
                    love.graphics.getWidth(), love.graphics.getHeight(),
                    tostring(game and game.INTRO_STATE_ACTIVE)), 10, 10)
            end
            love.graphics.pop()
        end
    end, function(e)
        return debug.traceback(tostring(e), 2)
    end)

    if not ok then
        -- Restore require, callbacks, package.loaded, and launcher mount
        _G.require = orig_require
        for _, name in ipairs(cb_names) do
            love[name] = saved_cbs[name]
        end
        for k in pairs(package.loaded) do
            if saved_loaded[k] == nil then
                package.loaded[k] = nil
            end
        end
        for k, v in pairs(saved_loaded) do
            package.loaded[k] = v
        end
        love.filesystem.unmount(src)
        love.filesystem.mount(src, exe_mounter.MOUNT_POINT, true)
        save_and_copy_error("LAUNCH ERROR (copied to clipboard)", err, req_trace)
        state.status = "[LAUNCH ERR] Traceback + require trace copied to clipboard!"
    end
end

local function trigger_menu(id)
    if id == "scan" then
        refresh_scan()
    elseif id == "mount" then
        do_mount()
    elseif id == "diag" then
        do_diag()
    elseif id == "copy_log" then
        local text = table.concat(state.diag_lines, "\n") .. "\nSaveDir: " .. love.filesystem.getSaveDirectory()
        love.system.setClipboardText(text)
        state.status = "Log copied to clipboard! (" .. #text .. " bytes)"
    elseif id == "steam" then
        state.steam_stub_enabled = not state.steam_stub_enabled
        state.status = "Steam Stub: " .. (state.steam_stub_enabled and "ON" or "OFF")
    elseif id == "touch" then
        touch_controls.cycle_mode()
        state.status = "Touch Controls: " .. touch_controls.mode .. " (visible=" .. tostring(touch_controls.visible) .. ")"
    elseif id == "launch" then
        do_experimental_launch()
    end
end

function love.load()
    love.graphics.setBackgroundColor(0.07, 0.08, 0.10)
    state.runtime = bytecode_diag.get_runtime_info()
    touch_controls.refresh_gamepad_state()
    touch_controls.layout(love.graphics.getWidth(), love.graphics.getHeight())
    refresh_scan()
    if #state.candidates > 0 and state.candidates[1].in_save_dir and state.candidates[1].save_name == exe_mounter.CACHE_ZIP_NAME then
        local ok, msg = exe_mounter.mount_candidate(state.candidates[1])
        if ok then
            state.status = "[AUTO-MOUNTED] Ready! Press 7 to Launch. (" .. tostring(msg) .. ")"
        end
    end
    state.diag_lines = bytecode_diag.run_mounted_diagnostics(exe_mounter.mounted and exe_mounter.MOUNT_POINT or nil)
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

function love.keypressed(key)
    if key == "up" or key == "w" then
        state.menu_idx = ((state.menu_idx - 2) % #menu_actions) + 1
    elseif key == "down" or key == "s" then
        state.menu_idx = (state.menu_idx % #menu_actions) + 1
    elseif key == "return" or key == "space" then
        trigger_menu(menu_actions[state.menu_idx].id)
    elseif key == "escape" then
        love.event.quit()
    end
end

function love.gamepadpressed(_, button)
    touch_controls.refresh_gamepad_state()
    if button == "dpup" then
        state.menu_idx = ((state.menu_idx - 2) % #menu_actions) + 1
    elseif button == "dpdown" then
        state.menu_idx = (state.menu_idx % #menu_actions) + 1
    elseif button == "a" then
        trigger_menu(menu_actions[state.menu_idx].id)
    elseif button == "leftshoulder" and #state.candidates > 0 then
        state.selected_idx = ((state.selected_idx - 2) % #state.candidates) + 1
    elseif button == "rightshoulder" and #state.candidates > 0 then
        state.selected_idx = (state.selected_idx % #state.candidates) + 1
    end
end

local button_rects = {}

function love.mousepressed(x, y, btn, istouch)
    if btn ~= 1 or istouch then return end
    for i, r in ipairs(button_rects) do
        if x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h then
            state.menu_idx = i
            trigger_menu(r.id)
            return
        end
    end
end

function love.touchpressed(id, x, y)
    for i, r in ipairs(button_rects) do
        if x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h then
            state.menu_idx = i
            trigger_menu(r.id)
            return
        end
    end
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
    local pad = 16
    local y = pad

    -- Header
    love.graphics.setColor(0.25, 0.90, 0.65)
    love.graphics.print("INTRAVENOUS — ANDROID LAUNCHER (v0.0.4)", pad, y)
    y = y + 22

    local rt = state.runtime
    love.graphics.setColor(0.80, 0.85, 0.90)
    love.graphics.print(string.format("LÖVE %s | %s (%s) | Bytecode: %s [%s]",
        rt.love_version, rt.jit_version, rt.jit_arch, rt.local_bytecode_header,
        rt.header_matches_steam and "MATCH" or "MISMATCH"), pad, y)
    y = y + 20

    love.graphics.setColor(0.65, 0.72, 0.80)
    love.graphics.print(string.format("Screen: %dx%d | Gamepads: %d | Touch UI: %s (%s) | Steam Stub: %s",
        w, h, love.joystick.getJoystickCount(), touch_controls.mode,
        touch_controls.visible and "ON" or "HIDDEN",
        state.steam_stub_enabled and "ON" or "OFF"), pad, y)
    y = y + 26

    -- Status bar
    love.graphics.setColor(0.14, 0.17, 0.22)
    love.graphics.rectangle("fill", pad, y, w - pad * 2, 34, 6, 6)
    love.graphics.setColor(0.95, 0.88, 0.45)
    love.graphics.printf(state.status, pad + 8, y + 8, w - pad * 2 - 16, "left")
    y = y + 44

    -- Split layout: Left = Menu, Right = Diagnostics (stacks on narrow/1:1 screens)
    local is_wide = (w >= h * 1.15)
    local menu_w = is_wide and math.floor((w - pad * 3) * 0.40) or (w - pad * 2)
    local btn_h = 34
    button_rects = {}

    for i, item in ipairs(menu_actions) do
        local bx = pad
        local by = y + (i - 1) * (btn_h + 6)
        local selected = (i == state.menu_idx)
        local label = item.label
        if item.id == "steam" then
            label = label .. ": " .. (state.steam_stub_enabled and "ON" or "OFF")
        elseif item.id == "touch" then
            label = label .. ": " .. touch_controls.mode:upper()
        end

        love.graphics.setColor(selected and 0.20 or 0.12, selected and 0.42 or 0.15, selected and 0.34 or 0.19)
        love.graphics.rectangle("fill", bx, by, menu_w, btn_h, 6, 6)
        love.graphics.setColor(selected and 0.35 or 0.28, selected and 0.95 or 0.33, selected and 0.70 or 0.40)
        love.graphics.rectangle("line", bx, by, menu_w, btn_h, 6, 6)
        love.graphics.setColor(1, 1, 1)
        love.graphics.print(label, bx + 10, by + 9)

        button_rects[i] = { x = bx, y = by, w = menu_w, h = btn_h, id = item.id }
    end

    -- Diagnostics panel
    local dx = is_wide and (pad * 2 + menu_w) or pad
    local dy = is_wide and y or (y + #menu_actions * (btn_h + 6) + 10)
    local dw = is_wide and (w - dx - pad) or (w - pad * 2)
    local dh = math.max(80, h - dy - pad)

    love.graphics.setColor(0.10, 0.12, 0.15)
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

    -- Draw virtual touch controls if active
    touch_controls.draw()
end
