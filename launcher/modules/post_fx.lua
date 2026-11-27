-- Post-processing Filters & Color Profiles for Intravenous on Android.
-- Implements the 6 Filters and 6 Color profiles from Master of Darkness (master-of-darkness-recomp)
-- in a single GLSL ES 3.0 pass with zero overhead when Sharp + Original are selected.
-- Integrates natively into Intravenous's Options -> General menu right below Brightness.

local i18n = require("modules.i18n")

local M = {
    filter = "sharp",   -- "sharp", "sharp_smooth", "smooth", "scanlines", "crt", "crt_curved"
    color  = "original", -- "original", "tv", "vivid", "night", "sepia", "green"
    on_change = nil,
    installed = false,
    active_filter_buttons = setmetatable({}, { __mode = "k" }),
    active_color_buttons  = setmetatable({}, { __mode = "k" }),
}

M.FILTERS = {
    { id = "sharp",        idx = 0, key = "IV_FILTER_SHARP",        fallback = "Sharp" },
    { id = "sharp_smooth", idx = 1, key = "IV_FILTER_SHARP_SMOOTH", fallback = "Sharp smoothed" },
    { id = "smooth",       idx = 2, key = "IV_FILTER_SMOOTH",       fallback = "Smooth" },
    { id = "scanlines",    idx = 3, key = "IV_FILTER_SCANLINES",    fallback = "Scanlines" },
    { id = "crt",          idx = 4, key = "IV_FILTER_CRT",          fallback = "CRT" },
    { id = "crt_curved",   idx = 5, key = "IV_FILTER_CRT_CURVED",   fallback = "Curved CRT" },
}

M.COLORS = {
    { id = "original", idx = 0, key = "IV_COLOR_ORIGINAL", fallback = "Original" },
    { id = "tv",       idx = 1, key = "IV_COLOR_TV",       fallback = "Old TV" },
    { id = "vivid",    idx = 2, key = "IV_COLOR_VIVID",    fallback = "Vivid" },
    { id = "night",    idx = 3, key = "IV_COLOR_NIGHT",    fallback = "Night" },
    { id = "sepia",    idx = 4, key = "IV_COLOR_SEPIA",    fallback = "Sepia" },
    { id = "green",    idx = 5, key = "IV_COLOR_GREEN",    fallback = "Green screen" },
}

local FILTER_BY_ID = {}
for i, f in ipairs(M.FILTERS) do
    f.order = i
    FILTER_BY_ID[f.id] = f
end

local COLOR_BY_ID = {}
for i, c in ipairs(M.COLORS) do
    c.order = i
    COLOR_BY_ID[c.id] = c
end

function M.get_filter_label(id)
    local f = FILTER_BY_ID[id or M.filter] or M.FILTERS[1]
    return i18n.t(f.key, f.fallback)
end

function M.get_color_label(id)
    local c = COLOR_BY_ID[id or M.color] or M.COLORS[1]
    return i18n.t(c.key, c.fallback)
end

local function refresh_buttons(tbl)
    for btn in pairs(tbl) do
        if btn and type(btn.updateText) == "function" then
            pcall(btn.updateText, btn)
        end
    end
end

function M.set_filter(id)
    if not FILTER_BY_ID[id] then return end
    M.filter = id
    refresh_buttons(M.active_filter_buttons)
    if M.on_change then
        pcall(M.on_change, M.filter, M.color)
    end
end

function M.set_color(id)
    if not COLOR_BY_ID[id] then return end
    M.color = id
    refresh_buttons(M.active_color_buttons)
    if M.on_change then
        pcall(M.on_change, M.filter, M.color)
    end
end

