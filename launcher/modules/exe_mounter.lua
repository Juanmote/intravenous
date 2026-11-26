-- Locates, imports (via native Android SAF picker to MicroSD/External storage), and mounts
-- user-supplied intravenous.exe / intravenous_payload.zip without touching internal storage when SD is present.

local M = {
    KNOWN_ZIP_OFFSET = 70656,
    MOUNT_POINT = "iv",
    UNPACKED_DIR_NAME = "game_unpacked",
    CACHE_ZIP_NAME = "intravenous_payload.zip",
    mounted = false,
    mounted_source = nil,
    mounted_is_external = false,
    mounted_at_root = false,
}

local function file_info(path)
    if not path or path == "" then return nil end
    -- Check if path is an unpacked game directory (contains main.lua)
    local mf = io.open(path .. "/main.lua", "rb")
    if mf then
        mf:close()
        return { path = path, size = 1, is_dir = true }
    end
    local f = io.open(path, "rb")
    if not f then return nil end
    local size = f:seek("end") or 0
    f:close()
    if size <= 0 then return nil end
    return { path = path, size = size, is_dir = false }
end

-- Returns list of writable storage directories: { { removable=bool, label=string, path=string }, ... }
-- Removable MicroSD cards appear FIRST when mounted.
function M.get_storage_dirs()
    local dirs = {}
    if love.filesystem._ivGetStorageDirs then
        local raw = love.filesystem._ivGetStorageDirs() or ""
        for line in raw:gmatch("[^\r\n]+") do
            local rem, label, path = line:match("^([01])|(.-)|(.+)$")
            if path and path ~= "" then
                table.insert(dirs, {
                    removable = (rem == "1"),
                    label = label,
                    path = path,
                })
            end
        end
    end
    if #dirs == 0 then
        table.insert(dirs, {
            removable = false,
            label = "App Save Folder",
            path = love.filesystem.getSaveDirectory(),
        })
    end
    return dirs
end

function M.has_native_picker()
    return type(love.filesystem._ivPickGameFile) == "function" and love.system.getOS() == "Android"
end

function M.open_native_picker(target_dir)
    if not M.has_native_picker() then
        return false, "Native picker only available on Android APK"
    end
    return love.filesystem._ivPickGameFile(target_dir or "")
end

function M.get_import_status()
    if not love.filesystem._ivGetImportStatus then
        return { state = "idle", progress = 0, message = "", result_path = "" }
    end
    local raw = love.filesystem._ivGetImportStatus() or "idle|0||"
    local st, prog, msg, res = raw:match("^([^|]*)|([^|]*)|([^|]*)|(.*)$")
    return {
        state = st or "idle",
        progress = tonumber(prog) or 0,
        message = msg or "",
        result_path = res or "",
    }
end

function M.get_saved_payload_path()
    if love.filesystem._ivGetSavedPayloadPath then
        local p = love.filesystem._ivGetSavedPayloadPath()
        if p and p ~= "" and file_info(p) then
            return p
        end
    end
    return nil
end

function M.set_saved_payload_path(path)
    if love.filesystem._ivSetSavedPayloadPath then
        love.filesystem._ivSetSavedPayloadPath(path or "")
    end
end

