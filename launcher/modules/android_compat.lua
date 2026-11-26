-- Android compatibility layer for Intravenous on LÖVE 11.4:
--   1. Fullscreen edge-to-edge & multi-aspect (16:9, 4:3, 1:1) window/resolution guards.
--   2. Canvas format fallback for OpenGL ES (rg11b10f -> rgba16f -> rgba8 -> normal).
--   3. Custom Steam love.dll filesystem polyfills (getCurrentDirectory/set/clear).
--   4. LÖVE ImageData_Pixel_* FFI structs in main + all worker threads (fixes radiosity deadlock).
--   5. Win32 ffi.C.GetUserDefaultUILanguage shim in all worker threads (fixes pathfinder_thread).

local M = {
    installed = false,
}

local IMAGEDATA_PIXEL_CDEFS = [[
typedef uint16_t float16;
struct ImageData_Pixel_R8 { uint8_t r; };
struct ImageData_Pixel_RG8 { uint8_t r, g; };
struct ImageData_Pixel_RGBA8 { uint8_t r, g, b, a; };
struct ImageData_Pixel_R16 { uint16_t r; };
struct ImageData_Pixel_RG16 { uint16_t r, g; };
struct ImageData_Pixel_RGBA16 { uint16_t r, g, b, a; };
struct ImageData_Pixel_R16F { float16 r; };
struct ImageData_Pixel_RG16F { float16 r, g; };
struct ImageData_Pixel_RGBA16F { float16 r, g, b, a; };
struct ImageData_Pixel_R32F { float r; };
struct ImageData_Pixel_RG32F { float r, g; };
struct ImageData_Pixel_RGBA32F { float r, g, b, a; };
struct ImageData_Pixel_RGBA4 { uint16_t rgba; };
struct ImageData_Pixel_RGB5A1 { uint16_t rgba; };
struct ImageData_Pixel_RGB565 { uint16_t rgb; };
struct ImageData_Pixel_RGB10A2 { uint32_t rgba; };
struct ImageData_Pixel_RG11B10F { uint32_t rgb; };
]]

local function get_native_dims()
    local w, h = love.graphics.getDimensions()
    if w <= 0 or h <= 0 then
        w, h = 1280, 720
    end
    return w, h
end

