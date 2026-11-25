-- Scans for user-supplied intravenous.exe (or intravenous.love) and mounts its ZIP payload.
-- Supports both direct PhysFS mount (in save dir) and stripping the PE header (offset 70656 / auto-detected PK\x03\x04).

local M = {
    KNOWN_ZIP_OFFSET = 70656,
    MOUNT_POINT = "iv",
    CACHE_ZIP_NAME = "intravenous_payload.zip",
    mounted = false,
    mounted_source = nil,
}

local function candidate_external_paths()
    local save_dir = love.filesystem.getSaveDirectory()
    return {
        save_dir .. "/intravenous.exe",
        save_dir .. "/intravenous.love",
        save_dir .. "/" .. M.CACHE_ZIP_NAME,
        "/sdcard/Intravenous/intravenous.exe",
        "/sdcard/Intravenous/intravenous.love",
        "/sdcard/Download/intravenous.exe",
        "/sdcard/Download/intravenous.love",
        "/sdcard/lovegame/intravenous.exe",
        "/storage/emulated/0/Intravenous/intravenous.exe",
        "/storage/emulated/0/Download/intravenous.exe",
        "/storage/emulated/0/Android/data/org.love2d.android/files/save/intravenous_android/intravenous.exe",
        "/storage/emulated/0/Android/data/org.love2d.android/files/save/lovegame/intravenous.exe",
    }
end

local function file_info(path)
    local f, err = io.open(path, "rb")
    if not f then
        return nil, err
    end
    local size = f:seek("end")
    f:close()
    return { path = path, size = size }
end

function M.scan()
    local found = {}
    local seen = {}

    -- Check LÖVE save dir items first
    for _, name in ipairs({ M.CACHE_ZIP_NAME, "intravenous.love", "intravenous.exe" }) do
        local info = love.filesystem.getInfo(name)
        if info and info.type == "file" then
            local full = love.filesystem.getSaveDirectory() .. "/" .. name
            seen[full] = true
            table.insert(found, {
                path = full,
                save_name = name,
                size = info.size or 0,
                in_save_dir = true,
            })
        end
    end

    -- Check external paths via io.open
    for _, path in ipairs(candidate_external_paths()) do
        if not seen[path] then
            local info = file_info(path)
            if info then
                seen[path] = true
                info.in_save_dir = false
                table.insert(found, info)
            end
        end
    end

    return found
end

-- Finds the ZIP local file header ("PK\x03\x04") inside a fused .exe or .zip/.love
function M.find_zip_offset(path)
    local f, err = io.open(path, "rb")
    if not f then
        return nil, "Cannot open file: " .. tostring(err)
    end

    -- 1. Check offset 0 (pure .zip / .love)
    f:seek("set", 0)
    local magic0 = f:read(4)
    if magic0 == "PK\x03\x04" then
        f:close()
        return 0
    end

    -- 2. Check known Intravenous Steam offset (70656)
    local ok_seek = f:seek("set", M.KNOWN_ZIP_OFFSET)
    if ok_seek then
        local magic = f:read(4)
        if magic == "PK\x03\x04" then
            f:close()
            return M.KNOWN_ZIP_OFFSET
        end
    end

    -- 3. Scan first 4 MB for PK\x03\x04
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
    return nil, "ZIP header (PK\\x03\\x04) not found in first 4 MB"
end

-- Copies the ZIP payload (starting at zip_offset) into LÖVE save directory as CACHE_ZIP_NAME
-- so PhysFS can mount it cleanly regardless of Android storage restrictions or PE stub.
function M.extract_zip_payload(src_path, zip_offset, on_progress)
    local fin, err = io.open(src_path, "rb")
    if not fin then
        return false, "Failed to open source: " .. tostring(err)
    end
    local total_size = fin:seek("end") or 0
    local payload_size = total_size - zip_offset
    fin:seek("set", zip_offset)

    local dst_path = love.filesystem.getSaveDirectory() .. "/" .. M.CACHE_ZIP_NAME
    -- Ensure save dir exists
    love.filesystem.createDirectory("")
    local fout, werr = io.open(dst_path, "wb")
    if not fout then
        fin:close()
        return false, "Failed to create cache zip: " .. tostring(werr)
    end

    local buf_size = 1024 * 1024 -- 1 MB chunks
    local written = 0
    while true do
        local chunk = fin:read(buf_size)
        if not chunk or #chunk == 0 then break end
        local ok_w, write_err = fout:write(chunk)
        if not ok_w then
            fin:close()
            fout:close()
            return false, "Write error: " .. tostring(write_err)
        end
        written = written + #chunk
        if on_progress then
            on_progress(written, payload_size)
        end
    end

    fin:close()
    fout:close()
    return true, M.CACHE_ZIP_NAME
end

function M.mount_candidate(entry, mount_point)
    mount_point = mount_point or M.MOUNT_POINT
    if M.mounted then
        love.filesystem.unmount(M.mounted_source)
        M.mounted = false
        M.mounted_source = nil
    end

    -- Case 1: Already inside save dir — try mounting directly first!
    if entry.in_save_dir and entry.save_name then
        local ok = love.filesystem.mount(entry.save_name, mount_point, true)
        if ok then
            M.mounted = true
            M.mounted_source = entry.save_name
            return true, "Mounted directly from save dir: " .. entry.save_name
        end
    end

    -- Case 2: Detect ZIP offset and copy pure ZIP payload into save dir
    local offset, err = M.find_zip_offset(entry.path)
    if not offset then
        return false, err
    end

    local ok_ext, res = M.extract_zip_payload(entry.path, offset)
    if not ok_ext then
        return false, res
    end

    local ok_mount = love.filesystem.mount(M.CACHE_ZIP_NAME, mount_point, true)
    if not ok_mount then
        return false, "PhysFS failed to mount extracted payload: " .. M.CACHE_ZIP_NAME
    end

    M.mounted = true
    M.mounted_source = M.CACHE_ZIP_NAME
    return true, string.format("Extracted (offset %d) & mounted %s", offset, M.CACHE_ZIP_NAME)
end

return M
