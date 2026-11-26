-- Android window/display compatibility guards for LÖVE 11.4.
-- Prevents desktop-oriented window calls from failing on Android handhelds (16:9, 4:3, 1:1).

local M = {
    installed = false,
}

function M.install()
    if M.installed then return end
    if love.system.getOS() ~= "Android" then
        M.installed = true
        return
    end

    -- 1. Guarantee getFullscreenModes() always returns at least the native screen resolution
    if love.window and love.window.getFullscreenModes then
        local orig_getModes = love.window.getFullscreenModes
        love.window.getFullscreenModes = function(display)
            local ok, modes = pcall(orig_getModes, display)
            if ok and type(modes) == "table" and #modes > 0 then
                return modes
            end
            local w, h = love.graphics.getDimensions()
            return { { width = w, height = h } }
        end
    end

    -- 2. Make setIcon a safe no-op on Android
    if love.window and love.window.setIcon then
        love.window.setIcon = function() return true end
    end

    -- 3. Guard setMode on Android so desktop resolution changes don't break the GL context
    if love.window and love.window.setMode then
        local orig_setMode = love.window.setMode
        love.window.setMode = function(w, h, flags)
            local cw, ch = love.graphics.getDimensions()
            -- Keep native Android fullscreen surface; notify resize if game expects it
            if cw > 0 and ch > 0 then
                if love.resize then
                    pcall(love.resize, cw, ch)
                end
                return true
            end
            return pcall(orig_setMode, w, h, flags)
        end
    end

    -- 4. Guard love.graphics.newCanvas for unsupported OpenGL ES canvas formats (e.g. rg11b10f)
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
            -- Handle newCanvas(w, h, settings) and newCanvas(w, h, layers, settings)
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
            -- Final safety fallback to default format
            if type(c) == "table" then
                local copy = {}
                for k, v in pairs(c) do copy[k] = v end
                copy.format = "normal"
                return orig_newCanvas(a, b, copy, d)
            end
            error(res, 2)
        end
    end

    -- 5. Polyfill custom love.filesystem mod-directory helpers present in Intravenous's Steam love.dll
    if love.filesystem then
        local custom_dirs = {}
        if not love.filesystem.getCurrentDirectory then
            love.filesystem.getCurrentDirectory = function()
                local copy = {}
                for i, v in ipairs(custom_dirs) do copy[i] = v end
                return copy
            end
        end
        if not love.filesystem.setCurrentDirectory then
            love.filesystem.setCurrentDirectory = function(dir)
                if dir then
                    table.insert(custom_dirs, dir)
                end
                return true
            end
        end
        if not love.filesystem.clearCurrentDirectory then
            love.filesystem.clearCurrentDirectory = function(dir)
                if not dir then
                    custom_dirs = {}
                else
                    for i = #custom_dirs, 1, -1 do
                        if custom_dirs[i] == dir then
                            table.remove(custom_dirs, i)
                        end
                    end
                end
                return true
            end
        end
    end

    -- 6. Ensure LÖVE ImageData_Pixel_* FFI structs exist (LÖVE 11.4 Android skips wrap_ImageData FFI cdef)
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
    do
        local ok_ffi, ffi = pcall(require, "ffi")
        if ok_ffi and ffi and not pcall(ffi.typeof, "struct ImageData_Pixel_R8 *") then
            pcall(ffi.cdef, IMAGEDATA_PIXEL_CDEFS)
        end
    end

    -- 7. Inject Android shims (Win32 ffi.C, ImageData_Pixel_* cdefs, filesystem helpers) into every love.thread worker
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

return M
