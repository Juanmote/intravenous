-- Runtime GLSL ES compatibility wrapper for love.graphics.newShader on Android.
-- Does not contain any game shaders; dynamically fixes common Desktop-GLSL -> GLSL ES 3.0 issues:
--   1. Strips illegal uniform/extern initializers in GLSL ES and applies their default values via shader:send().
--   2. Fixes strict int/float literal mismatches and adds #pragma language glsl3 on compile fallback.

local M = {
    installed = false,
    patched_count = 0,
    errors = {},
}

local function make_vec_mt()
    local mt = {}
    mt.__mul = function(a, b)
        if type(a) == "table" and type(b) == "number" then
            local out = {}
            for i = 1, #a do out[i] = a[i] * b end
            return setmetatable(out, mt)
        elseif type(a) == "number" and type(b) == "table" then
            local out = {}
            for i = 1, #b do out[i] = a * b[i] end
            return setmetatable(out, mt)
        elseif type(a) == "table" and type(b) == "table" then
            local out = {}
            for i = 1, #a do out[i] = a[i] * (b[i] or 1) end
            return setmetatable(out, mt)
        end
    end
    mt.__div = function(a, b)
        if type(a) == "table" and type(b) == "number" then
            local out = {}
            for i = 1, #a do out[i] = a[i] / b end
            return setmetatable(out, mt)
        end
    end
    return mt
end

local vec_mt = make_vec_mt()

local function make_vec(n, ...)
    local args = { ... }
    local out = {}
    if #args == 1 then
        for i = 1, n do out[i] = args[1] end
    else
        for i = 1, n do out[i] = args[i] or 0 end
    end
    return setmetatable(out, vec_mt)
end

local function eval_glsl_default(expr)
    if not expr then return nil end
    local env = {
        vec2 = function(...) return make_vec(2, ...) end,
        vec3 = function(...) return make_vec(3, ...) end,
        vec4 = function(...) return make_vec(4, ...) end,
        float = function(x) return tonumber(x) or 0 end,
        int = function(x) return math.floor(tonumber(x) or 0) end,
    }
    local fn = loadstring("return " .. expr)
    if not fn then return nil end
    setfenv(fn, env)
    local ok, val = pcall(fn)
    if not ok then return nil end
    if type(val) == "table" then
        setmetatable(val, nil)
    end
    return val
end

local function strip_uniform_initializers(code, defaults)
    if type(code) ~= "string" then return code end
    local lines = {}
    for line in (code .. "\n"):gmatch("(.-)\n") do
        -- Ignore commented-out lines
        if line:match("^%s*//") then
            table.insert(lines, line)
        else
            local prefix, qual, utype, uname, expr, suffix =
                line:match("^(%s*)(%a+)%s+([%w_]+)%s+([%w_]+)%s*=%s*(.-)%s*;(.*)$")
            if (qual == "uniform" or qual == "extern") and utype and uname and expr then
                table.insert(lines, string.format("%s%s %s %s;%s", prefix, qual, utype, uname, suffix or ""))
                local val = eval_glsl_default(expr)
                if val ~= nil then
                    defaults[uname] = val
                end
            else
                table.insert(lines, line)
            end
        end
    end
    return table.concat(lines, "\n")
end

local FLOAT_TYPES = {
    float = true, number = true,
    int = true, uint = true,
    vec2 = true, vec3 = true, vec4 = true,
    ivec2 = true, ivec3 = true, ivec4 = true,
    mat2 = true, mat3 = true, mat4 = true,
}

local function qualify_uniforms_highp(code)
    local lines = {}
    for line in (code .. "\n"):gmatch("(.-)\n") do
        if line:match("^%s*//") then
            table.insert(lines, line)
        else
            local prefix, qual, utype, rest =
                line:match("^(%s*)(%a+)%s+([%w_]+)(%s+.+)$")
            if (qual == "uniform" or qual == "extern") and FLOAT_TYPES[utype] then
                table.insert(lines, string.format("%s%s highp %s%s", prefix, qual, utype, rest))
            else
                table.insert(lines, line)
            end
        end
    end
    return table.concat(lines, "\n")
