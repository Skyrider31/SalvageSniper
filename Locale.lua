local addonName, NS = ...

local Locale = {}
NS.Locale = Locale

-- Auto-detect client language on first load (FR for frFR, EN for all other clients)
local defaultLang = (GetLocale and GetLocale() == "frFR") and "FR" or "EN"
local activeLang = defaultLang

function Locale:GetDefaultLanguage()
    return defaultLang
end

function Locale:GetLanguage()
    return activeLang
end

function Locale:IsFR()
    return activeLang == "FR"
end

function Locale:SetLanguage(lang)
    if lang == "FR" or lang == "fr" or lang == "frFR" then
        activeLang = "FR"
    elseif lang == "EN" or lang == "en" or lang == "enUS" or lang == "enGB" then
        activeLang = "EN"
    end
    return activeLang
end

--- Returns French or English text according to the currently selected addon language.
function NS.Tr(fr, en)
    if activeLang == "FR" then
        return fr
    end
    return en or fr
end

--- Formats a localized string with string.format.
function NS.TrF(fr, en, ...)
    local fmt = (activeLang == "FR") and fr or (en or fr)
    return string.format(fmt, ...)
end