function M.install()
    if M.installed then return end
    local is_android = (love.system.getOS() == "Android")

    -- 1. Window/display guards so Android always stays fullscreen at native pixels (16:9, 4:3, 1:1)
    if is_android and love.window then
        if love.window.setFullscreen and not (love.window.getFullscreen and love.window.getFullscreen()) then
            pcall(love.window.setFullscreen, true, "desktop")
        end

        love.window.getDesktopDimensions = function()
            return get_native_dims()
        end

        love.window.getFullscreenModes = function()
            local w, h = get_native_dims()
            return { { width = w, height = h } }
        end

        if love.window.setIcon then
            love.window.setIcon = function() return true end
        end

        local function keep_native_fullscreen()
            local w, h = get_native_dims()
            if love.window.setFullscreen and not (love.window.getFullscreen and love.window.getFullscreen()) then
                pcall(love.window.setFullscreen, true, "desktop")
            end
            return w > 0 and h > 0
        end

        if love.window.setMode then
            love.window.setMode = function()
                return keep_native_fullscreen()
            end
        end

        if love.window.updateMode then
            love.window.updateMode = function()
                return keep_native_fullscreen()
            end
        end
    end

    -- 2. Guard love.graphics.newCanvas for unsupported OpenGL ES canvas formats (e.g. rg11b10f)
    if love.graphics and love.graphics.newCanvas then
        local orig_newCanvas = love.graphics.newCanvas
        local formats = love.graphics.getCanvasFormats and love.graphics.getCanvasFormats() or {}
        local fallback_order = { "rgba16f", "rgba8", "normal" }

        local function pick_supported_format(req)
            if not req or formats[req] then
                return req
            end
            for _, cand in ipairs(fallback_order) do
                if formats[cand] then
                    return cand
                end
            end
            return "normal"
        end

        love.graphics.newCanvas = function(a, b, c, d)
            if type(c) == "table" and c.format and not formats[c.format] then
                local copy = {}
                for k, v in pairs(c) do copy[k] = v end
                copy.format = pick_supported_format(c.format)
                c = copy
            elseif type(d) == "table" and d.format and not formats[d.format] then
                local copy = {}
                for k, v in pairs(d) do copy[k] = v end
                copy.format = pick_supported_format(d.format)
                d = copy
            end
            local ok, res = pcall(orig_newCanvas, a, b, c, d)
            if ok then return res end
            if type(c) == "table" then
                local copy = {}
                for k, v in pairs(c) do copy[k] = v end
                copy.format = "normal"
                return orig_newCanvas(a, b, copy, d)
            end
            error(res, 2)
        end
    end

    -- 3. Local Mods support + custom love.filesystem mod-directory helpers (Steam love.dll parity)
    if love.filesystem then
        pcall(love.filesystem.createDirectory, "mods")

        if is_android then
            local save_dir = love.filesystem.getSaveDirectory()
            if save_dir and save_dir ~= "" then
                love.filesystem.getWorkingDirectory = function()
                    return save_dir
                end
            end
        end

        local custom_dirs = {}
        love.filesystem.getCurrentDirectory = function()
            local copy = {}
            for i, v in ipairs(custom_dirs) do copy[i] = v end
            return copy
        end
        love.filesystem.setCurrentDirectory = function(dir)
            if dir and dir ~= "" then
                local clean = dir:gsub("/+$", "")
                table.insert(custom_dirs, clean)
                if love.filesystem._ivMountExternal then
                    pcall(love.filesystem._ivMountExternal, clean, "", false)
                end
            end
            return true
        end
        love.filesystem.clearCurrentDirectory = function(dir)
            if not dir then
                for _, d in ipairs(custom_dirs) do
                    pcall(love.filesystem.unmount, d)
                end
                custom_dirs = {}
            else
                local clean = dir:gsub("/+$", "")
                for i = #custom_dirs, 1, -1 do
                    if custom_dirs[i] == clean or custom_dirs[i] == dir then
                        pcall(love.filesystem.unmount, custom_dirs[i])
                        table.remove(custom_dirs, i)
                    end
                end
            end
            return true
        end
    end

    -- 3b. Android Haptics / Rumble fallback for LÖVE Joystick userdata (Odin 3, Retroid, phones)
    if is_android and debug and debug.getregistry then
        local reg = debug.getregistry()
        local joy_mt = reg and reg["Joystick"]
        if type(joy_mt) == "table" then
            local orig_isVib = joy_mt.isVibrationSupported
            local orig_setVib = joy_mt.setVibration

            joy_mt.isVibrationSupported = function(self)
                if orig_isVib then
                    local ok, res = pcall(orig_isVib, self)
                    if ok and res then return true end
                end
                return true
            end

            joy_mt.setVibration = function(self, left, right, duration)
                if orig_setVib then
                    local ok, res = pcall(orig_setVib, self, left, right, duration)
                    if ok and res then return true end
                end
                local l = tonumber(left) or 0
                local r = tonumber(right) or 0
                local strength = math.max(l, r)
                if strength <= 0.01 then
                    if love.filesystem and love.filesystem._ivVibrate then
                        pcall(love.filesystem._ivVibrate, 0, 0)
                    end
                    return true
                end
                local dur = (type(duration) == "number" and duration > 0) and math.min(duration, 1.5) or 0.12
                local amp = math.max(36, math.min(255, math.floor(strength * 255)))
                if love.filesystem and love.filesystem._ivVibrate then
                    pcall(love.filesystem._ivVibrate, dur, amp)
                elseif love.system and love.system.vibrate then
                    pcall(love.system.vibrate, dur)
                end
                return true
            end
        end
    end

    -- 4. Ensure LÖVE ImageData_Pixel_* FFI structs exist on main thread
    do
        local ok_ffi, ffi = pcall(require, "ffi")
        if ok_ffi and ffi and not pcall(ffi.typeof, "struct ImageData_Pixel_R8 *") then
            pcall(ffi.cdef, IMAGEDATA_PIXEL_CDEFS)
        end
    end

    -- 5. Inject Android shims into every love.thread worker
    if love.thread and love.thread.newThread then
        local orig_newThread = love.thread.newThread
        local THREAD_BOOTSTRAP = [[
do
    local ok_ffi, ffi = pcall(require, "ffi")
    if ok_ffi and ffi then
        if ffi.C then
            local orig_C = ffi.C
            ffi.C = setmetatable({
                GetUserDefaultUILanguage = function() return 0x040A end,
            }, { __index = function(_, k) return orig_C[k] end })
        end
        if not pcall(ffi.typeof, "struct ImageData_Pixel_R8 *") then
            pcall(ffi.cdef, [=[
]] .. IMAGEDATA_PIXEL_CDEFS .. [[
]=])
        end
    end
    pcall(require, "love.filesystem")
    if love and love.filesystem then
        if not love.filesystem.getCurrentDirectory then
            love.filesystem.getCurrentDirectory = function() return {} end
        end
        if not love.filesystem.setCurrentDirectory then
            love.filesystem.setCurrentDirectory = function() return true end
        end
        if not love.filesystem.clearCurrentDirectory then
            love.filesystem.clearCurrentDirectory = function() return true end
        end
    end
end
]]
        love.thread.newThread = function(arg)
            if type(arg) == "string" then
                if not arg:find("\n") and love.filesystem.getInfo(arg) then
                    local wrapped = THREAD_BOOTSTRAP ..
                        string.format("\nlocal _fn = assert(love.filesystem.load(%q))\nreturn _fn(...)\n", arg)
                    return orig_newThread(wrapped)
                elseif arg:sub(1, 4) ~= "\27LJ\2" then
                    return orig_newThread(THREAD_BOOTSTRAP .. "\n" .. arg)
                end
            end
            return orig_newThread(arg)
        end
    end

    M.installed = true