end

local function patch_glsl_for_es3(code, defaults, force_glsl3)
    if type(code) ~= "string" then
        return code
    end
    local patched = strip_uniform_initializers(code, defaults)
    patched = qualify_uniforms_highp(patched)

    -- Fix common int/float literal mismatches in strict GLSL ES
    patched = patched:gsub("(const%s+float%s+[%w_]+%s*=%s*)(%d+)%s*;", "%1%2.0;")
    patched = patched:gsub("([^%d.])(%d+)%s*%*%s*0%.5", "%1%2.0 * 0.5")
    patched = patched:gsub("PI%s*%*%s*2%s*;", "PI * 2.0;")
    patched = patched:gsub("magnitude%s*%*%s*2%s*;", "magnitude * 2.0;")
    patched = patched:gsub("scaleDiv%s*%-%s*1%s*;", "scaleDiv - 1.0;")
    patched = patched:gsub("pow%((.-),%s*(%d+)%s*%)", "pow(%1, %2.0)")
    patched = patched:gsub("(%w+)%s*<%s*halfBufDiv", "float(%1) < halfBufDiv")
    patched = patched:gsub("([%w_]+)%s*<%s*bufDiv", "float(%1) < bufDiv")
    patched = patched:gsub("%*%s*penumbraStrength%s*%*", "* float(penumbraStrength) *")
    patched = patched:gsub("stepCount%s*%*%s*3%.0", "float(stepCount) * 3.0")
    patched = patched:gsub("%(i%s*%+%s*1%.0%)", "(float(i) + 1.0)")
    patched = patched:gsub("if%s*%(%s*center%.r%s*==", "if (center ==")

    -- `sample` is a reserved keyword in GLSL ES 3.00+
    patched = patched:gsub("([^%w_])sample([^%w_])", "%1_iv_sample%2")

    -- In GLSL 3 (GLES 3.00), `texture(...)` is a builtin function, so a parameter named
    -- `Image texture` shadows it and breaks Texel(texture, ...). Rename it safely.
    if force_glsl3 and patched:find("Image%s+texture[^%w_]") then
        patched = patched:gsub("([^%w_])texture([^%w_(])", "%1_love_tex%2")
    end

    if force_glsl3 and not patched:find("#pragma%s+language%s+glsl3") then
        patched = "#pragma language glsl3\n" .. patched
    end

    return patched
end

local function apply_defaults(shader, defaults)
    for name, val in pairs(defaults) do
        pcall(shader.send, shader, name, val)
    end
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

        -- 2. Try stripping uniform initializers + int/float fixes (keeping original GLSL version)
        local defaults = {}
        local p1 = patch_glsl_for_es3(code1, defaults, false)
        local p2 = code2 and patch_glsl_for_es3(code2, defaults, false) or nil
        local ok2, shader_or_err2 = pcall(orig_newShader, p1, p2)
        if ok2 then
            M.patched_count = M.patched_count + 1
            apply_defaults(shader_or_err2, defaults)
            return shader_or_err2
        end

        -- 3. Retry with #pragma language glsl3 enabled (GLES 3.00)
        local defaults3 = {}
        local p1_3 = patch_glsl_for_es3(code1, defaults3, true)
        local p2_3 = code2 and patch_glsl_for_es3(code2, defaults3, true) or nil
        local ok3, shader_or_err3 = pcall(orig_newShader, p1_3, p2_3)
        if ok3 then
            M.patched_count = M.patched_count + 1
            apply_defaults(shader_or_err3, defaults3)
            return shader_or_err3
        end

        -- 4. Record detailed error and rethrow
        local msg = string.format(
            "Shader compile failed.\n[Original err]: %s\n[Stripped err]: %s\n[GLES3 err]: %s",
            tostring(shader_or_err), tostring(shader_or_err2), tostring(shader_or_err3)
        )
        table.insert(M.errors, msg)
        error(msg, 2)
    end

    M.installed = true
end

return M
