-- Full multi-language localization for all Android-port in-game UI options.
-- Covers all 8 languages supported by Intravenous:
--   en (English), spa (Español), ru (Русский), ptbr (Português - Brasil),
--   ger (Deutsch), tr (Türkçe), cn (简体中文), kr (한국어).

local M = {}

local STRINGS = {
    -- Credits
    IV_CREDITS_ANDROID_PORT = {
        en   = "Android port",
        spa  = "Port para Android",
        ru   = "Порт на Android",
        ptbr = "Port para Android",
        ger  = "Android-Port",
        tr   = "Android portu",
        cn   = "Android 移植",
        kr   = "Android 포트",
    },

    -- Aim Assist (Options -> Gamepad)
    IV_OPTION_AIM_ASSIST = {
        en   = "Aim assist",
        spa  = "Asistente de apuntado",
        ru   = "Помощь в прицеливании",
        ptbr = "Assistência de mira",
        ger  = "Zielhilfe",
        tr   = "Nişan yardımı",
        cn   = "瞄准辅助",
        kr   = "조준 지원",
    },
    IV_AIM_ASSIST_OFF = {
        en   = "Off",
        spa  = "Desactivado",
        ru   = "Выкл.",
        ptbr = "Desativado",
        ger  = "Aus",
        tr   = "Kapalı",
        cn   = "关闭",
        kr   = "꺼짐",
    },
    IV_AIM_ASSIST_SOFT = {
        en   = "Soft",
        spa  = "Suave",
        ru   = "Мягкая",
        ptbr = "Suave",
        ger  = "Sanft",
        tr   = "Hafif",
        cn   = "柔和",
        kr   = "약함",
    },
    IV_AIM_ASSIST_LOCK = {
        en   = "Auto-Aim",
        spa  = "Auto-Apuntado",
        ru   = "Автоприцел",
        ptbr = "Mira automática",
        ger  = "Auto-Zielen",
        tr   = "Otomatik nişan",
        cn   = "自动瞄准",
        kr   = "자동 조준",
    },
    IV_AIM_ASSIST_DESC = {
        en   = "Assists aiming toward visible enemies in line of sight (never through walls). Modes: Off / Soft / Auto-Aim. Can also be toggled with L3+R3.",
        spa  = "Asistente de apuntado hacia enemigos visibles en línea de visión (sin atravesar paredes). Modos: Desactivado / Suave / Auto-Apuntado. También conmutable con L3+R3.",
        ru   = "Помогает наводиться на видимых врагов в прямой видимости (не сквозь стены). Режимы: Выкл. / Мягкая / Автоприцел. Также переключается нажатием L3+R3.",
        ptbr = "Ajuda a mirar em inimigos visíveis na linha de visão (sem atravessar paredes). Modos: Desativado / Suave / Mira automática. Também alternável com L3+R3.",
        ger  = "Unterstützt das Zielen auf sichtbare Gegner in Sichtlinie (niemals durch Wände). Modi: Aus / Sanft / Auto-Zielen. Auch mit L3+R3 umschaltbar.",
        tr   = "Görüş hattındaki görünür düşmanlara nişan almaya yardımcı olur (duvarların arkasından çalışmaz). Modlar: Kapalı / Hafif / Otomatik nişan. L3+R3 ile de değiştirilebilir.",
        cn   = "辅助瞄准视野内可见的敌人（不会穿墙）。模式：关闭 / 柔和 / 自动瞄准。也可通过 L3+R3 切换。",
        kr   = "시야 내 보이는 적을 향해 조준을 지원합니다(벽 너머에는 작동하지 않음). 모드: 꺼짐 / 약함 / 자동 조준. L3+R3로도 전환할 수 있습니다.",
    },

    -- Cheats (Main Menu -> Cheats)
    IV_MENU_CHEATS = {
        en   = "Cheats",
        spa  = "Trucos",
        ru   = "Читы",
        ptbr = "Trapaças",
        ger  = "Cheats",
        tr   = "Hileler",
        cn   = "作弊",
        kr   = "치트",
    },
    IV_CHEAT_INVULNERABLE = {
        en   = "Invulnerable",
        spa  = "Invulnerable",
        ru   = "Неуязвимость",
        ptbr = "Invulnerável",
        ger  = "Unverwundbar",
        tr   = "Ölümsüzlük",
        cn   = "无敌",
        kr   = "무적",
    },
    IV_CHEAT_INVULNERABLE_DESC = {
        en   = "Prevents the player from taking any damage or dying.",
        spa  = "Evita que el jugador reciba daño o muera.",
        ru   = "Игрок не получает урон и не может погибнуть.",
        ptbr = "Impede que o jogador receba dano ou morra.",
        ger  = "Verhindert, dass der Spieler Schaden nimmt oder stirbt.",
        tr   = "Oyuncunun hasar almasını ve ölmesini engeller.",
        cn   = "防止玩家受到任何伤害或死亡。",
        kr   = "플레이어가 피해를 입거나 사망하지 않도록 합니다.",
    },
    IV_CHEAT_INFINITE_AMMO = {
        en   = "Infinite ammo",
        spa  = "Munición infinita",
        ru   = "Бесконечные патроны",
        ptbr = "Munição infinita",
        ger  = "Unendliche Munition",
        tr   = "Sınırsız cephane",
        cn   = "无限弹药",
        kr   = "무한 탄약",
    },
    IV_CHEAT_INFINITE_AMMO_DESC = {
        en   = "Keeps your weapons, magazines, gadgets and throwables stocked without running out.",
        spa  = "Mantiene tus armas, cargadores, dispositivos y arrojadizos siempre con munición.",
        ru   = "Оружие, магазины, гаджеты и метательные предметы не расходуют боезапас.",
        ptbr = "Mantém armas, carregadores, equipamentos e arremessáveis sempre com munição.",
        ger  = "Hält Waffen, Magazine, Gadgets und Wurfgegenstände dauerhaft gefüllt.",
        tr   = "Silahlar, şarjörler, cihazlar ve fırlatılabilir eşyalar hiç tükenmez.",
        cn   = "保持武器、弹匣、装备和投掷物弹药永远充足。",
        kr   = "무기, 탄창, 장비 및 투척물의 탄약이 소모되지 않습니다.",
    },
    IV_CHEAT_UNLOCK_WEAPONS = {
        en   = "Unlock weapons",
        spa  = "Desbloquear armas",
        ru   = "Открыть оружие",
        ptbr = "Desbloquear armas",
        ger  = "Waffen freischalten",
        tr   = "Silahları aç",
        cn   = "解锁全部武器",
        kr   = "무기 잠금 해제",
    },
    IV_CHEAT_UNLOCK_WEAPONS_DESC = {
        en   = "Makes all weapons available in the loadout selection menu.",
        spa  = "Hace disponibles todas las armas en el menú de equipamiento.",
        ru   = "Открывает всё оружие в меню выбора снаряжения.",
        ptbr = "Disponibiliza todas as armas no menu de equipamento.",
        ger  = "Macht alle Waffen im Ausrüstungsmenü verfügbar.",
        tr   = "Teçhizat seçim menüsünde tüm silahları erişilebilir yapar.",
        cn   = "在装备选择菜单中解锁所有武器。",
        kr   = "장비 선택 메뉴에서 모든 무기를 사용할 수 있게 합니다.",
    },
    IV_CHEAT_UNLOCK_LEVELS = {
        en   = "Unlock levels",
        spa  = "Desbloquear niveles",
        ru   = "Открыть уровни",
        ptbr = "Desbloquear níveis",
        ger  = "Level freischalten",
        tr   = "Bölümleri aç",
        cn   = "解锁全部关卡",
        kr   = "레벨 잠금 해제",
    },
    IV_CHEAT_UNLOCK_LEVELS_DESC = {
        en   = "Unlocks all campaign levels in the level selection screen.",
        spa  = "Desbloquea todos los niveles de la campaña en la selección de nivel.",
        ru   = "Открывает все уровни кампании на экране выбора уровня.",
        ptbr = "Desbloqueia todos os níveis da campanha na seleção de níveis.",
        ger  = "Schaltet alle Kampagnen-Level in der Levelauswahl frei.",
        tr   = "Bölüm seçim ekranında tüm hikaye bölümlerini açar.",
        cn   = "在关卡选择界面解锁所有战役关卡。",
        kr   = "레벨 선택 화면에서 모든 캠페인 레벨을 잠금 해제합니다.",
    },

    -- Video Filter & Colors (Options -> General, below Brightness)
    IV_OPTION_FILTER = {
        en   = "Filter",
        spa  = "Filtro",
        ru   = "Фильтр",
        ptbr = "Filtro",
        ger  = "Filter",
        tr   = "Filtre",
        cn   = "滤镜",
        kr   = "필터",
    },
    IV_OPTION_FILTER_DESC = {
        en   = "Selects the screen post-processing filter (Sharp, Smooth, Scanlines, CRT, Curved CRT).",
        spa  = "Selecciona el filtro de imagen en pantalla (Nítido, Suave, Scanlines, CRT, CRT curvo).",
        ru   = "Выбирает фильтр постобработки экрана (Чёткий, Мягкий, Сканлайны, ЭЛТ, Изогнутый ЭЛТ).",
        ptbr = "Seleciona o filtro de pós-processamento da tela (Nítido, Suave, Scanlines, CRT, CRT curvo).",
        ger  = "Wählt den Bildfilter (Scharf, Weich, Scanlines, CRT, Gewölbter CRT).",
        tr   = "Ekran görüntü filtresini seçer (Keskin, Yumuşak, Tarama çizgileri, CRT, Kavisli CRT).",
        cn   = "选择屏幕画面滤镜（锐利、平滑、扫描线、CRT、曲面 CRT）。",
        kr   = "화면 후처리 필터를 선택합니다(선명하게, 부드럽게, 스캔라인, CRT, 곡면 CRT).",
    },
    IV_FILTER_SHARP = {
        en   = "Sharp",
        spa  = "Nítido",
        ru   = "Чёткий",
        ptbr = "Nítido",
        ger  = "Scharf",
        tr   = "Keskin",
        cn   = "锐利",
        kr   = "선명하게",
    },
    IV_FILTER_SHARP_SMOOTH = {
        en   = "Sharp smoothed",
        spa  = "Nítido suavizado",
        ru   = "Чёткий сглаженный",
        ptbr = "Nítido suavizado",
        ger  = "Scharf geglättet",
        tr   = "Yumuşatılmış keskin",
        cn   = "锐利平滑",
        kr   = "선명하게(부드러움)",
    },
    IV_FILTER_SMOOTH = {
        en   = "Smooth",
        spa  = "Suave",
        ru   = "Мягкий",
        ptbr = "Suave",
        ger  = "Weich",
        tr   = "Yumuşak",
        cn   = "平滑",
        kr   = "부드럽게",
    },
    IV_FILTER_SCANLINES = {
        en   = "Scanlines",
        spa  = "Scanlines",
        ru   = "Сканлайны",
        ptbr = "Scanlines",
        ger  = "Scanlines",
        tr   = "Tarama çizgileri",
        cn   = "扫描线",
        kr   = "스캔라인",
    },
    IV_FILTER_CRT = {
        en   = "CRT",
        spa  = "CRT",
        ru   = "ЭЛТ",
        ptbr = "CRT",
        ger  = "CRT",
        tr   = "CRT",
        cn   = "CRT",
        kr   = "CRT",
    },
    IV_FILTER_CRT_CURVED = {
        en   = "Curved CRT",
        spa  = "CRT curvo",
        ru   = "Изогнутый ЭЛТ",
        ptbr = "CRT curvo",
        ger  = "Gewölbter CRT",
        tr   = "Kavisli CRT",
        cn   = "曲面 CRT",
        kr   = "곡면 CRT",
    },

    IV_OPTION_COLORS = {
        en   = "Colors",
        spa  = "Colores",
        ru   = "Цвета",
        ptbr = "Cores",
        ger  = "Farben",
        tr   = "Renkler",
        cn   = "色彩",
        kr   = "색상",
    },
    IV_OPTION_COLORS_DESC = {
        en   = "Selects the screen color profile (Original, Old TV, Vivid, Night, Sepia, Green screen).",
        spa  = "Selecciona el perfil de color en pantalla (Original, Tele antigua, Vivos, Nocturna, Sepia, Pantalla verde).",
        ru   = "Выбирает цветовой профиль экрана (Оригинал, Старый ТВ, Насыщенные, Ночь, Сепия, Зелёный экран).",
        ptbr = "Seleciona o perfil de cores da tela (Original, TV antiga, Vivas, Noturna, Sépia, Tela verde).",
        ger  = "Wählt das Farbprofil (Original, Alter Fernseher, Lebendig, Nacht, Sepia, Grünbildschirm).",
        tr   = "Ekran renk profilini seçer (Orijinal, Eski TV, Canlı, Gece, Sepya, Yeşil ekran).",
        cn   = "选择屏幕色彩风格（原始、老电视、鲜艳、夜景、复古棕、绿色屏幕）。",
        kr   = "화면 색상 프로필을 선택합니다(원본, 구형 TV, 선명한 색, 야간, 세피아, 녹색 화면).",
    },
    IV_COLOR_ORIGINAL = {
        en   = "Original",
        spa  = "Original",
        ru   = "Оригинал",
        ptbr = "Original",
        ger  = "Original",
        tr   = "Orijinal",
        cn   = "原始",
        kr   = "원본",
    },
    IV_COLOR_TV = {
        en   = "Old TV",
        spa  = "Tele antigua",
        ru   = "Старый ТВ",
        ptbr = "TV antiga",
        ger  = "Alter Fernseher",
        tr   = "Eski TV",
        cn   = "老电视",
        kr   = "구형 TV",
    },
    IV_COLOR_VIVID = {
        en   = "Vivid",
        spa  = "Vivos",
        ru   = "Насыщенные",
        ptbr = "Vivas",
        ger  = "Lebendig",
        tr   = "Canlı",
        cn   = "鲜艳",
        kr   = "선명한 색",
    },
    IV_COLOR_NIGHT = {
        en   = "Night",
        spa  = "Nocturna",
        ru   = "Ночь",
        ptbr = "Noturna",
        ger  = "Nacht",
        tr   = "Gece",
        cn   = "夜景",
        kr   = "야간",
    },
    IV_COLOR_SEPIA = {
        en   = "Sepia",
        spa  = "Sepia",
        ru   = "Сепия",
        ptbr = "Sépia",
        ger  = "Sepia",
        tr   = "Sepya",
        cn   = "复古棕",
        kr   = "세피아",
    },
    IV_COLOR_GREEN = {
        en   = "Green screen",
        spa  = "Pantalla verde",
        ru   = "Зелёный экран",
        ptbr = "Tela verde",
        ger  = "Grünbildschirm",
        tr   = "Yeşil ekran",
        cn   = "绿色屏幕",
        kr   = "녹색 화면",
    },
}

function M.get_lang()
    local tr = _G.translation
    local lang = tr and (tr.currentLanguage or tr.desiredLanguage)
    if type(lang) == "string" and lang ~= "" then
        return lang
    end
    return "en"
end

function M.t(key, fallback)
    local entry = STRINGS[key]
    if not entry then
        return fallback or key
    end
    local lang = M.get_lang()
    return entry[lang] or entry.en or fallback or key
end

-- Injects all keys into Intravenous's native translation table so _T(key, fallback)
-- resolves them automatically across every supported language.
function M.install_into_game()
    local tr = _G.translation
    if not tr or type(tr.defaultTexts) ~= "table" then
        return
    end
    for key, langs in pairs(STRINGS) do
        for lang, text in pairs(langs) do
            if type(tr.defaultTexts[lang]) == "table" then
                tr.defaultTexts[lang][key] = text
            end
        end
    end
end

return M
