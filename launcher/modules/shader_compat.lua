-- Runtime GLSL ES compatibility wrapper for love.graphics.newShader on Android (v1.0.1).
-- Does not contain any game shaders; dynamically fixes common Desktop-GLSL -> GLSL ES 3.0 issues:
--   1. Strips illegal uniform/extern initializers in GLSL ES and applies their default values via shader:send().
--   2. Fixes strict int/float literal mismatches and adds #pragma language glsl3 on compile fallback.
--   3. Persists a lightweight strategy cache (shader_strategy_cache.txt) so subsequent launches
--      compile all 49 shaders on the very first attempt with zero failed GPU compiles.

local M = {
    installed = false,
    patched_count = 0,
    cache_hits = 0,
    errors = {},
}

local CACHE_FILE = "shader_strategy_cache.txt"
local strategy_cache = {}
local cache_dirty = false

-- Fast 32-bit FNV-1a hash + length for shader source lookup (pure LuaJIT, <0.05ms per shader)
local bit = require("bit")
local bxor = bit.bxor

local function hash_shader_key(code1, code2)
    local s1 = type(code1) == "string" and code1 or ""
    local s2 = type(code2) == "string" and code2 or ""
    local h = 2166136261
    local function feed(s)
        local n = #s
        for i = 1, n do
            h = bxor(h, string.byte(s, i))
            h = (h * 16777619) % 4294967296
        end
    end
    feed(s1)
    if #s2 > 0 then
        h = bxor(h, 255)
        feed(s2)
    end
    return string.format("%x_%d_%d", h, #s1, #s2)
end

local function load_cache()
    if not love.filesystem or not love.filesystem.read then return end
    local ok, data = pcall(love.filesystem.read, CACHE_FILE)
    if not ok or type(data) ~= "string" then return end
    for line in data:gmatch("[^\r\n]+") do
        local k, v = line:match("^([^=]+)=([123])$")
        if k and v then
            strategy_cache[k] = tonumber(v)
        end
    end
end

function M.flush_cache()
    if not cache_dirty then return end
    if not love.filesystem or not love.filesystem.write then return end
    local lines = {}
    for k, v in pairs(strategy_cache) do
        lines[#lines + 1] = k .. "=" .. tostring(v)
    end
    if #lines > 0 then
        pcall(love.filesystem.write, CACHE_FILE, table.concat(lines, "\n") .. "\n")
    end
    cache_dirty = false
end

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
        if line:match("^%s*//") then
            lines[#lines + 1] = line
        else
            local prefix, qual, utype, uname, expr, suffix =
                line:match("^(%s*)(%a+)%s+([%w_]+)%s+([%w_]+)%s*=%s*(.-)%s*;(.*)$")
            if (qual == "uniform" or qual == "extern") and utype and uname and expr then
                lines[#lines + 1] = string.format("%s%s %s %s;%s", prefix, qual, utype, uname, suffix or "")
                local val = eval_glsl_default(expr)
                if val ~= nil then
                    defaults[uname] = val
                end
            else
                lines[#lines + 1] = line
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
            lines[#lines + 1] = line
        else
            local prefix, qual, utype, rest =
                line:match("^(%s*)(%a+)%s+([%w_]+)(%s+.+)$")
            if (qual == "uniform" or qual == "extern") and FLOAT_TYPES[utype] then
                lines[#lines + 1] = string.format("%s%s highp %s%s", prefix, qual, utype, rest)
            else
                lines[#lines + 1] = line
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

local function needs_patch_heuristic(code)
    if type(code) ~= "string" then return false end
    if code:find("uniform%s+[%w_]+%s+[%w_]+%s*=") or code:find("extern%s+[%w_]+%s+[%w_]+%s*=") then
        return true
    end
    if code:find("[^%w_]sample[^%w_]") then
        return true
    end
    return false
end

function M.install()
    if M.installed then return end
    load_cache()
    local orig_newShader = love.graphics.newShader

    local function try_strategy(strat, code1, code2)
        if strat == 1 then
            return pcall(orig_newShader, code1, code2)
        elseif strat == 2 then
            local defaults = {}
            local p1 = patch_glsl_for_es3(code1, defaults, false)
            local p2 = code2 and patch_glsl_for_es3(code2, defaults, false) or nil
            local ok, res = pcall(orig_newShader, p1, p2)
            if ok then
                M.patched_count = M.patched_count + 1
                apply_defaults(res, defaults)
            end
            return ok, res
        else
            local defaults3 = {}
            local p1_3 = patch_glsl_for_es3(code1, defaults3, true)
            local p2_3 = code2 and patch_glsl_for_es3(code2, defaults3, true) or nil
            local ok, res = pcall(orig_newShader, p1_3, p2_3)
            if ok then
                M.patched_count = M.patched_count + 1
                apply_defaults(res, defaults3)
            end
            return ok, res
        end
    end

    love.graphics.newShader = function(code1, code2)
        local key = hash_shader_key(code1, code2)
        local cached = strategy_cache[key]

        -- Fast path: compile directly with the cached winning strategy (zero failed GPU compiles!)
        if cached then
            local ok, res = try_strategy(cached, code1, code2)
            if ok then
                M.cache_hits = M.cache_hits + 1
                return res
            end
        end

        -- Build ordered fallback list using upfront heuristic to skip doomed raw compiles
        local order
        if needs_patch_heuristic(code1) or needs_patch_heuristic(code2) then
            order = { 2, 3, 1 }
        else
            order = { 1, 2, 3 }
        end

        local errs = {}
        for i = 1, #order do
            local strat = order[i]
            if strat ~= cached then
                local ok, res = try_strategy(strat, code1, code2)
                if ok then
                    strategy_cache[key] = strat
                    cache_dirty = true
                    return res
                end
                errs[strat] = tostring(res)
            end
        end

        local msg = string.format(
            "Shader compile failed.\n[Original err]: %s\n[Stripped err]: %s\n[GLES3 err]: %s",
            tostring(errs[1]), tostring(errs[2]), tostring(errs[3])
        )
        table.insert(M.errors, msg)
        error(msg, 2)
    end

    M.installed = true
end

return M
