-- Bytecode & runtime diagnostic module for LuaJIT 2.1 (GC64/FR2) verification.

local M = {}

local function bytes_to_hex(str, max_len)
    if not str then return "(nil)" end
    local n = math.min(#str, max_len or #str)
    local out = {}
    for i = 1, n do
        out[i] = string.format("%02X", str:byte(i))
    end
    return table.concat(out, " ")
end

function M.get_runtime_info()
    local major, minor, rev, codename = love.getVersion()
    local jit_ver = jit and jit.version or "Lua (no JIT)"
    local jit_arch = jit and jit.arch or "unknown"
    local jit_os = jit and jit.os or "unknown"
    local jit_on = jit and jit.status and tostring(jit.status()) or "n/a"

    local ok_ffi, ffi = pcall(require, "ffi")
    local is_64 = ok_ffi and ffi.abi("64bit") or false
    local is_le = ok_ffi and ffi.abi("le") or false

    -- Dump a tiny dummy function (unstripped) to see the exact LuaJIT bytecode header emitted by THIS build
    local ok_dump, dumped = pcall(string.dump, function() return 42 end, false)
    local local_hdr = ok_dump and bytes_to_hex(dumped, 5) or ("dump error: " .. tostring(dumped))
    local expected_hdr = "1B 4C 4A 02 08"
    -- Byte 5 flags: bit 0 = BE (0=LE), bit 3 = FR2 (0x08). Bit 4 (0x10 = DETERMINISTIC) is compatible.
    local flags = ok_dump and dumped:byte(5) or 0
    local hdr_match = ok_dump and dumped:sub(1, 4) == "\27LJ\2" and (flags % 2 == 0) and (math.floor(flags / 8) % 2 == 1)

    return {
        love_version = string.format("%d.%d.%d (%s)", major, minor, rev, codename),
        os = love.system.getOS(),
        jit_version = jit_ver,
        jit_arch = jit_arch,
        jit_os = jit_os,
        jit_status = jit_on,
        ffi_64bit = is_64,
        ffi_le = is_le,
        local_bytecode_header = local_hdr,
        expected_bytecode_header = expected_hdr,
        header_matches_steam = hdr_match,
        save_dir = love.filesystem.getSaveDirectory(),
        screen_w = love.graphics.getWidth(),
        screen_h = love.graphics.getHeight(),
        joysticks = love.joystick.getJoystickCount(),
    }
end

local function walk_count(dir, stats)
    local items = love.filesystem.getDirectoryItems(dir)
    for _, item in ipairs(items) do
        local path = (dir == "" and item) or (dir .. "/" .. item)
        local info = love.filesystem.getInfo(path)
        if info then
            if info.type == "directory" then
                walk_count(path, stats)
            elseif info.type == "file" then
                stats.total = stats.total + 1
                local ext = item:match("%.([^%.]+)$")
                ext = ext and ext:lower() or "other"
                stats.by_ext[ext] = (stats.by_ext[ext] or 0) + 1
                if ext == "lua" and #stats.sample_lua < 10 then
                    table.insert(stats.sample_lua, path)
                end
            end
        end
    end
end

function M.run_mounted_diagnostics(mount_point)
    local lines = {}
    local function log(s)
        table.insert(lines, s)
    end

    local info = M.get_runtime_info()
    log("=== RUNTIME DIAGNOSTICS ===")
    log("LÖVE: " .. info.love_version .. " | OS: " .. info.os)
    log("LuaJIT: " .. info.jit_version .. " (" .. info.jit_arch .. "/" .. info.jit_os .. ")")
    log("FFI 64-bit: " .. tostring(info.ffi_64bit) .. " | LE: " .. tostring(info.ffi_le))
    log("Local bytecode hdr:    " .. info.local_bytecode_header)
    log("Expected Steam hdr:    " .. info.expected_bytecode_header)
    log("Header match:          " .. (info.header_matches_steam and "PASS (EXACT MATCH!)" or "MISMATCH"))
    log("")

    if not mount_point then
        log("No archive mounted yet. Place intravenous.exe in save dir or /sdcard/Intravenous/ and mount it.")
        return lines
    end

    log("=== ARCHIVE SCAN (" .. mount_point .. ") ===")
    local stats = { total = 0, by_ext = {}, sample_lua = {} }
    walk_count(mount_point, stats)
    log(string.format("Total files: %d | .lua: %d | .ogg: %d | .gdsmap: %d",
        stats.total, stats.by_ext["lua"] or 0, stats.by_ext["ogg"] or 0, stats.by_ext["gdsmap"] or 0))

    -- Test loading key bytecode files without executing them
    local targets = {
        mount_point .. "/conf.lua",
        mount_point .. "/main.lua",
        mount_point .. "/game/steam.lua",
        mount_point .. "/game/steam_envinit.lua",
        mount_point .. "/engine/ffiimagedata.lua",
    }
    for _, sample in ipairs(stats.sample_lua) do
        if #targets < 8 then
            table.insert(targets, sample)
        end
    end

    log("")
    log("=== BYTECODE LOAD TEST (loadstring only, no exec) ===")
    local passed, failed = 0, 0
    for _, path in ipairs(targets) do
        if love.filesystem.getInfo(path) then
            local data, rerr = love.filesystem.read(path)
            if not data then
                log("[READ ERR] " .. path .. ": " .. tostring(rerr))
                failed = failed + 1
            else
                local hdr = bytes_to_hex(data, 5)
                local fn, lerr = loadstring(data, "@" .. path)
                if fn then
                    log(string.format("[PASS] %s | hdr=%s | %d B", path, hdr, #data))
                    passed = passed + 1
                else
                    log(string.format("[FAIL] %s | hdr=%s | err=%s", path, hdr, tostring(lerr)))
                    failed = failed + 1
                end
            end
        end
    end

    log("")
    log(string.format("SUMMARY: %d passed, %d failed", passed, failed))

    -- Persist diagnostic report to save directory
    love.filesystem.write("diag_log.txt", table.concat(lines, "\n") .. "\n")
    return lines
end

return M