end

-- Called right after Intravenous boots (and on resize) so the game's internal framebuffers,
-- menus, and scaling ALWAYS fill 100% of the native screen across 16:9, 4:3, and 1:1 displays.
function M.enforceFullscreenResolution()
    if love.system.getOS() == "Android" and love.window and love.window.setFullscreen then
        local is_fs = love.window.getFullscreen and love.window.getFullscreen()
        if not is_fs then
            pcall(love.window.setFullscreen, true, "desktop")
        end
    end
    local w, h = get_native_dims()

    local rh = _G.resolutionHandler
    if rh then
        rh.minimumHeight = 240
        rh.mainW = w
        rh.mainH = h
        if rh.buildLists then
            pcall(rh.buildLists, rh)
        end
        rh.curW = w
        rh.curH = h
        rh.realW = w
        rh.realH = h
        rh.resolutionRelation = w / math.max(1, h)
        if rh.SCREEN_MODES_COMBOS and rh.SCREEN_MODES_COMBOS.FULLSCREEN then
            rh.screenModeNumber = rh.SCREEN_MODES_COMBOS.FULLSCREEN
        end
        if rh._postChangeResolution then
            pcall(rh._postChangeResolution, rh, true, true)
        elseif _G.scaling and _G.scaling.onResolutionChanged then
            pcall(_G.scaling.onResolutionChanged, w, h)
        end
    end
    if love.window and love.window.setScreenSizeVariables then
        pcall(love.window.setScreenSizeVariables)
    end
end

return M