function M.cycle_filter(dir)
    local cur = FILTER_BY_ID[M.filter] or M.FILTERS[1]
    local step = (dir == -1) and -1 or 1
    local next_order = ((cur.order - 1 + step) % #M.FILTERS) + 1
    M.set_filter(M.FILTERS[next_order].id)
end

function M.cycle_color(dir)
    local cur = COLOR_BY_ID[M.color] or M.COLORS[1]
    local step = (dir == -1) and -1 or 1
    local next_order = ((cur.order - 1 + step) % #M.COLORS) + 1
    M.set_color(M.COLORS[next_order].id)
end

function M.is_active()
    return M.filter ~= "sharp" or M.color ~= "original"
end

-- GLSL ES 3.0 safe single-pass shader (no uniform initializers, highp floats, no reserved keywords).
local POST_FX_GLSL = [[
extern highp vec2 u_res;
extern highp float u_filter;
extern highp float u_color;

vec3 apply_color_profile(vec3 c, float mode) {
    if (mode < 0.5) {
        return c;
    }
    if (mode < 1.5) {
        // Old TV: lifted blacks, softer highlights, slightly warm, lower saturation
        vec3 o = mix(vec3(16.0 / 255.0), vec3(240.0 / 255.0), c);
        float yy = dot(o, vec3(0.299, 0.587, 0.114));
        o = mix(vec3(yy), o, 0.82);
        o.r += 8.0 / 255.0;
        o.b -= 6.0 / 255.0;
        return clamp(o, 0.0, 1.0);
    }
    if (mode < 2.5) {
        // Vivid: deeper shadows and richer saturation
        vec3 o = pow(max(c, vec3(0.0)), vec3(1.12));
        float yy = dot(o, vec3(0.299, 0.587, 0.114));
        o = mix(vec3(yy), o, 1.28);
        return clamp(o, 0.0, 1.0);
    }
    if (mode < 3.5) {
        // Night: moonlight cold shadows, slightly muted, warm highlights stay
        vec3 o = mix(vec3(6.0 / 255.0), vec3(236.0 / 255.0), c);
        float yy = dot(o, vec3(0.299, 0.587, 0.114));
        float t = 1.0 - yy;
        o = mix(vec3(yy), o, 0.90);
        o.r -= (22.0 / 255.0) * t;
        o.g -= (6.0 / 255.0) * t;
        o.b += (26.0 / 255.0) * t;
        return clamp(o, 0.0, 1.0);
    }
    if (mode < 4.5) {
        // Sepia: old photograph
        float v = dot(c, vec3(0.299, 0.587, 0.114));
        vec3 o = vec3(0.10 + 0.95 * v, 0.06 + 0.80 * v, 0.03 + 0.58 * v);
        return clamp(o, 0.0, 1.0);
    }
    // Green screen: 4 classic portable green shades (#0F380F, #306230, #8BAC0F, #9BBC0F)
    float y = dot(c, vec3(0.299, 0.587, 0.114));
    vec3 g0 = vec3(15.0 / 255.0,  56.0 / 255.0, 15.0 / 255.0);
    vec3 g1 = vec3(48.0 / 255.0,  98.0 / 255.0, 48.0 / 255.0);
    vec3 g2 = vec3(139.0 / 255.0, 172.0 / 255.0, 15.0 / 255.0);
    vec3 g3 = vec3(155.0 / 255.0, 188.0 / 255.0, 15.0 / 255.0);
    vec3 o = mix(g0, g1, smoothstep(0.08, 0.24, y));
    o = mix(o, g2, smoothstep(0.35, 0.52, y));
    o = mix(o, g3, smoothstep(0.66, 0.84, y));
    return o;
}

vec4 effect(vec4 vcolor, Image tex, vec2 uv, vec2 screen_coords) {
    vec2 px = 1.0 / max(u_res, vec2(1.0));
    vec2 suv = uv;
    float corner_vig = 1.0;

    // Curved CRT barrel distortion (bend = 0.045, matching Master of Darkness)
    if (u_filter > 4.5) {
        vec2 p = uv * 2.0 - 1.0;
        vec2 c = vec2(
            p.x / max(0.2, 1.0 - 0.045 * p.y * p.y),
            p.y / max(0.2, 1.0 - 0.045 * p.x * p.x)
        );
        if (abs(c.x) > 1.0 || abs(c.y) > 1.0) {
            return vec4(0.0, 0.0, 0.0, 1.0);
        }
        suv = c * 0.5 + 0.5;
        float r2 = c.x * c.x * c.y * c.y;
        corner_vig = clamp(1.0 - 0.35 * r2 - 0.06 * (c.x * c.x + c.y * c.y), 0.0, 1.0);
    }

    vec3 col = Texel(tex, suv).rgb;

    if (u_filter > 0.5 && u_filter < 1.5) {
        // Sharp smoothed: preserves crisp pixel centers while gently smoothing diagonal steps
        vec3 n1 = Texel(tex, suv + vec2( px.x,  0.0)).rgb;
        vec3 n2 = Texel(tex, suv + vec2(-px.x,  0.0)).rgb;
        vec3 n3 = Texel(tex, suv + vec2( 0.0,  px.y)).rgb;
        vec3 n4 = Texel(tex, suv + vec2( 0.0, -px.y)).rgb;
        vec3 avg = (n1 + n2 + n3 + n4) * 0.25;
        col = mix(col, avg, 0.22);
    } else if (u_filter >= 1.5 && u_filter < 2.5) {
        // Smooth: soft bilinear blur
        vec3 s1 = Texel(tex, suv + vec2( px.x,  px.y)).rgb;
        vec3 s2 = Texel(tex, suv + vec2(-px.x,  px.y)).rgb;
        vec3 s3 = Texel(tex, suv + vec2( px.x, -px.y)).rgb;
        vec3 s4 = Texel(tex, suv + vec2(-px.x, -px.y)).rgb;
        col = col * 0.44 + (s1 + s2 + s3 + s4) * 0.14;
    }

    // Apply chosen color palette BEFORE CRT mask/scanlines so phosphor glow uses palette colors
    col = apply_color_profile(col, u_color);

    if (u_filter >= 2.5 && u_filter < 3.5) {
        // Scanlines: 4-row darkening pattern matching Master of Darkness
        float k = clamp(floor(u_res.y / 240.0 + 0.5), 3.0, 6.0);
        float row = floor(mod(suv.y * u_res.y, k) * (4.0 / k));
        float dark = 1.0;
        if (row >= 2.9) {
            dark = 0.44;
        } else if (row >= 1.9) {
            dark = 0.81;
        }
        col *= dark;
    } else if (u_filter >= 3.5) {
        // CRT & Curved CRT: Gaussian scanline beam + RGB phosphor aperture grille + phosphor glow
        float k = clamp(floor(u_res.y / 240.0 + 0.5), 3.0, 6.0);
        float t = fract((suv.y * u_res.y) / k) - 0.5;
        float beam = 0.38 + 0.62 * exp(-(t * t) / (2.0 * 0.2 * 0.2));

        float sub = mod(floor(suv.x * u_res.x), 3.0);
        vec3 mask = vec3(0.78, 0.78, 0.78);
        if (sub < 0.5) {
            mask.r = 1.0;
        } else if (sub < 1.5) {
            mask.g = 1.0;
        } else {
            mask.b = 1.0;
        }

        // Soft phosphor glow (recovers brightness lost by the scanline/phosphor mask)
        vec3 g1 = apply_color_profile(Texel(tex, suv + vec2( px.x * 2.0,  0.0)).rgb, u_color);
        vec3 g2 = apply_color_profile(Texel(tex, suv + vec2(-px.x * 2.0,  0.0)).rgb, u_color);
        vec3 g3 = apply_color_profile(Texel(tex, suv + vec2( 0.0,  px.y * 2.0)).rgb, u_color);
        vec3 g4 = apply_color_profile(Texel(tex, suv + vec2( 0.0, -px.y * 2.0)).rgb, u_color);
        vec3 glow = (col * 0.4 + (g1 + g2 + g3 + g4) * 0.15);

        col = col * (beam * mask) + glow * 0.28;
        col *= corner_vig;
    }

    return vec4(clamp(col, 0.0, 1.0), 1.0) * vcolor;
}
]]

-- Runtime capture & shader state
local post_shader = nil
local shader_failed = false
local post_canvas = nil
local post_canvas_w = 0
local post_canvas_h = 0

local orig_setCanvas = nil
local orig_getCanvas = nil
local capture_active = false

local function ensure_shader()
    if post_shader or shader_failed then
        return post_shader
    end
    local ok, sh = pcall(love.graphics.newShader, POST_FX_GLSL)
    if ok and sh then
        post_shader = sh
        return post_shader
    end
    local ok3, sh3 = pcall(love.graphics.newShader, "#pragma language glsl3\n" .. POST_FX_GLSL)
    if ok3 and sh3 then
        post_shader = sh3
        return post_shader
    end
    shader_failed = true
    return nil
end

local function ensure_canvas(w, h)
    if w <= 0 or h <= 0 then return nil end
    if post_canvas and post_canvas_w == w and post_canvas_h == h then
        return post_canvas
    end
    if post_canvas then
        pcall(post_canvas.release, post_canvas)
        post_canvas = nil
    end
    local ok, c = pcall(love.graphics.newCanvas, w, h)
    if ok and c then
        post_canvas = c
        post_canvas_w = w
        post_canvas_h = h
        return post_canvas
    end
    return nil
end

local function bind_capture_canvas(canvas)
    if not orig_setCanvas or not canvas then return end
    local ok = pcall(orig_setCanvas, { canvas, stencil = true })
    if not ok then
        pcall(orig_setCanvas, canvas)
    end
end

local function install_canvas_redirect()
    if orig_setCanvas then return end
    if not love.graphics or not love.graphics.setCanvas then return end
    orig_setCanvas = love.graphics.setCanvas
    orig_getCanvas = love.graphics.getCanvas

    love.graphics.setCanvas = function(a, ...)
        if capture_active and post_canvas then
            if a == nil then
                bind_capture_canvas(post_canvas)
                return
            end
        end
        return orig_setCanvas(a, ...)
    end

    if orig_getCanvas then
        love.graphics.getCanvas = function()
            local c = orig_getCanvas()
            if capture_active and post_canvas and c == post_canvas then
                return nil
            end
            return c
        end
    end
end

-- Call right BEFORE game_draw(). Returns true if capturing to offscreen canvas.
function M.begin_capture()
    if not M.is_active() then
        return false
    end
    local sh = ensure_shader()
    if not sh then
        return false
    end
    local w, h = love.graphics.getDimensions()
    local canvas = ensure_canvas(w, h)
    if not canvas then
        return false
    end
    install_canvas_redirect()

    local filter_mode = (M.filter == "sharp") and "nearest" or "linear"
    pcall(canvas.setFilter, canvas, filter_mode, filter_mode)

    capture_active = true
    bind_capture_canvas(canvas)
    love.graphics.clear(0, 0, 0, 1)
    return true
end

-- Call right AFTER game_draw() when begin_capture() returned true.
function M.end_capture_and_present(setColor01)
    capture_active = false
    if orig_setCanvas then
        orig_setCanvas()
    else
        love.graphics.setCanvas()
    end
    if not post_canvas or not post_shader then return end

    local w, h = love.graphics.getDimensions()
    local f_info = FILTER_BY_ID[M.filter] or M.FILTERS[1]
    local c_info = COLOR_BY_ID[M.color] or M.COLORS[1]

    love.graphics.push("all")
    love.graphics.origin()
    love.graphics.setScissor()
    love.graphics.setBlendMode("alpha", "alphamultiply")
    if setColor01 then
        setColor01(1, 1, 1, 1)
    else
        love.graphics.setColor(255, 255, 255, 255)
    end
    pcall(post_shader.send, post_shader, "u_res", { w, h })
    pcall(post_shader.send, post_shader, "u_filter", f_info.idx)
    pcall(post_shader.send, post_shader, "u_color", c_info.idx)
    love.graphics.setShader(post_shader)
    love.graphics.draw(post_canvas, 0, 0)
    love.graphics.setShader()
    love.graphics.pop()
end

-- Native Options -> General integration (right below Brightness)
local function register_option_buttons()
    local gui = _G.gui
    if not gui or type(gui.register) ~= "function" then return false end

    local ui_text_color = _G.game and _G.game.UI_COLORS and _G.game.UI_COLORS.GENERIC_TEXT_COLOR or nil

    -- Filter selection button (native dropdown combobox + gamepad dpleft/dpright/a cycling)
    local filter_cls = {}
    filter_cls.hoverText = {
        {
            font = "pixellari18",
            text = i18n.t("IV_OPTION_FILTER_DESC"),
            textColor = ui_text_color,
            wrapWidth = 300,
        }
    }

    function filter_cls:init()
        if _G.fonts and type(_G.fonts.get) == "function" then
            pcall(self.setFont, self, _G.fonts.get("pixellari22"))
        end
        M.active_filter_buttons[self] = true
        self:updateText()
    end

    function filter_cls:updateText()
        pcall(self.setText, self, M.get_filter_label())
    end

    function filter_cls:optionCallback()
        if self.presetID then
            M.set_filter(self.presetID)
        end
        if self.button and self.button.updateText then
            self.button:updateText()
        end
    end

    function filter_cls:fillInteractionComboBox(combo)
        local fnt = _G.fonts and _G.fonts.get and _G.fonts.get("pixellari20")
        for _, item in ipairs(M.FILTERS) do
            local opt = combo:addOption(0, 0, self.rawW, 20, i18n.t(item.key, item.fallback), fnt, filter_cls.optionCallback)
            if opt then
                opt.presetID = item.id
                opt.button = self
            end
        end
    end

    function filter_cls:onClick()
        local ic = _G.interactionController
        if ic and type(ic.attemptHide) == "function" and type(ic.startInteraction) == "function" then
            if ic:attemptHide(self) then return end
            local x, y = self:getPos(true)
            ic:startInteraction(self, x, y + (self.h or 0))
            return
        end
        M.cycle_filter(1)
        self:updateText()
    end

    function filter_cls:onJoyClick(key, joyKey)
        if joyKey == "dpleft" then
            M.cycle_filter(-1)
        else
            M.cycle_filter(1)
        end
        self:updateText()
    end

    local ok_f = pcall(gui.register, "IvFilterSelectionButton", filter_cls, "Button")

    -- Color profile selection button (native dropdown combobox + gamepad dpleft/dpright/a cycling)
    local color_cls = {}
    color_cls.hoverText = {
        {
            font = "pixellari18",
            text = i18n.t("IV_OPTION_COLORS_DESC"),
            textColor = ui_text_color,
            wrapWidth = 300,
        }
    }

    function color_cls:init()
        if _G.fonts and type(_G.fonts.get) == "function" then
            pcall(self.setFont, self, _G.fonts.get("pixellari22"))
        end
        M.active_color_buttons[self] = true
        self:updateText()
    end

    function color_cls:updateText()
        pcall(self.setText, self, M.get_color_label())
    end

    function color_cls:optionCallback()
        if self.presetID then
            M.set_color(self.presetID)
        end
        if self.button and self.button.updateText then
            self.button:updateText()
        end
    end

    function color_cls:fillInteractionComboBox(combo)
        local fnt = _G.fonts and _G.fonts.get and _G.fonts.get("pixellari20")
        for _, item in ipairs(M.COLORS) do
            local opt = combo:addOption(0, 0, self.rawW, 20, i18n.t(item.key, item.fallback), fnt, color_cls.optionCallback)
            if opt then
                opt.presetID = item.id
                opt.button = self
            end
        end
    end

    function color_cls:onClick()
        local ic = _G.interactionController
        if ic and type(ic.attemptHide) == "function" and type(ic.startInteraction) == "function" then
            if ic:attemptHide(self) then return end
            local x, y = self:getPos(true)
            ic:startInteraction(self, x, y + (self.h or 0))
            return
        end
        M.cycle_color(1)
        self:updateText()
    end

    function color_cls:onJoyClick(key, joyKey)
        if joyKey == "dpleft" then
            M.cycle_color(-1)
        else
            M.cycle_color(1)
        end
        self:updateText()
    end

    local ok_c = pcall(gui.register, "IvColorSelectionButton", color_cls, "Button")
    return ok_f and ok_c
end

function M.install()
    if M.installed then return end
    local gui = _G.gui
    local mm = _G.mainMenu
    if not gui or not mm or type(gui.create) ~= "function" or type(mm.addOptionCombo) ~= "function" then
        return
    end
    if not register_option_buttons() then
        return
    end

    -- Tag BrightnessSlider instances when created
    local orig_create = gui.create
    gui.create = function(className, ...)
        local elem = orig_create(className, ...)
        if elem and className == "BrightnessSlider" then
            elem._iv_is_brightness_slider = true
        end
        return elem
    end

    -- Insert Filter and Colors right after Brightness inside Options -> General
    local orig_addOptionCombo = mm.addOptionCombo
    mm.addOptionCombo = function(self, labelText, element, panel, ...)
        local res = orig_addOptionCombo(self, labelText, element, panel, ...)
        if type(element) == "table" and element._iv_is_brightness_slider and panel then
            element._iv_is_brightness_slider = nil
            pcall(function()
                local opt_w = self.optionWidth or 220
                local ctrl_h = self.controlHeight or 25
                local fnt = _G.fonts and _G.fonts.get and _G.fonts.get("pixellari22")

                local filter_btn = gui.create("IvFilterSelectionButton")
                if filter_btn then
                    filter_btn:setSize(opt_w, ctrl_h)
                    if fnt then pcall(filter_btn.setFont, filter_btn, fnt) end
                    if filter_btn.setDepth then pcall(filter_btn.setDepth, filter_btn, 1000) end
                    orig_addOptionCombo(self, i18n.t("IV_OPTION_FILTER", "Filter"), filter_btn, panel)
                end

                local color_btn = gui.create("IvColorSelectionButton")
                if color_btn then
                    color_btn:setSize(opt_w, ctrl_h)
                    if fnt then pcall(color_btn.setFont, color_btn, fnt) end
                    if color_btn.setDepth then pcall(color_btn.setDepth, color_btn, 1000) end
                    orig_addOptionCombo(self, i18n.t("IV_OPTION_COLORS", "Colors"), color_btn, panel)
                end
            end)
        end
        return res
    end

    M.installed = true
end

return M
