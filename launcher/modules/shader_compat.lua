-- Runtime GLSL ES compatibility wrapper for love.graphics.newShader on Android.
-- Does not contain any game shaders; dynamically fixes common Desktop-GLSL -> GLSL ES 3.0 issues on compile error.

local M = {
    installed = false,
    patched_count = 0,
    errors = {},
}

local function patch_glsl_for_es3(code)
    if type(code) ~= "string" then
        return code
    end
    local patched = code

    -- Fix common int/float literal mismatches in strict GLSL ES
    patched = patched:gsub("PI%s*%*%s*2%s*;", "PI * 2.0;")
    patched = patched:gsub("(%w+)%s*<%s*halfBufDiv", "float(%1) < halfBufDiv")
    patched = patched:gsub("([%w_]+)%s*<%s*bufDiv", "float(%1) < bufDiv")

    -- Ensure GLSL 3 (GLES 3.00) so non-constant loop bounds and const builtins work
    if not patched:find("#pragma%s+language%s+glsl3") then
        patched = "#pragma language glsl3\n" .. patched
    end

    return patched
end

function M.install()
    if M.installed then return end
    local orig_newShader = love.graphics.newShader

    love.graphics.newShader = function(code1, code2)
        -- 1. Try compiling unmodified first
        local ok, shader_or_err = pcall(orig_newShader, code1, code2)
        if ok then
            return shader_or_err
        end

        -- 2. Retry with GLSL ES 3.0 compatibility patches
        local p1 = patch_glsl_for_es3(code1)
        local p2 = code2 and patch_glsl_for_es3(code2) or nil
        local ok2, shader_or_err2 = pcall(orig_newShader, p1, p2)
        if ok2 then
            M.patched_count = M.patched_count + 1
            return shader_or_err2
        end

        -- 3. Record detailed error and rethrow
        local msg = string.format(
            "Shader compile failed.\n[Original err]: %s\n[Patched GLES3 err]: %s",
            tostring(shader_or_err), tostring(shader_or_err2)
        )
        table.insert(M.errors, msg)
        error(msg, 2)
    end

    M.installed = true
end

return M