-- Scans saved payload path, all Android external/MicroSD app dirs, save dir, and legacy paths.
function M.scan()
    local found = {}
    local seen = {}

    local function add_if_exists(path, meta)
        if not path or path == "" or seen[path] then return end
        local info = file_info(path)
        if info then
            seen[path] = true
            info.in_save_dir = meta.in_save_dir or false
            info.save_name = meta.save_name
            info.is_payload = meta.is_payload or false
            info.storage_label = meta.storage_label or "External"
            table.insert(found, info)
        end
    end

    -- 1. Saved path from Android SharedPreferences (e.g., MicroSD card!)
    local saved = M.get_saved_payload_path()
    if saved then
        add_if_exists(saved, { is_payload = true, storage_label = "Saved Location" })
    end

    -- 2. All Android external/MicroSD app dirs
    for _, d in ipairs(M.get_storage_dirs()) do
        add_if_exists(d.path .. "/" .. M.UNPACKED_DIR_NAME, { is_payload = true, storage_label = d.label .. " (Unpacked)" })
        add_if_exists(d.path .. "/" .. M.CACHE_ZIP_NAME, { is_payload = true, storage_label = d.label })
        add_if_exists(d.path .. "/intravenous.love", { is_payload = true, storage_label = d.label })
        add_if_exists(d.path .. "/intravenous.exe", { is_payload = false, storage_label = d.label })
    end

    -- 3. LÖVE save dir
    local save_dir = love.filesystem.getSaveDirectory()
    for _, name in ipairs({ M.CACHE_ZIP_NAME, "intravenous.love", "intravenous.exe" }) do
        local info = love.filesystem.getInfo(name)
        if info and info.type == "file" then
            local full = save_dir .. "/" .. name
            if not seen[full] then
                seen[full] = true
                table.insert(found, {
                    path = full,
                    save_name = name,
                    size = info.size or 0,
                    in_save_dir = true,
                    is_payload = (name ~= "intravenous.exe"),
                    storage_label = "Save Dir",
                })
            end
        end
    end

    -- 4. Legacy shared folders (fallback)
    local legacy = {
        "/sdcard/Intravenous/intravenous_payload.zip",
        "/sdcard/Intravenous/intravenous.exe",
        "/sdcard/Download/intravenous.exe",
        "/storage/emulated/0/Intravenous/intravenous.exe",
        "/storage/emulated/0/Download/intravenous.exe",
        "/storage/emulated/0/Android/data/org.love2d.android/files/save/intravenous_android/" .. M.CACHE_ZIP_NAME,
        "/storage/emulated/0/Android/data/org.love2d.android/files/save/intravenous_android/intravenous.exe",
    }
    for _, p in ipairs(legacy) do
        add_if_exists(p, { is_payload = p:sub(-4) == ".zip", storage_label = "Shared Storage" })
    end

    return found
end

function M.find_zip_offset(path)
    local f, err = io.open(path, "rb")
    if not f then
        return nil, "Cannot open file: " .. tostring(err)
    end

    f:seek("set", 0)
    if f:read(4) == "PK\x03\x04" then
        f:close()
        return 0
    end

    if f:seek("set", M.KNOWN_ZIP_OFFSET) and f:read(4) == "PK\x03\x04" then
        f:close()
        return M.KNOWN_ZIP_OFFSET
    end

    f:seek("set", 0)
    local chunk_size = 65536
    local max_scan = 4 * 1024 * 1024
    local pos = 0
    local tail = ""
    while pos < max_scan do
        local data = f:read(chunk_size)
        if not data then break end
        local buf = tail .. data
        local idx = buf:find("PK\x03\x04", 1, true)
        if idx then
            local found_offset = pos - #tail + (idx - 1)
            f:close()
            return found_offset
        end
        tail = data:sub(-3)
        pos = pos + #data
    end

    f:close()
    return nil, "ZIP header (PK\\x03\\x04) not found"
end

function M.extract_zip_payload(src_path, zip_offset, target_dir)
    local fin, err = io.open(src_path, "rb")
    if not fin then
        return false, "Failed to open source: " .. tostring(err)
    end
    fin:seek("set", zip_offset)

    local dst_dir = target_dir or love.filesystem.getSaveDirectory()
    if dst_dir == love.filesystem.getSaveDirectory() then
        love.filesystem.createDirectory("")
    end
    local dst_path = dst_dir .. "/" .. M.CACHE_ZIP_NAME
    local fout, werr = io.open(dst_path, "wb")
    if not fout then
        fin:close()
        return false, "Failed to create payload zip: " .. tostring(werr)
    end

    local buf_size = 1024 * 1024
    while true do
        local chunk = fin:read(buf_size)
        if not chunk or #chunk == 0 then break end
        local ok_w, write_err = fout:write(chunk)
        if not ok_w then
            fin:close()
            fout:close()
            return false, "Write error: " .. tostring(write_err)
        end
    end

    fin:close()
    fout:close()
    M.set_saved_payload_path(dst_path)
    return true, dst_path
