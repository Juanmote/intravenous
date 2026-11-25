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

    M.installed = true
end

return M
