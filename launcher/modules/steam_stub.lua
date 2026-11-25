-- Steam API stub for Android (no copyrighted code).
-- Intercepts FFI loads of steam_api64 / steam_api and provides safe no-op fallbacks.

local M = {
    installed = false,
    intercepted_libs = {},
    calls = {},
}

local function make_dummy_proxy(name)
    local proxy = {}
    local mt = {}
    function mt.__index(_, key)
        return function(...)
            table.insert(M.calls, string.format("%s.%s", name, tostring(key)))
            -- Common Steam init/check functions expect booleans or numbers
            local k = tostring(key):lower()
            if k:find("init") or k:find("restart") then
                return false
            elseif k:find("count") or k:find("get") or k:find("num") then
                return 0
            end
            return false
        end
    end
    function mt.__call(_, ...)
        return false
    end
    return setmetatable(proxy, mt)
end

function M.install(opts)
    opts = opts or {}
    if M.installed then
        return true
    end

    -- 1. Hook ffi.load & ffi.C so Windows/Steam symbols never crash on Android
    local ok, ffi = pcall(require, "ffi")
    if ok and ffi then
        if ffi.load then
            local orig_load = ffi.load
            ffi.load = function(name, global)
                local lname = tostring(name):lower()
                if lname:find("steam_api") or lname:find("sdkencryptedappticket") then
                    table.insert(M.intercepted_libs, tostring(name))
                    return make_dummy_proxy(tostring(name))
                end
                return orig_load(name, global)
            end
        end

        if ffi.C then
            local orig_C = ffi.C
            local win32_shims = {
                -- Called by engine/translation.lua (0x040A = es-ES; falls back to "en" if unmapped)
                GetUserDefaultUILanguage = function()
                    return 0x040A
                end,
            }
            ffi.C = setmetatable(win32_shims, {
                __index = function(_, key)
                    return orig_C[key]
                end,
            })
        end

        if ffi.metatype then
            local orig_metatype = ffi.metatype
            ffi.metatype = function(ct, mt)
                local ok_m, res = pcall(orig_metatype, ct, mt)
                if ok_m then
                    return res
                end
                if tostring(res):find("protected metatable") then
                    return type(ct) == "string" and ffi.typeof(ct) or ct
                end
                error(res, 2)
            end
        end
    end

    -- 2. Note: Intravenous's own game/steam_envinit.lua sets up MODENV and
    -- game/steam.lua checks `if not steam then return end` gracefully.
    -- Only override module preloads if explicitly forced.
    if opts.force_preload then
        local steam_module = {
            initialized = false,
            available = false,
            init = function() return false end,
            shutdown = function() end,
            update = function() end,
            runCallbacks = function() end,
            setAchievement = function() return false end,
            getAchievement = function() return false end,
            clearAchievement = function() return false end,
            storeStats = function() return false end,
            setRichPresence = function() return false end,
            clearRichPresence = function() end,
            isOverlayEnabled = function() return false end,
            getPersonaName = function() return "AndroidPlayer" end,
            getCurrentGameLanguage = function() return "english" end,
        }
        setmetatable(steam_module, {
            __index = function(_, key)
                return function(...)
                    table.insert(M.calls, "steam." .. tostring(key))
                    return false
                end
            end
        })

        package.preload["game.steam"] = function() return steam_module end
        package.preload["game/steam"] = function() return steam_module end
        package.preload["game.steam_envinit"] = function() return true end
        package.preload["game/steam_envinit"] = function() return true end
    end

    M.installed = true
    return true
end

return M