end

function M.unmount()
    if M.mounted and M.mounted_source then
        love.filesystem.unmount(M.mounted_source)
    end
    M.mounted = false
    M.mounted_source = nil
    M.mounted_is_external = false
    M.mounted_at_root = false
end

local function mount_path(source, is_external, mount_point, append)
    if is_external and love.filesystem._ivMountExternal then
        return love.filesystem._ivMountExternal(source, mount_point, append)
    end
    return love.filesystem.mount(source, mount_point, append)
end

-- Instant boot fast-path: directly mount the saved payload path (unpacked dir or zip)
-- without scanning 15+ fallback storage locations.
function M.try_fast_mount(mount_point)
    if not love.filesystem._ivMountExternal then return false end
    local saved = M.get_saved_payload_path()
    if not saved then return false end
    local mp = (mount_point ~= nil) and mount_point or ""
    local append = (mp ~= "")
    M.unmount()
    if mount_path(saved, true, mp, append) then
        M.mounted = true
        M.mounted_source = saved
        M.mounted_is_external = true
        M.mounted_at_root = (mp == "")
        return true
    end
    return false
end

function M.mount_candidate(entry, mount_point, target_dir)
    if mount_point == nil then
        mount_point = M.MOUNT_POINT
    end
    local append = (mount_point ~= "")
    M.unmount()

    -- Case 1: Native external mount directly from MicroSD / External storage (zero copy!)
    if love.filesystem._ivMountExternal and entry.path then
        if mount_path(entry.path, true, mount_point, append) then
            M.mounted = true
            M.mounted_source = entry.path
            M.mounted_is_external = true
            M.mounted_at_root = (mount_point == "")
            M.set_saved_payload_path(entry.path)
            return true, "Mounted directly: " .. entry.path
        end
    end

    -- Case 2: Already inside LÖVE save dir
    if entry.in_save_dir and entry.save_name then
        if mount_path(entry.save_name, false, mount_point, append) then
            M.mounted = true
            M.mounted_source = entry.save_name
            M.mounted_is_external = false
            M.mounted_at_root = (mount_point == "")
            return true, "Mounted from save dir: " .. entry.save_name
        end
    end

    -- Case 3: Extract ZIP payload (offset 70656 / auto) into target_dir (MicroSD preferred!)
    local offset, err = M.find_zip_offset(entry.path)
    if not offset then
        return false, err
    end

    local ok_ext, dst_path = M.extract_zip_payload(entry.path, offset, target_dir)
    if not ok_ext then
        return false, dst_path
    end

    local use_ext = (love.filesystem._ivMountExternal ~= nil)
    local src = use_ext and dst_path or M.CACHE_ZIP_NAME
    if not mount_path(src, use_ext, mount_point, append) then
        return false, "PhysFS failed to mount: " .. tostring(src)
    end

    M.mounted = true
    M.mounted_source = src
    M.mounted_is_external = use_ext
    M.mounted_at_root = (mount_point == "")
    return true, string.format("Extracted (offset %d) & mounted %s", offset, dst_path)
end

function M.remount_at_root()
    if not M.mounted or not M.mounted_source then
        return false
    end
    if M.mounted_at_root then
        return true
    end
    local src = M.mounted_source
    local is_ext = M.mounted_is_external
    love.filesystem.unmount(src)
    local ok = mount_path(src, is_ext, "", false)
    if not ok then
        mount_path(src, is_ext, M.MOUNT_POINT, true)
        M.mounted_at_root = false
        return false
    end
    M.mounted_at_root = true
    return true
end

function M.restore_launcher_mount()
    if not M.mounted or not M.mounted_source then return end
    love.filesystem.unmount(M.mounted_source)
    mount_path(M.mounted_source, M.mounted_is_external, M.MOUNT_POINT, true)
    M.mounted_at_root = false
end

return M
