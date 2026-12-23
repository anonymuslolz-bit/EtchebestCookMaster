local ADDON = ...
local DB
local frame
local rows = {}
local state = { list = {}, oven = nil, launcher = nil }
local Refresh -- déclaré plus bas
local Hooks = {}  -- fonctions définies plus bas (liste de courses...), appelées depuis l'onglet Options
local function AHCut() return ((DB and DB.ahCut) or 5) / 100 end

---------------------------------------------------------------------
-- Réglages par défaut
---------------------------------------------------------------------
local DEFAULTS = {
    source = "Auctionator", -- "TSM" ou "Auctionator" (Auctionator par défaut)
    tsmSource = "DBMarket",   -- ancien réglage (repris dans tsmBuy / tsmSell)
    tsmBuy = "DBMarket",      -- prix TSM des composants
    tsmSell = "DBMarket",     -- prix TSM de vente
    useVendor = true,         -- comparer avec les prix marchands (PNJ)
    ahCut = 5,                -- commission de l'HV, en %
    sellAdjust = 0,           -- marge de sécurité sur le prix de vente, en %
    useStations = true,       -- compter les postes de travail
    minProfit = 0,            -- profit minimum, en or
    minRoi = 0,               -- ROI minimum, en %
    hideLoss = false,         -- masquer les recettes à perte
    hideMissing = false,      -- masquer les recettes dont un prix manque
    onlyCraftable = false,    -- seulement ce que mes sacs permettent de fabriquer
    sortBy = "auto",          -- "auto" | nom d'une colonne (name, cost, sell, sellProc, profit, profitProc, roi)
    showShop = true,          -- afficher la liste de courses
    shopOwned = true,         -- retirer de la liste ce que je possède déjà
    shopBank = true,          -- ... en comptant la banque
    scale = 100,              -- échelle de la fenêtre, en %
    opacity = 97,             -- opacité du fond, en %
    tab = "list",             -- onglet ouvert : "list" | "journal" | "options"
    animations = true,        -- animations au survol
    minimapHide = false,      -- bouton de la minimap
    minimapAngle = 3.93,      -- position du bouton sur le pourtour de la minimap (radians)
    dockTrade = "in",         -- onglet dans la fenêtre du métier : "in" (barre du haut) | "above" (au-dessus)
    dockAH = "in",            -- onglet sur l'hôtel des ventes : "in" | "above"
    rainbow = false,          -- thème arc-en-ciel (couleurs qui défilent)
    colW = {},                -- largeurs personnalisées des colonnes
    theme = "fojji",       -- thème de couleurs (voir THEMES)
    sortDesc = true,          -- sens du tri
    logMargin = 10,           -- marge conseillée au-dessus du seuil de rentabilité, en %
    logBuy = "hv",            -- détection des achats : "hv" (au clic) | "mail" (facture) | "off"
    logAll = false,           -- journaliser tous les achats (sinon seulement les composants)
    logCrafts = true,         -- enregistrer les crafts
    journal = {},             -- achats, crafts, stock et coûts réels
    cordon = true,         -- afficher / utiliser le proc Cordon bleu
    cordonChance = 0.5,    -- 50 % à 5/5  => x1,5
    procMode = "auto",      -- "auto" (cuisine seulement) | "on" | "off"
    crafts = 1,            -- nombre de crafts à calculer
    showUnlearned = false, -- inclure les recettes non apprises
    minSold = 0,           -- taux de vente minimum (vendus/jour, source TSM)
    stations = {},         -- réglages par poste : { ["four en fer"] = { price = cuivre, off = true } }
    ovenPrice = nil,       -- prix du four forcé à la main (cuivre)
    vendor = {},           -- prix PNJ saisis à la main
    shopping = {},         -- liste de courses : { {recipeID, name, crafts, reagents} }
    deQ2 = true,           -- désenchantement : objets verts
    deQ3 = true,           -- ... bleus
    deQ4 = false,          -- ... épiques
    deOnly = false,        -- ... seulement ceux à désenchanter
    deMinSold = 1,         -- ventes par jour minimum (TSM, région) pour compter l'HV
    deMargin = 20,         -- achat pour dez : marge minimum, en %
    deMaxPrice = 5,        -- ... prix maximum par objet, en or
    deBudget = 20,         -- ... budget d'une session, en or
    deBuys = {},           -- ... achats confirmés (servira au bilan)
    deIgnore = {},         -- objets ignorés : { [itemID] = lien }
    vendorSeen = {},       -- prix PNJ appris en visitant les marchands
}

-- Postes de travail connus de Forever (objets que l'on pose). Les autres sont détectés tout seuls :
-- un prérequis de recette qui porte le nom d'une recette fabricable du même métier.
local KNOWN_STATIONS = {
    { "four en fer", "fourneau de fer", "iron oven" },                                            -- 1 cuisine
    { "forge arcanique", "arcane forge" },                                                        -- 2 enchantement
    { "laboratoire d'alchimie", "laboratoire alchimique", "alchemy laboratory", "alchemy lab" },  -- 3 alchimie
    { "forge de maître", "forge de maitre", "master forge" },                                     -- 4 forge
    { "enclume", "anvil" },                                                                       -- 5 forge (existe déjà en ville)
    { "fermenteur", "fermenter" },                                                                -- 6 alchimie
}
local STATION_OFF_BY_DEFAULT = { [5] = true }  -- les enclumes de ville sont gratuites

local function StationGroup(name, exact)
    if type(name) ~= "string" then return nil end
    local l = name:lower()
    for gi, g in ipairs(KNOWN_STATIONS) do
        for _, n in ipairs(g) do
            if l == n or (not exact and l:find(n, 1, true)) then return gi end
        end
    end
end

local function IsOvenName(name) return StationGroup(name) == 1 end

---------------------------------------------------------------------
-- Prix
---------------------------------------------------------------------
local function HasTSM() return TSM_API ~= nil and TSM_API.GetCustomPriceValue ~= nil end
local function HasAuc() return Auctionator ~= nil and Auctionator.API ~= nil and Auctionator.API.v1 ~= nil end
local function NormalizeSource()
    local t, a = HasTSM(), HasAuc()
    if DB.source == "TSM" and not t and a then DB.source = "Auctionator"
    elseif DB.source ~= "TSM" and not a and t then DB.source = "TSM" end
end
-- role = "sell" : prix de vente de l'objet fabriqué ; sinon prix d'achat (composants, postes)
local function GetAHPrice(itemID, role)
    if DB.source == "TSM" then
        if TSM_API and TSM_API.GetCustomPriceValue then
            local src = (role == "sell") and (DB.tsmSell or "DBMarket") or (DB.tsmBuy or "DBMarket")
            local ok, v = pcall(TSM_API.GetCustomPriceValue, src, "i:" .. itemID)
            if ok then return v end
        end
    else
        local A = Auctionator and Auctionator.API and Auctionator.API.v1
        if A and A.GetAuctionPriceByItemID then
            local ok, v = pcall(A.GetAuctionPriceByItemID, ADDON, itemID)
            if ok then return v end
        end
    end
end

-- Prix d'achat chez un marchand : saisi à la main > appris chez un marchand > TSM (VendorBuy)
local function GetVendorPrice(itemID)
    if DB.useVendor == false then return nil end
    if DB.vendor[itemID] then return DB.vendor[itemID] end
    if DB.vendorSeen[itemID] then return DB.vendorSeen[itemID] end
    if TSM_API and TSM_API.GetCustomPriceValue then
        local ok, v = pcall(TSM_API.GetCustomPriceValue, "VendorBuy", "i:" .. itemID)
        if ok and type(v) == "number" and v > 0 then return v end
    end
end

-- Renvoie : prix retenu (le plus bas), source ("HV" ou "Marchand"), prix HV, prix marchand
local function GetReagentPrice(itemID)
    local ah = GetAHPrice(itemID)
    local vendor = GetVendorPrice(itemID)
    if ah and vendor then
        if vendor <= ah then return vendor, "Marchand", ah, vendor end
        return ah, "HV", ah, vendor
    end
    if vendor then return vendor, "Marchand", ah, vendor end
    if ah then return ah, "HV", ah, vendor end
end

local function ItemName(id)
    local n
    if C_Item and C_Item.GetItemNameByID then n = C_Item.GetItemNameByID(id) end
    if not n and C_Item and C_Item.GetItemInfo then n = C_Item.GetItemInfo(id) end
    if not n and C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
    return n or ("objet " .. id)
end

-- Quantité possédée (sacs, et banque si l'option est active)
local function Owned(id)
    return (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id, DB.shopBank ~= false)) or 0
end

-- Taux de vente (moyenne quotidienne vendue, région) : toujours lu dans TSM
local function GetSoldPerDay(itemID)
    if TSM_API and TSM_API.GetCustomPriceValue then
        local ok, v = pcall(TSM_API.GetCustomPriceValue, "DBRegionSoldPerDay", "i:" .. itemID)
        if ok then return v end
    end
end

---------------------------------------------------------------------
-- Analyse des recettes
---------------------------------------------------------------------
local function ReagentCost(sch)
    local cost, missing, list = 0, false, {}
    for _, slot in ipairs(sch.reagentSlotSchematics or {}) do
        local r = slot.reagents and slot.reagents[1]
        if r and r.itemID then
            local qty = slot.quantityRequired or 1
            local p, src, ah, vendor = GetReagentPrice(r.itemID)
            if p then cost = cost + p * qty else missing = true end
            list[#list + 1] = {
                itemID = r.itemID, qty = qty, unit = p, total = p and p * qty,
                src = src, ah = ah, vendor = vendor,
            }
        end
    end
    return cost, missing, list
end

-- Noms des prérequis d'une recette (poste de travail, outil...)
local function RequirementNames(recipeID)
    local out = {}
    if not (C_TradeSkillUI and C_TradeSkillUI.GetRecipeRequirements) then return out end
    local ok, reqs = pcall(C_TradeSkillUI.GetRecipeRequirements, recipeID)
    if not ok or type(reqs) ~= "table" then return out end
    for _, r in ipairs(reqs) do
        local n = type(r) == "table" and r.name or r
        if type(n) == "string" and n ~= "" then out[#out + 1] = n end
    end
    return out
end

-- Repère les postes de travail du métier ouvert.
local function ScanStations(ids)
    local byName, byGroup = {}, {}
    for _, id in ipairs(ids) do
        local info = C_TradeSkillUI.GetRecipeInfo(id)
        if info and info.name then
            byName[info.name:lower()] = id
            local g = StationGroup(info.name, true)
            if g and not byGroup[g] then byGroup[g] = id end
        end
    end
    local stations, perRecipe = {}, {}
    for _, id in ipairs(ids) do
        for _, rn in ipairs(RequirementNames(id)) do
            local g = StationGroup(rn)
            local rid = byName[rn:lower()] or (g and byGroup[g]) or nil
            if (rid and rid ~= id) or (not rid and g) then
                local info = rid and C_TradeSkillUI.GetRecipeInfo(rid)
                local name = (info and info.name) or rn
                local key = name:lower()
                if not stations[key] then
                    stations[key] = { key = key, name = name, recipeID = rid,
                        group = StationGroup(name, true) or g }
                end
                perRecipe[id] = perRecipe[id] or {}
                perRecipe[id][#perRecipe[id] + 1] = key
            end
        end
    end
    return stations, perRecipe
end

local function StationOverride(st)
    local o = DB.stations[st.key]
    if o then return o end
    if DB.ovenPrice and st.group == 1 then return { price = DB.ovenPrice } end
end

local function StationOff(st)
    local o = DB.stations[st.key]
    if o and o.off ~= nil then return o.off end
    if not st.group then return true end   -- outil inconnu (ex. bâtonnet runique) : ignoré par défaut
    return STATION_OFF_BY_DEFAULT[st.group] or false
end

-- Prix d'un poste : prix saisi, sinon le moins cher entre la fabrication et l'HV
local function StationPrice(st)
    local o = StationOverride(st)
    if o and o.price then return o.price, "manuel" end
    if st.recipeID then
        local sch = C_TradeSkillUI.GetRecipeSchematic(st.recipeID, false)
        if sch then
            local craft, missing = ReagentCost(sch)
            if missing then craft = nil end
            local ah = sch.outputItemID and GetAHPrice(sch.outputItemID) or nil
            if craft and ah then return math.min(craft, ah), (craft <= ah) and "fabrication" or "HV" end
            if craft then return craft, "fabrication" end
            if ah then return ah, "HV" end
        end
    end
end

---------------------------------------------------------------------
-- Détection du métier ouvert (le proc Cordon bleu et le four = cuisine seulement)
---------------------------------------------------------------------
local COOKING_WORDS = { "cuisine", "cooking", "kochkunst", "cocina", "culinaria", "cucina" }

local function DetectProfession(ids)
    local name
    if C_TradeSkillUI then
        if C_TradeSkillUI.GetBaseProfessionInfo then
            local ok, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
            if ok and type(info) == "table" then
                name = info.professionName or info.parentProfessionName
                local pid = info.professionID or info.skillLineID
                if name and name ~= "" and pid and DB then
                    DB.profSeen = DB.profSeen or {}
                    DB.profSeen[name] = pid
                end
            end
        end
        if (not name or name == "") and C_TradeSkillUI.GetTradeSkillLine then
            local ok, _, n = pcall(C_TradeSkillUI.GetTradeSkillLine)
            if ok and type(n) == "string" and n ~= "" then name = n end
        end
    end
    if (not name or name == "") and GetTradeSkillLine then
        local ok, n = pcall(GetTradeSkillLine)
        if ok and type(n) == "string" and n ~= "" and n ~= "UNKNOWN" then name = n end
    end
    if name == "" then name = nil end

    local cooking = false
    if name then
        local l = name:lower()
        for _, w in ipairs(COOKING_WORDS) do
            if l:find(w, 1, true) then cooking = true; break end
        end
    else
        -- nom introuvable : le four en fer n'existe qu'en cuisine
        for _, id in ipairs(ids or {}) do
            local info = C_TradeSkillUI.GetRecipeInfo(id)
            if info and IsOvenName(info.name) then cooking = true; break end
        end
    end
    if DB.procMode == "on" then cooking = true elseif DB.procMode == "off" then cooking = false end
    return name, cooking
end

---------------------------------------------------------------------
-- Débogage : journal interne et rapport à copier-coller
---------------------------------------------------------------------
local LOG, LOG_MAX = {}, 250
local function Log(msg)
    LOG[#LOG + 1] = date("%H:%M:%S") .. "  " .. tostring(msg)
    if #LOG > LOG_MAX then table.remove(LOG, 1) end
    if DB and DB.debug then print("|cff9aa3bbECM|r " .. tostring(msg)) end
end
Hooks.Log = Log
-- Capture des erreurs Lua qui viennent de cet addon (sans gêner les autres gestionnaires d'erreurs)
pcall(function()
    if seterrorhandler and geterrorhandler then
        local old = geterrorhandler()
        seterrorhandler(function(msg)
            if tostring(msg):find("EtchebestCookMaster", 1, true) then
                Log("ERREUR LUA : " .. tostring(msg) .. (debugstack and ("\n" .. debugstack(2, 8, 0)) or ""))
            end
            if old then return old(msg) end
        end)
    end
end)

Hooks.BuildReport = function()
    local L = {}
    local function A(k, v) L[#L + 1] = k .. " : " .. tostring(v) end
    local meta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    L[#L + 1] = "=== Etchebest CookMaster : rapport de débogage ==="
    A("Version addon", meta and meta(ADDON, "Version") or "?")
    local ver, build, bdate, toc = "?", "?", "?", "?"
    if GetBuildInfo then ver, build, bdate, toc = GetBuildInfo() end
    A("Client", tostring(ver) .. " build " .. tostring(build) .. " (" .. tostring(bdate) .. ") interface " .. tostring(toc))
    A("Langue", GetLocale and GetLocale() or "?")
    A("Thème", tostring(DB.theme) .. " / accent=" .. (type(DB.accent) == "table" and "oui" or "non") .. " / préréglage=" .. tostring(DB.accentPreset)
        .. " / arc-en-ciel=" .. tostring(DB.rainbow))
    A("Rendu arrondi (ROUND)", Hooks.IsRound and Hooks.IsRound())
    A("Découpe 9-slice dispo", Hooks.CanSlice and Hooks.CanSlice())
    A("Fenêtre", string.format("échelle %s%%, largeur %s, hauteur %s, onglet %s", tostring(DB.scale), tostring(DB.width), tostring(DB.height), tostring(DB.tab)))
    A("TSM détecté", HasTSM())
    A("Auctionator détecté", HasAuc())
    A("Source de prix", DB.source)
    A("Métier affiché", state.profName)
    A("Cuisine / proc", tostring(state.isCooking) .. " / " .. tostring(state.useProc))
    A("Recettes listées", state.list and #state.list or 0)
    local names = {}
    for _, p in ipairs(Hooks.ListProfessions and Hooks.ListProfessions() or {}) do names[#names + 1] = p.name .. "(" .. tostring(p.line) .. ")" end
    A("Métiers trouvés", #names > 0 and table.concat(names, ", ") or "aucun")
    A("Fenêtre métier ouverte", Hooks.TradeShown and tostring(Hooks.TradeShown()) or "?")
    A("Hôtel des ventes ouvert", (_G.AuctionHouseFrame and _G.AuctionHouseFrame:IsShown()) and true or false)
    if Hooks.DezScan then
        pcall(Hooks.DezScan)
        L[#L + 1] = ""
        L[#L + 1] = "--- Désenchantement (sacs, " .. #(state.deDiag or {}) .. " objets) ---"
        for _, t in ipairs(state.deDiag or {}) do L[#L + 1] = t end
    end
    L[#L + 1] = ""
    L[#L + 1] = "--- Journal (" .. #LOG .. " lignes, les plus récentes en bas) ---"
    if #LOG == 0 then L[#L + 1] = "(vide)" end
    for _, l in ipairs(LOG) do L[#L + 1] = l end
    return table.concat(L, "\n")
end

---------------------------------------------------------------------
-- Choisir un métier sans ouvrir la fenêtre du jeu
---------------------------------------------------------------------
local function ListProfessions()
    local out, seen = {}, {}
    local function Add(name, icon, line)
        if name and name ~= "" and not seen[name] then
            seen[name] = true
            out[#out + 1] = { name = name, icon = icon, line = line }
        end
    end
    if GetProfessions and GetProfessionInfo then
        local ok, a, b2, c3, d4, e5 = pcall(GetProfessions)
        if ok then
            for _, idx in ipairs({ a, b2, c3, d4, e5 }) do
                if idx then
                    local ok2, name, icon, _, _, _, _, skillLine = pcall(GetProfessionInfo, idx)
                    if ok2 then Add(name, icon, skillLine) end
                end
            end
        end
    end
    for name, line in pairs(DB and DB.profSeen or {}) do Add(name, nil, line) end
    if GetNumSkillLines and GetSkillLineInfo then   -- clients de type Classic : lignes de compétence
        local KNOWN = { "alchimie", "forge", "enchantement", "ingénierie", "travail du cuir", "couture", "cuisine", "secourisme",
            "joaillerie", "calligraphie", "alchemy", "blacksmithing", "enchanting", "engineering", "leatherworking",
            "tailoring", "cooking", "first aid", "jewelcrafting", "inscription" }
        local isK = {}
        for _, k in ipairs(KNOWN) do isK[k] = true end
        for i = 1, (GetNumSkillLines() or 0) do
            local ok, name, header = pcall(GetSkillLineInfo, i)
            if ok and name and not header and isK[name:lower()] then Add(name, nil, nil) end
        end
    end
    table.sort(out, function(x, y) return x.name < y.name end)
    return out
end

local function HideBlizzProf() end   -- (plus utilisé : la fenêtre du métier s'ouvre normalement)
local function RestoreBlizzProf() end
Hooks.RestoreBlizzProf = RestoreBlizzProf
Hooks.HideBlizzProf = HideBlizzProf

local function TradeShown()
    for _, n in ipairs({ "ProfessionsFrame", "TradeSkillFrame", "CraftFrame" }) do
        local f = _G[n]
        if f and f.IsShown and f:IsShown() then return true end
    end
    return false
end

-- Ouvrir un métier : sur WoW Forever, le jeu refuse OpenTradeSkill et CastSpellByName à un addon.
-- Il faut un vrai clic sur un bouton d'action qui lance le sort du métier (même méthode que TSM).
-- Sort d'ouverture par ligne de compétence (les métiers de récolte ont un sort à part).
local PROF_SPELLS = {
    [129] = 3273, [164] = 2018, [165] = 2108, [171] = 2259, [185] = 2550, [186] = 2656, [197] = 3908, [202] = 4036, [333] = 7411,
    [182] = 1278062, [356] = 1278067, [393] = 1278068,
}
local function ProfSpellName(p)
    local id, name = PROF_SPELLS[p.line or 0], nil
    if id then
        if C_Spell and C_Spell.GetSpellName then name = C_Spell.GetSpellName(id)
        elseif GetSpellInfo then name = GetSpellInfo(id) end
    end
    if name and name ~= "" then return name end
    return p.name
end
local function ProfIsOpen(p)
    if not TradeShown() then return false end
    if not (C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo) then return true end
    local ok, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
    if not ok or type(info) ~= "table" then return false end
    return (p.line ~= nil and info.professionID == p.line) or info.professionName == p.name, info.professionName
end
-- Juste avant le clic : choisit le sort que le bouton va lancer
local function ProfPreClick(b)
    local p, spell = b.prof, nil
    if InCombatLockdown and InCombatLockdown() then
        Log("clic sur le métier « " .. p.name .. " » refusé : en combat")
        print("|cffff8080Etchebest CookMaster|r: impossible d'ouvrir un métier en combat.")
    elseif ProfIsOpen(p) then
        Log("clic sur le métier « " .. p.name .. " » : déjà ouvert")   -- relancer le sort fermerait la fenêtre
    else
        spell = ProfSpellName(p)
        Log("clic sur le métier « " .. p.name .. " » (id " .. tostring(p.line) .. ") : sort « " .. spell .. " »")
    end
    b:SetAttribute("type", spell and "spell" or nil)
    b:SetAttribute("spell", spell)
    b.casting = spell ~= nil
end
-- Juste après : vérifie que le bon métier s'est ouvert
local function ProfPostClick(b)
    if not b.casting then return end
    b.casting = false
    local p = b.prof
    state.profClick = (state.profClick or 0) + 1
    local n = state.profClick
    C_Timer.After(1.2, function()
        if state.profClick ~= n then   -- un autre métier a été demandé entre-temps : rien à conclure
            Log("résultat : « " .. p.name .. " » non vérifié (autre clic juste après)")
            return
        end
        local ok, shown = ProfIsOpen(p)
        Log("résultat : « " .. p.name .. " » ouvert = " .. tostring(ok) .. " (métier affiché par le jeu : " .. tostring(shown) .. ")")
        if not ok then print("|cffff8080Etchebest CookMaster|r: « " .. p.name .. " » ne s'est pas ouvert. Tape /ecm log pour le rapport.") end
        if Refresh then Refresh() end
    end)
end
Hooks.ProfPreClick, Hooks.ProfPostClick = ProfPreClick, ProfPostClick
Hooks.TradeShown = TradeShown
Hooks.ListProfessions = ListProfessions

---------------------------------------------------------------------
-- Journal : achats, crafts, coût réel et prix conseillé
---------------------------------------------------------------------
local function J()
    local j = DB.journal
    if type(j) ~= "table" then j = {}; DB.journal = j end
    j.buys = j.buys or {}; j.crafts = j.crafts or {}; j.stock = j.stock or {}
    j.prod = j.prod or {}; j.known = j.known or {}
    return j
end

local function JournalChanged()
    if Hooks.JournalChanged then Hooks.JournalChanged() end
end

-- Index des recettes du métier ouvert (composants, objet produit, rendement) : sert à reconnaître les crafts
local function IndexRecipes()
    if not (C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs) then return end
    local ids = C_TradeSkillUI.GetAllRecipeIDs() or {}
    local prof, cooking = DetectProfession(ids)
    local mult = (cooking and DB.cordon) and (1 + DB.cordonChance) or 1
    state.recipes = state.recipes or {}
    local known = J().known
    for _, id in ipairs(ids) do
        local info = C_TradeSkillUI.GetRecipeInfo(id)
        local sch = info and C_TradeSkillUI.GetRecipeSchematic(id, false)
        if sch and sch.outputItemID then
            local rs = {}
            for _, slot in ipairs(sch.reagentSlotSchematics or {}) do
                local r = slot.reagents and slot.reagents[1]
                if r and r.itemID then
                    rs[#rs + 1] = { itemID = r.itemID, qty = slot.quantityRequired or 1 }
                    known[r.itemID] = true
                end
            end
            state.recipes[id] = {
                name = info.name, outID = sch.outputItemID, reagents = rs, prof = prof,
                yield = (((sch.quantityMin or 1) + (sch.quantityMax or 1)) / 2) * mult,
            }
        end
    end
    state.lastIndex = time()
end

-- Achat : alimente le stock (coût moyen pondéré) et l'historique
local function RecordBuy(id, qty, total, src, force)
    if not id or not qty or qty <= 0 or not total or total <= 0 then return false end
    local j = J()
    if not force and not DB.logAll and not j.known[id] then return false end
    local st = j.stock[id] or { qty = 0, total = 0 }
    st.qty = st.qty + qty
    st.total = st.total + total
    j.stock[id] = st
    j.buys[#j.buys + 1] = { t = time(), id = id, qty = qty, total = total, src = src or "HV" }
    while #j.buys > 200 do table.remove(j.buys, 1) end
    JournalChanged()
    return true
end

-- Craft : consomme le stock au coût moyen ; ce qui manque est valorisé au prix actuel (estimé)
local function RecordCraft(spellID)
    if DB.logCrafts == false then return end
    local r = state.recipes and state.recipes[spellID]
    if not r and not state.indexTried then
        state.indexTried = true
        IndexRecipes()
        r = state.recipes and state.recipes[spellID]
    end
    if not r then return end
    local j = J()
    local cost, est = 0, 0
    for _, rg in ipairs(r.reagents) do
        local need = rg.qty
        local st = j.stock[rg.itemID]
        local used = 0
        if st and st.qty > 0 then
            used = math.min(need, st.qty)
            local unit = st.total / st.qty
            cost = cost + unit * used
            st.total = st.total - unit * used
            st.qty = st.qty - used
            if st.qty <= 0 then j.stock[rg.itemID] = nil end
        end
        local rest = need - used
        if rest > 0 then
            local pr = GetReagentPrice(rg.itemID)
            if pr then cost = cost + pr * rest; est = est + pr * rest end
        end
    end
    local now = time()
    local last = j.crafts[#j.crafts]
    if last and last.rid == spellID and now - (last.t2 or last.t) < 600 then
        last.casts = last.casts + 1
        last.cost = last.cost + cost
        last.est = (last.est or 0) + est
        last.units = last.units + r.yield
        last.t2 = now
    else
        j.crafts[#j.crafts + 1] = { t = now, t2 = now, rid = spellID, out = r.outID, casts = 1,
            cost = cost, est = est, units = r.yield }
        while #j.crafts > 200 do table.remove(j.crafts, 1) end
    end
    local p = j.prod[r.outID] or { crafts = 0, units = 0, cost = 0, est = 0 }
    p.crafts = p.crafts + 1
    p.units = p.units + r.yield
    p.cost = p.cost + cost
    p.est = (p.est or 0) + est
    p.name = r.name
    j.prod[r.outID] = p
    JournalChanged()
end

-- Prix conseillé : seuil de rentabilité (après commission) + marge
local function Advice(outID)
    local p = outID and J().prod[outID]
    if not p or not p.units or p.units <= 0 then return end
    local unit = p.cost / p.units
    local be = unit / (1 - AHCut())
    local rec = be * (1 + (DB.logMargin or 10) / 100)
    return { unit = unit, be = be, rec = rec, units = p.units, crafts = p.crafts, cost = p.cost, est = p.est or 0 }
end

-- Marque la liste de courses comme achetée au prix actuel (si la détection automatique n'a rien vu)
local function BuyShoppingList()
    local need = {}
    for _, ent in ipairs(DB.shopping or {}) do
        for _, rg in ipairs(ent.reagents or {}) do
            need[rg.itemID] = (need[rg.itemID] or 0) + rg.qty * (ent.crafts or 1)
        end
    end
    local n, total = 0, 0
    for id, q in pairs(need) do
        local miss = q
        if DB.shopOwned ~= false then miss = q - Owned(id) end
        if miss > 0 then
            local pr = GetReagentPrice(id)
            if pr and RecordBuy(id, miss, pr * miss, "Liste", true) then n = n + 1; total = total + pr * miss end
        end
    end
    return n, total
end

-- Détection des achats à l'HV : on mesure l'or réellement dépensé juste après le clic d'achat
local function PendingBuy(itemID, qty, expected)
    if DB.logBuy ~= "hv" or not itemID or not GetMoney then return end
    local before = GetMoney()
    C_Timer.After(1.5, function()
        local paid = before - GetMoney()
        if paid > 0 and (not expected or paid >= expected * 0.9) then RecordBuy(itemID, qty or 1, paid, "HV") end
    end)
end

-- Variante courrier : facture d'achat de l'HV lue quand on récupère l'objet
local function OnMailTake(index)
    if DB.logBuy ~= "mail" or not GetInboxInvoiceInfo then return end
    local ok, invType, _, _, bid, buyout, _, _, _, _, _, count = pcall(GetInboxInvoiceInfo, index)
    if not ok or invType ~= "buyer" then return end
    local link = GetInboxItemLink and GetInboxItemLink(index, 1)
    local id = link and tonumber(link:match("item:(%d+)"))
    local paid = (bid and bid > 0) and bid or buyout
    RecordBuy(id, count or 1, paid, "Courrier")
end

local function InstallBuyHooks()
    if not hooksecurefunc then return end
    if C_AuctionHouse then
        if C_AuctionHouse.ConfirmCommodityPurchase then
            pcall(hooksecurefunc, C_AuctionHouse, "ConfirmCommodityPurchase", function(id, q) PendingBuy(id, q) end)
        end
        if C_AuctionHouse.PlaceBid and C_AuctionHouse.GetAuctionInfoByID then
            pcall(hooksecurefunc, C_AuctionHouse, "PlaceBid", function(aid, bid)
                local ok, info = pcall(C_AuctionHouse.GetAuctionInfoByID, aid)
                if ok and info then
                    PendingBuy(info.itemKey and info.itemKey.itemID or info.itemID, info.quantity or 1, bid)
                end
            end)
        end
    end
    if PlaceAuctionBid and GetAuctionItemLink then
        pcall(hooksecurefunc, "PlaceAuctionBid", function(listType, index, bid)
            local link = GetAuctionItemLink(listType, index)
            local _, _, count = GetAuctionItemInfo(listType, index)
            PendingBuy(link and tonumber(link:match("item:(%d+)")), count or 1, bid)
        end)
    end
    if TakeInboxItem then pcall(hooksecurefunc, "TakeInboxItem", OnMailTake) end
    if AutoLootMailItem then pcall(hooksecurefunc, "AutoLootMailItem", OnMailTake) end
end

local function Compute()
    local list = {}
    if not (C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs) then return list end
    local ids = C_TradeSkillUI.GetAllRecipeIDs() or {}

    state.profName, state.isCooking = DetectProfession(ids)
    local cooking = state.isCooking
    local useProc = cooking and DB.cordon
    state.useProc = useProc and true or false

    local stations, perRecipe = ScanStations(ids)
    state.stations = stations
    local N = math.max(1, DB.crafts or 1)
    for _, st in pairs(stations) do
        st.off = (DB.useStations == false) or StationOff(st)
        st.price, st.src = StationPrice(st)
        st.charge = st.price   -- un poste est compté en entier, une seule fois, quel que soit le nombre de crafts
        st.used = false
    end
    local procMult = cooking and (1 + DB.cordonChance) or 1
    local cut = AHCut()
    local hidden, hiddenFilter = 0, 0

    for _, id in ipairs(ids) do
        local info = C_TradeSkillUI.GetRecipeInfo(id)
        local stRecipe = info and info.name and stations[info.name:lower()]
        if info and (info.learned or DB.showUnlearned) and not (stRecipe and not stRecipe.off) then
            local sch = C_TradeSkillUI.GetRecipeSchematic(id, false)
            local hasOut = sch and sch.outputItemID
            local sold = hasOut and GetSoldPerDay(sch.outputItemID) or nil
            local filtered = hasOut and DB.minSold > 0 and TSM_API and (not sold or sold < DB.minSold)
            if filtered then
                hidden = hidden + 1
            elseif hasOut then
                local reagentCost, missing, reagents = ReagentCost(sch)
                local stationCost, used = 0, {}
                for _, key in ipairs(perRecipe[id] or {}) do
                    local st = stations[key]
                    if st and not st.off then
                        st.used = true
                        if st.charge then
                            stationCost = stationCost + st.charge
                            used[#used + 1] = { name = st.name, charge = st.charge, price = st.price }
                        else
                            missing = true
                            used[#used + 1] = { name = st.name }
                        end
                    end
                end
                local baseQty = ((sch.quantityMin or 1) + (sch.quantityMax or 1)) / 2
                local unit = GetAHPrice(sch.outputItemID, "sell")
                if unit and (DB.sellAdjust or 0) ~= 0 then unit = unit * (1 - DB.sellAdjust / 100) end
                if not unit then missing = true end

                local e = {
                    name = info.name or ("Recette " .. id),
                    icon = info.icon,
                    diff = info.relativeDifficulty,
                    stations = used, missing = missing, sold = sold, learned = info.learned,
                    itemID = sch.outputItemID, recipeID = id,
                    reagents = reagents,
                    baseQty = baseQty, reagentCost = reagentCost, stationCost = stationCost,
                    cost = reagentCost * N + stationCost,
                    unitCost = (reagentCost * N + stationCost) / N,
                }
                if unit then
                    e.sell = unit * baseQty * N
                    e.sellProc = unit * baseQty * procMult * N
                end
                if not missing then
                    e.profit = e.sell * (1 - cut) - e.cost
                    e.profitProc = e.sellProc * (1 - cut) - e.cost
                    local p = useProc and e.profitProc or e.profit
                    e.roi = e.cost > 0 and (p / e.cost * 100) or nil
                end
                local keep = true
                if DB.hideMissing and e.missing then keep = false end
                if e.missing then
                    if (DB.minProfit or 0) > 0 or (DB.minRoi or 0) > 0 then keep = false end
                else
                    local pf = useProc and e.profitProc or e.profit
                    if DB.hideLoss and pf < 0 then keep = false end
                    if (DB.minProfit or 0) > 0 and pf < DB.minProfit * 10000 then keep = false end
                    if (DB.minRoi or 0) > 0 and (e.roi or -1e9) < DB.minRoi then keep = false end
                end
                if keep and DB.onlyCraftable then
                    for _, rg in ipairs(reagents) do
                        if Owned(rg.itemID) < rg.qty * N then keep = false; break end
                    end
                end
                if keep then list[#list + 1] = e else hiddenFilter = hiddenFilter + 1 end
            end
        end
    end
    state.hidden = hidden
    state.hiddenFilter = hiddenFilter
    local key = DB.sortBy or "auto"
    if key == "auto" then key = useProc and "profitProc" or "profit" end
    if not useProc then
        if key == "sellProc" then key = "sell" elseif key == "profitProc" then key = "profit" end
    end
    local desc = DB.sortDesc ~= false
    state.sortKey, state.sortDescEff = key, desc
    table.sort(list, function(a, b)
        if a.missing ~= b.missing then return not a.missing end
        if key == "name" then
            if a.name == b.name then return false end
            if desc then return a.name > b.name end
            return a.name < b.name
        end
        local va, vb = a[key], b[key]
        if va == nil and vb == nil then return a.name < b.name end
        if va == nil then return false end
        if vb == nil then return true end
        if va == vb then return a.name < b.name end
        if desc then return va > vb end
        return va < vb
    end)
    return list
end

---------------------------------------------------------------------
-- Thème
---------------------------------------------------------------------
local C = {
    bg      = { 0.098, 0.090, 0.086, 0.97 },   -- brun très sombre (façon EllesmereUI)
    panel   = { 0.158, 0.150, 0.146, 1 },
    border  = { 0.255, 0.243, 0.235, 1 },      -- filets fins
    accent  = { 0.890, 0.690, 0.549, 1 },      -- pêche (changeable dans Options ou /ecm couleur)
    text    = { 0.930, 0.920, 0.900, 1 },
    muted   = { 0.560, 0.540, 0.515, 1 },
    chalk   = { 0.740, 0.715, 0.685, 1 },      -- en-têtes de colonnes
    slate   = { 0.070, 0.066, 0.064, 1 },      -- bandeau d'en-tête
    hover   = { 1, 0.93, 0.85, 0.07 },
    zebra   = { 1, 0.95, 0.90, 0.022 },
}
-- Thèmes de couleurs : appliqués au chargement (un /reload suffit pour en changer)
local THEMES = {
    polestar = { name = "Polestar", round = true, nolift = true, colors = {
        bg = { 0.078, 0.090, 0.122, 0.98 }, panel = { 0.106, 0.122, 0.169, 1 }, border = { 0.149, 0.173, 0.239, 1 },
        accent = { 0.231, 0.510, 0.965, 1 }, text = { 0.910, 0.918, 0.940, 1 }, muted = { 0.490, 0.525, 0.627, 1 },
        chalk = { 0.600, 0.640, 0.740, 1 }, slate = { 0.059, 0.071, 0.098, 1 },
        hover = { 1, 1, 1, 0.07 }, zebra = { 1, 1, 1, 0.02 } } },
    apple = { name = "Apple", round = true, colors = {
        bg = { 0.110, 0.110, 0.118, 0.98 }, panel = { 0.173, 0.173, 0.180, 1 }, border = { 0.230, 0.230, 0.240, 1 },
        accent = { 0.039, 0.518, 1.000, 1 }, text = { 0.960, 0.960, 0.970, 1 }, muted = { 0.557, 0.557, 0.576, 1 },
        chalk = { 0.600, 0.600, 0.630, 1 }, slate = { 0.110, 0.110, 0.118, 1 },
        hover = { 1, 1, 1, 0.06 }, zebra = { 1, 1, 1, 0 } } },
    arc = { name = "Arc-en-ciel", round = true, colors = {
        bg = { 0.110, 0.110, 0.118, 0.98 }, panel = { 0.173, 0.173, 0.180, 1 }, border = { 0.230, 0.230, 0.240, 1 },
        accent = { 0.039, 0.518, 1.000, 1 }, text = { 0.960, 0.960, 0.970, 1 }, muted = { 0.557, 0.557, 0.576, 1 },
        chalk = { 0.600, 0.600, 0.630, 1 }, slate = { 0.110, 0.110, 0.118, 1 },
        hover = { 1, 1, 1, 0.06 }, zebra = { 1, 1, 1, 0 } } },
    fojji = { name = "Fojji", round = true, nolift = true, fx = true, colors = {   -- style de l'aperçu : gris presque noir, orange, lueurs
        bg = { 0.082, 0.090, 0.098, 0.98 }, panel = { 0.161, 0.169, 0.184, 1 }, border = { 0.278, 0.286, 0.314, 1 },
        accent = { 1.000, 0.561, 0.220, 1 }, text = { 0.930, 0.937, 0.953, 1 }, muted = { 0.560, 0.575, 0.610, 1 },
        chalk = { 0.678, 0.710, 0.761, 1 }, slate = { 0.100, 0.100, 0.106, 1 }, card = { 0.118, 0.126, 0.137, 1 },
        hover = { 1, 1, 1, 0.06 }, zebra = { 1, 1, 1, 0.028 } } },
    brun = { name = "Brun", colors = {
        bg = { 0.098, 0.090, 0.086, 0.97 }, panel = { 0.158, 0.150, 0.146, 1 }, border = { 0.255, 0.243, 0.235, 1 },
        accent = { 0.890, 0.690, 0.549, 1 }, text = { 0.930, 0.920, 0.900, 1 }, muted = { 0.560, 0.540, 0.515, 1 },
        chalk = { 0.740, 0.715, 0.685, 1 }, slate = { 0.070, 0.066, 0.064, 1 },
        hover = { 1, 0.93, 0.85, 0.07 }, zebra = { 1, 0.95, 0.90, 0.022 } } },
    cuivre = { name = "Cuivre", colors = {
        bg = { 0.105, 0.078, 0.058, 0.97 }, panel = { 0.170, 0.125, 0.092, 1 }, border = { 0.430, 0.300, 0.160, 1 },
        accent = { 0.930, 0.720, 0.320, 1 }, text = { 0.950, 0.910, 0.820, 1 }, muted = { 0.600, 0.520, 0.420, 1 },
        chalk = { 0.800, 0.700, 0.550, 1 }, slate = { 0.075, 0.055, 0.040, 1 },
        hover = { 1, 0.85, 0.5, 0.07 }, zebra = { 1, 0.9, 0.7, 0.025 } } },
    nuit = { name = "Nuit", colors = {
        bg = { 0.055, 0.060, 0.095, 0.97 }, panel = { 0.095, 0.105, 0.160, 1 }, border = { 0.200, 0.220, 0.340, 1 },
        accent = { 0.560, 0.620, 1.000, 1 }, text = { 0.900, 0.920, 0.980, 1 }, muted = { 0.500, 0.530, 0.660, 1 },
        chalk = { 0.660, 0.700, 0.820, 1 }, slate = { 0.040, 0.045, 0.070, 1 },
        hover = { 0.8, 0.85, 1, 0.07 }, zebra = { 0.8, 0.85, 1, 0.02 } } },
    charbon = { name = "Charbon", colors = {
        bg = { 0.075, 0.075, 0.080, 0.97 }, panel = { 0.120, 0.120, 0.130, 1 }, border = { 0.220, 0.220, 0.240, 1 },
        accent = { 0.200, 0.820, 0.720, 1 }, text = { 0.920, 0.920, 0.930, 1 }, muted = { 0.500, 0.500, 0.530, 1 },
        chalk = { 0.680, 0.680, 0.710, 1 }, slate = { 0.050, 0.050, 0.055, 1 },
        hover = { 1, 1, 1, 0.06 }, zebra = { 1, 1, 1, 0.018 } } },
    sang = { name = "Sang", colors = {
        bg = { 0.070, 0.050, 0.050, 0.97 }, panel = { 0.130, 0.090, 0.090, 1 }, border = { 0.300, 0.160, 0.160, 1 },
        accent = { 0.900, 0.300, 0.300, 1 }, text = { 0.950, 0.900, 0.900, 1 }, muted = { 0.580, 0.480, 0.480, 1 },
        chalk = { 0.750, 0.640, 0.640, 1 }, slate = { 0.050, 0.035, 0.035, 1 },
        hover = { 1, 0.8, 0.8, 0.07 }, zebra = { 1, 0.85, 0.85, 0.02 } } },
    foret = { name = "Forêt", colors = {
        bg = { 0.055, 0.075, 0.062, 0.97 }, panel = { 0.090, 0.120, 0.100, 1 }, border = { 0.170, 0.260, 0.200, 1 },
        accent = { 0.450, 0.850, 0.500, 1 }, text = { 0.900, 0.950, 0.910, 1 }, muted = { 0.480, 0.580, 0.500, 1 },
        chalk = { 0.640, 0.760, 0.670, 1 }, slate = { 0.040, 0.055, 0.045, 1 },
        hover = { 0.8, 1, 0.85, 0.07 }, zebra = { 0.8, 1, 0.85, 0.02 } } },
}
local THEME_ORDER = { "fojji", "polestar", "apple", "brun", "cuivre", "nuit", "charbon", "sang", "foret" }
local ROUND = false      -- thème à formes arrondies (Apple)
local function CanSlice()
    local ok, t = pcall(function() return UIParent:CreateTexture() end)
    return ok and t and t.SetTextureSliceMargins ~= nil
end
Hooks.CanSlice = CanSlice
local LIFT = { bg = 0.19, panel = 0.21, border = 0.17, slate = 0.14 }   -- éclaircissement des surfaces
local function Lifted(k, v)
    local a = LIFT[k] or 0
    local tk = THEMES[(DB and DB.theme) or "apple"]
    if tk and tk.nolift then a = 0 end
    return v[1] + (1 - v[1]) * a, v[2] + (1 - v[2]) * a, v[3] + (1 - v[3]) * a, v[4]
end
-- Couleur de survol : le panneau du thème, éclairci
local LIGHT = false   -- thème clair (Blanc) : survols assombris au lieu d'éclaircis
local function UpdateHover()
    local p, h = C.panel, C.hover
    if LIGHT then
        h[1], h[2], h[3], h[4] = p[1] * 0.86, p[2] * 0.86, p[3] * 0.88, 0.8
        return
    end
    h[1], h[2], h[3], h[4] = p[1] + (1 - p[1]) * 0.25, p[2] + (1 - p[2]) * 0.25, p[3] + (1 - p[3]) * 0.25, 0.7
end
Hooks.IsRound = function() return ROUND end
local function ApplyTheme(key)
    local th = THEMES[key or "apple"] or THEMES.apple
    for k, v in pairs(th.colors) do C[k] = { Lifted(k, v) } end
    UpdateHover()
    ROUND = (th.round and CanSlice()) and true or false
    Hooks.fx = (ROUND and th.fx) and true or false   -- style Fojji : panneau unique, onglets soulignés, lueurs
    LIGHT = false
end

local MEDIA = "Interface\\AddOns\\EtchebestCookMaster\\media\\"
local FONT_BODY = MEDIA .. "BlueHighwayMix.ttf"   -- texte courant (licence libre)
local FONT_INTER = MEDIA .. "Inter-Regular.ttf"   -- secours
local FONT_FALLBACK = "Fonts\\ARIALN.TTF"
local FONT_FALLBACK2 = "Fonts\\FRIZQT__.TTF"
local FLAT = "Interface\\Buttons\\WHITE8X8"
local BACKDROP = { bgFile = FLAT, edgeFile = FLAT, edgeSize = 1 }

-- rôle : "body" (défaut), "title" (ou true) ou "num" ; tailles ajustées selon la police
local ROLES = { body = { FONT_BODY, 0.93 }, title = { FONT_BODY, 0.93 }, num = { FONT_BODY, 0.93 } }
local function SetFontSafe(obj, size, flags, role)
    if role == true then role = "title" end
    local spec = ROLES[role or "body"] or ROLES.body
    size = (size or 11) + 1   -- toute la police de l'addon est agrandie de 1
    local sz = math.max(9, math.floor((size - 1) * spec[2] + 0.5) + 1)
    local ok = obj:SetFont(spec[1], sz, flags or "")
    if not ok then ok = obj:SetFont(FONT_INTER, sz, flags or "") end
    if not ok then ok = obj:SetFont(FONT_FALLBACK, size or 11, flags or "") end
    if not ok then obj:SetFont(FONT_FALLBACK2, size or 11, flags or "") end
end

local function AccentHex()
    local a = C.accent
    return string.format("%02x%02x%02x", math.floor(a[1] * 255 + 0.5), math.floor(a[2] * 255 + 0.5),
        math.floor(a[3] * 255 + 0.5))
end
local function AR() return C.accent[1], C.accent[2], C.accent[3] end
-- Recoloration en direct : chaque élément teinté s'enregistre ici
local ACC = {}
local function OnAccent(fn) ACC[#ACC + 1] = fn end
local SKINS = {}
local function RecolorAll()
    for _, e in ipairs(SKINS) do
        pcall(function()
            if e[2] then e[1]:SetBackdropColor(unpack(C[e[2]])) end
            if e[3] then e[1]:SetBackdropBorderColor(unpack(C[e[3]])) end
        end)
    end
    for i = 1, #ACC do pcall(ACC[i]) end
end
local function KeyOf(t) for k, v in pairs(C) do if v == t then return k end end end
local function Tint(tex, key, alpha)
    OnAccent(function() local c = C[key]; tex:SetColorTexture(c[1], c[2], c[3], alpha or c[4] or 1) end)
end
local function HSV(h, sa, v)
    local i = math.floor(h * 6); local f = h * 6 - i
    local p, q, t = v * (1 - sa), v * (1 - f * sa), v * (1 - (1 - f) * sa)
    i = i % 6
    if i == 0 then return v, t, p elseif i == 1 then return q, v, p elseif i == 2 then return p, v, t
    elseif i == 3 then return p, q, v elseif i == 4 then return t, p, v else return v, p, q end
end
local RB = { hue = 0 }
local function AccFor(obj)   -- couleur d'accent d'un objet : décalée par objet en arc-en-ciel
    if DB and DB.rainbow then
        local r, g, b = HSV((RB.hue + (obj.hueOff or 0)) % 1, 0.7, 1)
        return { r, g, b, 1 }
    end
    return C.accent
end
local function RGB2H(r, g, b)
    local mx, mn = math.max(r, g, b), math.min(r, g, b)
    local d, h = mx - mn, 0
    if d > 0 then
        if mx == r then h = ((g - b) / d) % 6 elseif mx == g then h = (b - r) / d + 2 else h = (r - g) / d + 4 end
        h = h / 6
    end
    return h, (mx == 0) and 0 or d / mx, mx
end
local function Put(key, r, g, b)
    local t = C[key]; t[1], t[2], t[3] = r, g, b
end
-- Teinte GLOBALE : fonds, panneaux, filets et accent suivent la couleur choisie (nil = thème d'origine)
local GRAYS = {
    noir = { bg = { 0.078, 0.078, 0.086 }, panel = { 0.118, 0.118, 0.129 }, border = { 0.173, 0.173, 0.188 }, slate = { 0.060, 0.060, 0.066 },
        text = { 0.930, 0.930, 0.940 }, muted = { 0.540, 0.540, 0.570 }, chalk = { 0.620, 0.620, 0.650 } },
    blanc = { bg = { 0.945, 0.945, 0.961 }, panel = { 0.870, 0.870, 0.902 }, border = { 0.780, 0.780, 0.820 }, slate = { 0.900, 0.900, 0.925 },
        text = { 0.100, 0.100, 0.130 }, muted = { 0.400, 0.400, 0.450 }, chalk = { 0.330, 0.330, 0.390 } },
    gris = { bg = { 0.361, 0.361, 0.388 }, panel = { 0.290, 0.290, 0.318 }, border = { 0.408, 0.408, 0.435 }, slate = { 0.290, 0.290, 0.318 },
        text = { 0.950, 0.950, 0.960 }, muted = { 0.730, 0.730, 0.760 }, chalk = { 0.830, 0.830, 0.860 } },
}
local function SetTint(r, g, b, preset)
    LIGHT = (preset == "blanc")
    local fxT = r and Hooks.fx and THEMES[DB.theme]
    if fxT then
        LIGHT = false
        local m = (r + g + b) / 3
        for k, v in pairs(fxT.colors) do
            local t, tint = C[k], (k == "bg" or k == "panel" or k == "border" or k == "slate" or k == "card") and 0.035 or 0
            t[1], t[2], t[3], t[4] = v[1] + (r - m) * tint, v[2] + (g - m) * tint, v[3] + (b - m) * tint, v[4]
        end
        Put("accent", r, g, b)
    elseif r and preset and GRAYS[preset] then
        Put("accent", r, g, b)
        for k, v in pairs(GRAYS[preset]) do Put(k, v[1], v[2], v[3]) end
    elseif r then
        local h = RGB2H(r, g, b)
        local ts = 0.30
        Put("accent", r, g, b)
        Put("bg", HSV(h, ts, 0.310))
        Put("panel", HSV(h, ts * 0.9, 0.380))
        Put("border", HSV(h, ts * 0.8, 0.500))
        Put("slate", HSV(h, ts, 0.260))
    else
        local th = THEMES[(DB and DB.theme) or "apple"] or THEMES.apple
        for k, v in pairs(th.colors) do
            local t = C[k]; t[1], t[2], t[3], t[4] = Lifted(k, v)
        end
    end
    UpdateHover()
end

-- Mélange linéaire de deux couleurs
local function Mix(a, b, t)
    local a4, b4 = a[4] or 1, b[4] or 1
    return a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t, a4 + (b4 - a4) * t
end

-- Animations : chaque objet porte aCur / aTarget / aApply(self, t) ; une seule boucle OnUpdate lisse tout
local anim = { items = {} }
local animFrame = CreateFrame("Frame")
local function AnimStep(_, dt)
    dt = math.min(dt or 0.016, 0.1)
    local k = 1 - math.exp(-dt * 18)
    for obj in pairs(anim.items) do
        if obj.aWait and obj.aWait > 0 then
            obj.aWait = obj.aWait - dt
        else
            local d = obj.aTarget - obj.aCur
            if math.abs(d) < 0.01 then
                obj.aCur = obj.aTarget
                obj.aApply(obj, obj.aCur)
                anim.items[obj] = nil
            else
                obj.aCur = obj.aCur + d * k
                obj.aApply(obj, obj.aCur)
            end
        end
    end
    if not next(anim.items) then animFrame:SetScript("OnUpdate", nil) end
end
local function AnimTo(obj, target, instant, delay)
    if instant or (DB and DB.animations == false) then
        obj.aCur, obj.aTarget, obj.aWait = target, target, nil
        anim.items[obj] = nil
        if obj.aApply then obj.aApply(obj, target) end
        return
    end
    if obj.aCur == nil then obj.aCur = 0 end
    obj.aTarget = target
    obj.aWait = delay
    if obj.aCur == target then return end
    anim.items[obj] = true
    animFrame:SetScript("OnUpdate", AnimStep)
end
-- Apparition en fondu d'un cadre (avec délai optionnel pour un effet en cascade)
local function FadeIn(w, delay)
    if DB and DB.animations == false then w:SetAlpha(1); return end
    local o = w.fadeObj
    if not o then
        o = { aCur = 1, aTarget = 1, aApply = function(self, t) w:SetAlpha(t) end }
        w.fadeObj = o
    end
    o.aCur = 0
    w:SetAlpha(0)
    AnimTo(o, 1, false, delay)
end

local SLICE = { s = { "s", 10 }, l = { "l", 16 }, pill = { "pill", 8 }, fx = { s = { "btn", 8 }, l = { "win", 4 } } }
-- Couleur de remplissage : l'accent, jamais trop clair pour qu'un texte ou un bouton blanc reste lisible dessus
Hooks.Fill = function(obj)
    local a = AccFor(obj)
    local lum = 0.2126 * a[1] + 0.7152 * a[2] + 0.0722 * a[3]
    local f = lum > 0.66 and 0.66 / lum or 1
    return { a[1] * f, a[2] * f, a[3] * f, 1 }
end
-- Texture découpée en 9 parties (coins arrondis) posée sur la région d'un cadre
local function RoundTex(owner, kind, ring, layer)
    local spec = (Hooks.fx and SLICE.fx[kind]) or SLICE[kind] or SLICE.s
    local t = owner:CreateTexture(nil, "BACKGROUND", nil, layer or -8)
    t:SetTexture(MEDIA .. spec[1] .. (ring and "ring" or "") .. ".tga")
    t:SetTextureSliceMargins(spec[2], spec[2], spec[2], spec[2])
    if t.SetTextureSliceMode then t:SetTextureSliceMode(0) end
    t:SetAllPoints(owner)
    return t
end
local function RoundSkin(f, bg, border, kind)
    local ok = pcall(function()
        f.rbg = RoundTex(f, kind, false, -8)
        f.rring = RoundTex(f, kind, true, -7)
    end)
    if not ok then
        if f.rbg then f.rbg:Hide() end
        if f.rring then f.rring:Hide() end
        f.rbg, f.rring = nil, nil
        return false
    end
    if f.SetBackdrop then f:SetBackdrop(nil) end
    f.SetBackdropColor = function(self, r, g, b, a) self.rbg:SetVertexColor(r, g, b, a or 1) end
    f.SetBackdropBorderColor = function(self, r, g, b, a) self.rring:SetVertexColor(r, g, b, a or 1) end
    f:SetBackdropColor(unpack(bg or C.panel))
    f:SetBackdropBorderColor(unpack(border or C.border))
    return true
end

local function Skin(f, bg, border, kind)
    do
        local bk, ok = KeyOf(bg or C.panel), KeyOf(border or C.border)
        if bk or ok then SKINS[#SKINS + 1] = { f, bk, ok } end
    end
    if ROUND and kind ~= "flat" and RoundSkin(f, bg, border, kind) then return end
    f:SetBackdrop(BACKDROP)
    f:SetBackdropColor(unpack(bg or C.panel))
    f:SetBackdropBorderColor(unpack(border or C.border))
end

local function Label(parent, size, color, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    SetFontSafe(fs, size or 11, "")
    fs:SetTextColor(unpack(color or C.text))
    fs:SetJustifyH(justify or "LEFT")
    return fs
end

-- Bouton plat : fond sombre, filet fin ; survol animé ; actif = texte et filet d'accent sur fond teinté
local btnN = 0
local function FlatButton(parent, w, h, text, template)
    btnN = btnN + 1
    local b = CreateFrame("Button", nil, parent, template and (template .. ",BackdropTemplate") or "BackdropTemplate")
    b:SetSize(w, h)
    b.hueOff = (btnN * 0.13) % 1
    Skin(b, C.panel, C.border)
    b.text = Label(b, 11, C.text, "CENTER")
    b.text:SetPoint("CENTER")
    b.text:SetText(text or "")
    b.active = false
    b.aCur, b.aTarget = 0, 0
    b.aApply = function(self, t)
        if self.active then return end
        self:SetBackdropBorderColor(unpack(C.border))
        self:SetBackdropColor(Mix(C.panel, AccFor(self), t * 0.14))
        self.text:SetTextColor(Mix(C.text, { 1, 1, 1, 1 }, t))
    end
    function b:SetActive(a)
        local was = self.active
        self.active = a and true or false
        if self.active and Hooks.fx then
            self:SetBackdropColor(Mix(C.panel, Hooks.Fill(self), 0.32))
            self:SetBackdropBorderColor(unpack(AccFor(self)))
            self.text:SetTextColor(1, 1, 1, 1)
        elseif self.active then
            self:SetBackdropColor(Mix(C.panel, AccFor(self), 0.42))
            self:SetBackdropBorderColor(Mix(C.border, AccFor(self), 0.55))
            self.text:SetTextColor(1, 1, 1, 1)
        elseif was then
            AnimTo(self, self.hov and 1 or 0, true)
        end
    end
    b:SetScript("OnEnter", function(self) self.hov = true; if not self.active then AnimTo(self, 1) end end)
    b:SetScript("OnLeave", function(self) self.hov = false; if not self.active then AnimTo(self, 0) end end)
    b:SetScript("OnMouseDown", function(self) self.text:SetPoint("CENTER", 0, -1) end)
    b:SetScript("OnMouseUp", function(self) self.text:SetPoint("CENTER", 0, 0) end)
    OnAccent(function() if b.active then b:SetActive(true) else b.aApply(b, b.aCur or 0) end end)
    return b
end

-- Survol animé des champs de saisie (bordure qui se teinte)
local function HoverEdit() end   -- plus de bordure au survol

-- Interrupteur (toggle) : la pastille glisse et les couleurs se fondent vers l'accent
local function Checkbox(parent, text)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(24)
    b.track = CreateFrame("Frame", nil, b, "BackdropTemplate")
    local TW, TH, KN = 28, 14, 10
    if Hooks.fx then TW, TH, KN = 36, 18, 12 elseif ROUND then TW, TH, KN = 36, 20, 16 end
    b.track:SetSize(TW, TH)
    b.track:SetPoint("LEFT", 0, 0)
    Skin(b.track, C.panel, C.border, "pill")
    b.knob = b.track:CreateTexture(nil, "OVERLAY")
    b.knob:SetSize(KN, KN)
    if ROUND then b.knob:SetTexture(MEDIA .. "circle.tga") end
    b.text = Label(b, 11, C.text, "LEFT")
    b.text:SetPoint("LEFT", b.track, "RIGHT", 8, 0)
    b.text:SetText(text)
    b:SetWidth(TW + 8 + b.text:GetStringWidth() + 6)
    b.aCur, b.aTarget = 0, 0
    b.aApply = function(self, t)
        if Hooks.fx then
            local on, k = Hooks.Fill(self), 0.81 + 0.19 * t
            self.knob:ClearAllPoints()
            self.knob:SetPoint("LEFT", self.track, "LEFT", 3 + t * (TW - KN - 6), 0)
            self.knob:SetVertexColor(k, k, k, 1)
            self.track:SetBackdropColor(Mix({ 0.212, 0.227, 0.263, 1 }, on, t))
            self.track:SetBackdropBorderColor(Mix({ 0.357, 0.376, 0.412, 1 }, on, t))
            return
        end
        if ROUND then
            self.knob:ClearAllPoints()
            self.knob:SetPoint("LEFT", self.track, "LEFT", 2 + t * (TW - KN - 4), 0)
            self.knob:SetVertexColor(1, 1, 1, 1)
            self.track:SetBackdropColor(Mix({ 0.224, 0.224, 0.239, 1 }, { 0.188, 0.820, 0.345, 1 }, t))
            self.track:SetBackdropBorderColor(0, 0, 0, 0)
            return
        end
        self.knob:ClearAllPoints()
        self.knob:SetPoint("LEFT", self.track, "LEFT", 2 + t * 14, 0)
        self.knob:SetColorTexture(Mix(C.muted, C.accent, t))
        self.track:SetBackdropColor(Mix(C.panel, { C.accent[1], C.accent[2], C.accent[3], 1 }, t * 0.22))
        self.track:SetBackdropBorderColor(Mix(C.border, C.accent, t))
    end
    function b:SetChecked(v)
        local new = v and true or false
        local first = (self.checked == nil)
        self.checked = new
        AnimTo(self, new and 1 or 0, first or not self:IsVisible())
    end
    b:SetChecked(false)
    b.hueOff = (btnN * 0.17) % 1
    b.hv = { aCur = 0, aTarget = 0, aApply = function(_, t)
        local r, g, bl = Mix(C.text, { 1, 1, 1, 1 }, t)
        b.text:SetTextColor(r, g, bl, 1)
        local z = KN * (1 + 0.1 * t)
        b.knob:SetSize(z, z)
    end }
    b:SetScript("OnEnter", function(self) AnimTo(self.hv, 1) end)
    b:SetScript("OnLeave", function(self) AnimTo(self.hv, 0) end)
    OnAccent(function() b.aApply(b, b.aCur or 0); b.hv.aApply(b.hv, b.hv.aCur or 0) end)
    return b
end

---------------------------------------------------------------------
-- Formatage
---------------------------------------------------------------------
local COIN_G = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
local COIN_S = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t"
local COIN_C = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"

local function Money(c)
    if not c then return "?" end
    local neg = c < 0
    c = math.floor(math.abs(c) + 0.5)
    local g, sv, cc = math.floor(c / 10000), math.floor(c % 10000 / 100), c % 100
    local t
    if g > 0 then t = string.format("%d%s %02d%s", g, COIN_G, sv, COIN_S)
    elseif sv > 0 then t = string.format("%d%s %02d%s", sv, COIN_S, cc, COIN_C)
    else t = string.format("%d%s", cc, COIN_C) end
    return neg and ("-" .. t) or t
end

local diffColors = { [0] = "ffff9a50", [1] = "ffffe14d", [2] = "ff5fe05f", [3] = "ffd2d2da" }

---------------------------------------------------------------------
-- Colonnes et lignes
---------------------------------------------------------------------
local NAME_X = 30
local ROW_H = 22
local ICON_X, ICON_S = 6, 16
Hooks.SetRowH = function(h, nameX) ROW_H = h; NAME_X = nameX; ICON_X, ICON_S = 10, 24 end
-- r = distance au bord droit, w = largeur. Sans proc (tous les métiers sauf la cuisine),
-- les deux colonnes "proc" disparaissent et les autres s'élargissent.
local COLS = { "name", "cost", "sell", "sellProc", "profit", "profitProc", "roi" }
local LAYOUTS = {
    full = {
        name = { r = 530 }, cost = { r = 440, w = 84 }, sell = { r = 352, w = 84 },
        sellProc = { r = 256, w = 92 }, profit = { r = 160, w = 92 },
        profitProc = { r = 56, w = 100 }, roi = { r = 8, w = 44 },
    },
    simple = {
        name = { r = 356 }, cost = { r = 256, w = 92 }, sell = { r = 160, w = 92 },
        profit = { r = 56, w = 100 }, roi = { r = 8, w = 44 },
    },
}
local HEAD_TITLES = {
    name = "RECETTE", cost = "COÛT", sell = "VENTE", sellProc = "VENTE + PROC",
    profit = "PROFIT", profitProc = "PROFIT + PROC", roi = "ROI",
}
local function CurrentLayout() return state.useProc and LAYOUTS.full or LAYOUTS.simple end
-- Mise en page effective : largeurs par défaut ou personnalisées (DB.colW), calculées de droite à gauche
local COL_GAP = 16
local LINE_SHIFT = 4   -- décale les traits vers la colonne de droite, loin des montants
local function ColLayout()
    local base = CurrentLayout()
    local res, r = {}, 8
    for i = #COLS, 2, -1 do
        local key = COLS[i]
        local b = base[key]
        if b then
            local w = tonumber(DB and DB.colW and DB.colW[key]) or b.w
            res[key] = { r = r, w = w }
            r = r + w + COL_GAP
        end
    end
    res.name = { r = r + 4 }
    return res
end

local function PlaceCol(fs, parent, key)
    local L = ColLayout()[key]
    fs:ClearAllPoints()
    if fs.hit then fs.hit:SetShown(L ~= nil) end
    if not L then fs:Hide(); return end
    fs:Show()
    if key == "name" then
        fs:SetPoint("LEFT", parent, "LEFT", NAME_X, 0)
        fs:SetPoint("RIGHT", parent, "RIGHT", -L.r - (ROUND and 2 or 0), 0)
    else
        fs:SetPoint("RIGHT", parent, "RIGHT", -L.r - (ROUND and 2 or 0), 0)
        fs:SetWidth(L.w)
    end
end

-- Clic gauche : ouvrir la recette dans la fenêtre du métier
local function Chat(msg) print("|cff" .. AccentHex() .. "Etchebest CookMaster|r: " .. msg) end

local function SafeCall(fn, ...)
    if fn then pcall(fn, ...) end
end

local function OpenRecipe(recipeID)
    if not recipeID or not C_TradeSkillUI then return end

    -- La fenêtre du métier doit être ouverte
    if C_TradeSkillUI.IsTradeSkillReady and not C_TradeSkillUI.IsTradeSkillReady() then
        Chat("ouvre d'abord la fenêtre de ton métier.")
        return
    end
    -- La recette doit appartenir au métier actuellement ouvert
    local info = C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(recipeID)
    if not info then
        Chat("cette recette n'appartient pas au métier ouvert. Ouvre le bon métier puis clique sur Actualiser.")
        return
    end

    -- Retire les filtres qui pourraient cacher la recette dans la liste du jeu
    SafeCall(C_TradeSkillUI.SetRecipeItemNameFilter, "")
    SafeCall(C_TradeSkillUI.SetOnlyShowMakeableRecipes, false)
    SafeCall(C_TradeSkillUI.SetOnlyShowSkillUpRecipes, false)
    SafeCall(C_TradeSkillUI.SetOnlyShowFirstCraftRecipes, false)
    SafeCall(C_TradeSkillUI.SetShowLearned, true)
    SafeCall(C_TradeSkillUI.SetShowUnlearned, true)

    -- Laisse le jeu rafraîchir sa liste avant de sélectionner la recette
    C_Timer.After(0.15, function()
        if not C_TradeSkillUI.OpenRecipe then
            Chat("ce client ne permet pas d'ouvrir une recette depuis un addon.")
            return
        end
        local ok, res = pcall(C_TradeSkillUI.OpenRecipe, recipeID)
        if not ok then
            Chat("erreur à l'ouverture de la recette : " .. tostring(res))
        elseif res == false then
            Chat("le jeu a refusé d'ouvrir cette recette.")
        end
    end)
end

-- Maj+clic : lier l'objet dans le chat
local function LinkItem(itemID)
    if not itemID then return end
    local link
    if C_Item and C_Item.GetItemInfo then link = select(2, C_Item.GetItemInfo(itemID)) end
    if not link then
        local n = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
        link = string.format("|cffffffff|Hitem:%d::::::::|h[%s]|h|r", itemID, n or ("objet " .. itemID))
    end
    local insert = (ChatFrameUtil and ChatFrameUtil.InsertLink) or ChatEdit_InsertLink
    if insert then insert(link) end
end

local function ShowTooltip(row)
    local e = row.entry
    if not e then return end
    local N = math.max(1, DB.crafts or 1)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(e.name, 1, 1, 1)
    GameTooltip:AddDoubleLine("Crafts calculés", tostring(N), 0.7, 0.7, 0.7, 1, 1, 1)
    if e.reagents and #e.reagents > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Composants (par craft)", AR())
        local sum = 0
        for _, rg in ipairs(e.reagents) do
            local right, cr, cg, cb
            if rg.unit then
                sum = sum + rg.total
                right = Money(rg.total) .. "  (" .. rg.src .. ")"
                if rg.src == "Marchand" then cr, cg, cb = 0.5, 0.8, 1 else cr, cg, cb = 0.9, 0.9, 0.9 end
            else
                right, cr, cg, cb = "prix introuvable", 1, 0.4, 0.4
            end
            GameTooltip:AddDoubleLine(rg.qty .. "× " .. ItemName(rg.itemID), right, 1, 1, 1, cr, cg, cb)
            if rg.ah and rg.vendor then
                GameTooltip:AddLine(string.format("    Marchand %s · HV %s  -  moins cher : %s",
                    Money(rg.vendor * rg.qty), Money(rg.ah * rg.qty), rg.src), 0.55, 0.55, 0.6)
            end
        end
        if N > 1 then
            GameTooltip:AddDoubleLine("Composants × " .. N .. " crafts", Money(sum * N), 0.7, 0.7, 0.7, 1, 1, 1)
        end
        for _, st in ipairs(e.stations or {}) do
            local lbl = st.name .. " (poste, compté 1 fois)"
            GameTooltip:AddDoubleLine(lbl, st.charge and Money(st.charge) or "prix introuvable",
                0.6, 0.7, 0.85, 0.9, 0.9, 0.9)
        end
        GameTooltip:AddLine(" ")
    end
    if N > 1 then GameTooltip:AddDoubleLine("Coût total (" .. N .. " crafts)", Money(e.cost), 0.7, 0.7, 0.7, 1, 1, 1) end
    GameTooltip:AddDoubleLine(N > 1 and "Coût moyen par craft" or "Coût par craft", Money(e.unitCost), 0.7, 0.7, 0.7, 1, 1, 1)
    GameTooltip:AddDoubleLine("Objets par craft", string.format("%.2f", e.baseQty), 0.7, 0.7, 0.7, 1, 1, 1)
    if state.isCooking then
        GameTooltip:AddDoubleLine("Avec proc", string.format("%.2f", e.baseQty * (1 + DB.cordonChance)),
            0.7, 0.7, 0.7, 0.4, 1, 0.4)
    end
    if e.sold then
        GameTooltip:AddDoubleLine("Vendus / jour (région)", string.format("%.1f", e.sold), 0.7, 0.7, 0.7, 1, 1, 1)
    end
    if e.stations and #e.stations > 0 then
        GameTooltip:AddLine("Poste de travail requis : son prix est ajouté une seule fois au coût, quel que soit le nombre de crafts.", 0.6, 0.7, 0.85, true)
    end
    local adv = e.itemID and Advice(e.itemID)
    if adv then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Journal (coût réel)", AR())
        GameTooltip:AddDoubleLine("Coût réel par unité", Money(adv.unit), 0.7, 0.7, 0.7, 1, 1, 1)
        GameTooltip:AddDoubleLine("Seuil de rentabilité", Money(adv.be), 0.7, 0.7, 0.7, 1, 1, 1)
        GameTooltip:AddDoubleLine("Prix conseillé (+" .. (DB.logMargin or 10) .. " %)", Money(adv.rec), 0.7, 0.7, 0.7, AR())
    end
    if e.missing then
        GameTooltip:AddLine("Un ou plusieurs prix sont introuvables.", 1, 0.5, 0.3)
    end
    GameTooltip:AddLine("Clic : ouvrir la recette (ou chercher composants + objet si l'HV est ouvert)  ·  Maj+clic : lier  ·  Clic droit : ajouter à la liste de courses", 0.5, 0.5, 0.56, true)
    GameTooltip:Show()
end

local function GetRow(i)
    if rows[i] then return rows[i] end
    local r = CreateFrame("Button", nil, frame.content)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", frame.content, "TOPLEFT", 0, -(i - 1) * ROW_H)
    r:SetPoint("TOPRIGHT", frame.content, "TOPRIGHT", 0, -(i - 1) * ROW_H)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()
    r.bg:SetColorTexture(unpack(i % 2 == 0 and C.zebra or { 0, 0, 0, 0 }))
    r.sep = r:CreateTexture(nil, "BACKGROUND")
    r.sep:SetColorTexture(C.border[1], C.border[2], C.border[3], 0.45)
    Tint(r.sep, "border", 0.45)
    r.sep:Hide()
    r.sep:SetPoint("BOTTOMLEFT", ROUND and NAME_X - 4 or 0, 0); r.sep:SetPoint("BOTTOMRIGHT"); r.sep:SetHeight(1)
    r.sep:Hide()   -- pas de lignes horizontales entre les recettes
    r.hl = r:CreateTexture(nil, "BACKGROUND", nil, 1)
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(unpack(C.hover))
    OnAccent(function() r.hl:SetColorTexture(unpack(C.hover)) end)
    r.hl:SetAlpha(0)
    if ROUND then   -- Polestar : chaque recette est une carte arrondie
        r.bg:Hide()
        r.hl:Hide()
        r.hl = RoundTex(r, "s", false, -6)
        r.hl:ClearAllPoints(); r.hl:SetPoint("TOPLEFT", 0, -2); r.hl:SetPoint("BOTTOMRIGHT", 0, 2)
        local rawAlpha = r.hl.SetAlpha
        r.hl.SetColorTexture = function(self, a, b, c, d)   -- l'opacité du survol = d x niveau d'animation
            self.baseA = d or 1
            self:SetVertexColor(a, b, c, 1)
            rawAlpha(self, (self.fade or 0) * self.baseA)
        end
        r.hl.SetAlpha = function(self, t) self.fade = t; rawAlpha(self, t * (self.baseA or 1)) end
        r.hl:SetColorTexture(unpack(C.hover))
        r.hl:SetAlpha(0)
        r.card = RoundTex(r, "s", false, -7)
        r.card:ClearAllPoints(); r.card:SetPoint("TOPLEFT", 0, -2); r.card:SetPoint("BOTTOMRIGHT", 0, 2)
        r.hueOff = (i * 0.07) % 1
        if Hooks.fx then   -- un seul panneau, lignes à peine alternées
            for _, t in ipairs({ r.hl, r.card }) do t:ClearAllPoints(); t:SetAllPoints(r) end
        end
        local function CardColor()
            if Hooks.fx then   -- opacité en dernier
                local c = DB.rainbow and AccFor(r) or { 1, 1, 1 }
                r.card:SetVertexColor(c[1], c[2], c[3], 1)
                r.card:SetAlpha(DB.rainbow and (i % 2 == 0 and 0.11 or 0.05) or (i % 2 == 0 and 0.03 or 0))
                return
            end
            local cr, cg, cb = C.panel[1], C.panel[2], C.panel[3]
            if DB.rainbow then cr, cg, cb = Mix(C.panel, AccFor(r), 0.16) end
            r.card:SetVertexColor(cr, cg, cb, 1)
        end
        CardColor(); OnAccent(CardColor)
    end
    r.bar = r:CreateTexture(nil, "OVERLAY")
    r.bar:SetColorTexture(AR())
    r.bar:SetPoint("TOPLEFT"); r.bar:SetPoint("BOTTOMLEFT"); r.bar:SetWidth(1)
    r.bar:SetAlpha(0)
    if ROUND then r.bar:Hide() end
    r.aCur, r.aTarget = 0, 0
    r.hueOff = (i * 0.07) % 1
    r.aApply = function(self, t)
        if DB.rainbow then
            local c = AccFor(self)
            self.hl:SetColorTexture(c[1], c[2], c[3], 0.16)
            self.bar:SetColorTexture(c[1], c[2], c[3], 1)
        else
            self.hl:SetColorTexture(unpack(C.hover))
            self.bar:SetColorTexture(AR())
        end
        self.hl:SetAlpha(t)
        self.bar:SetAlpha(t)
        self.bar:SetWidth(1 + t * 2)
        self.icon:ClearAllPoints()
        self.icon:SetPoint("LEFT", ICON_X + (ROUND and 0 or t * 2), 0)
        if ROUND then local z = ICON_S * (1 + 0.1 * t); self.icon:SetSize(z, z) end
    end

    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(ICON_S, ICON_S)
    r.icon:SetPoint("LEFT", ICON_X, 0)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    if ROUND and not Hooks.fx and r.CreateMaskTexture then   -- icône du jeu, forme arrondie façon iOS
        local ok = pcall(function()
            local m = r:CreateMaskTexture()
            m:SetTexture(MEDIA .. "mask.tga", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            m:SetAllPoints(r.icon)
            r.icon:AddMaskTexture(m)
            r.iconMask = m
        end)
    end

    r.f = {}
    for _, key in ipairs(COLS) do
        local fs = Label(r, 11, C.text, key == "name" and "LEFT" or "RIGHT")
        if key ~= "name" then SetFontSafe(fs, 11, "", "num") end
        fs:SetWordWrap(false)
        PlaceCol(fs, r, key)
        r.f[key] = fs
    end
    r:SetScript("OnEnter", function(self) AnimTo(self, 1); ShowTooltip(self) end)
    r:SetScript("OnLeave", function(self) AnimTo(self, 0); GameTooltip:Hide() end)
    r:SetScript("OnClick", function(self, button)
        if not self.entry then return end
        if button == "RightButton" then
            if _G.EtchebestShopAdd then _G.EtchebestShopAdd(self.entry) end
            return
        end
        if IsShiftKeyDown() then
            LinkItem(self.entry.itemID)
        else
            -- HV ouvert : on cherche les composants + le plat dans Auctionator
            if _G.EtchebestRecipeSearch and _G.EtchebestRecipeSearch(self.entry) then return end
            OpenRecipe(self.entry.recipeID)
        end
    end)
    OnAccent(function() r.bar:SetColorTexture(AR()); r.aApply(r, r.aCur or 0) end)
    rows[i] = r
    return r
end


local function UpdateHeads()
    if not frame or not frame.headFS then return end
    for key, fs in pairs(frame.headFS) do
        local active = (state.sortKey == key)
        fs:SetText(HEAD_TITLES[key])
        local h = fs.hit
        if h then
            h.sorted = active
            h.aApply(h, h.aCur or 0)
            if not h.arrow then
                h.arrow = h:CreateTexture(nil, "OVERLAY")
                h.arrow:SetTexture(MEDIA .. "arrow.tga")
                h.arrow:SetSize(9, 9)
            end
            if active then
                local w = fs:GetStringWidth() or 0
                h.arrow:ClearAllPoints()
                if key == "name" then h.arrow:SetPoint("LEFT", fs, "LEFT", w + 5, 0)
                else h.arrow:SetPoint("RIGHT", fs, "RIGHT", -(w + 5), 0) end
                if state.sortDescEff then h.arrow:SetTexCoord(0, 1, 0, 1) else h.arrow:SetTexCoord(0, 1, 1, 0) end
                h.arrow:SetVertexColor(AR())
                h.arrow:Show()
            else
                h.arrow:Hide()
            end
        end
    end
end

-- Clic sur un titre de colonne : trie, un second clic inverse le sens
local function SortBy(key)
    if state.sortKey == key then
        DB.sortDesc = not state.sortDescEff
    else
        DB.sortDesc = not (key == "name" or key == "cost")
    end
    DB.sortBy = key
    state.stagger = true
    Refresh()
end

local function UpdateScrollbar()
    local max = math.max(0, frame.content:GetHeight() - frame.scroll:GetHeight())
    frame.bar:SetMinMaxValues(0, max)
    frame.bar:SetShown(max > 0)
end

local function Profit(v)
    if not v then return "" end
    local col = v >= 0 and "ff4ade80" or "fff87171"
    return "|c" .. col .. Money(v) .. "|r"
end

local function Dim(text) return "|cff5a5a64" .. text .. "|r" end

local function StationTag(e)
    if not e.stations or #e.stations == 0 then return "" end
    local n = {}
    for _, st in ipairs(e.stations) do n[#n + 1] = st.name:lower() end
    return "  |cff8fa3b8[" .. table.concat(n, ", ") .. "]|r"
end

Refresh = function()
    if not frame or not frame:IsShown() then return end
    Hooks.LayoutTabs()
    if DB.tab == "de" and not Hooks.IsEnchanter() then Hooks.SetTab("list"); return end
    if Hooks.UpdateScan then Hooks.UpdateScan() end

    frame.chkUnl:SetChecked(DB.showUnlearned)
    frame.chkShop:SetChecked(DB.showShop ~= false)
    if DB.tab == "options" then
        if frame.RefreshOptions then frame.RefreshOptions() end
        return
    elseif DB.tab == "journal" then
        if frame.RefreshJournal then frame.RefreshJournal() end
        return
    elseif DB.tab == "de" then
        Hooks.RefreshDez()
        return
    end

    if Hooks.LayoutSources then Hooks.LayoutSources() end
    frame.chkProc:SetChecked(DB.cordon)
    frame.chkUnl:SetChecked(DB.showUnlearned)
    frame.chkProc.text:SetText(string.format("Proc Cordon bleu (x%.2f)", 1 + DB.cordonChance))
    if not frame.crafts:HasFocus() then frame.crafts:SetText(tostring(DB.crafts)) end
    if not frame.minSold:HasFocus() then frame.minSold:SetText(tostring(DB.minSold)) end

    local list = Compute()
    UpdateHeads()
    state.list = list
    frame.empty:SetShown(#list == 0)

    -- Adaptation au métier : case proc et colonnes proc réservées à la cuisine
    local cooking = state.isCooking and true or false
    frame.chkProc:SetShown(cooking)
    frame.lblCrafts:ClearAllPoints()
    if cooking then frame.lblCrafts:SetPoint("LEFT", frame.chkProc, "RIGHT", 16, 0)
    else frame.lblCrafts:SetPoint("LEFT", frame.lastSrcBtn or frame.btnAuc, "RIGHT", 20, 0) end
    frame.sub:SetText(state.profName and ("· " .. state.profName) or "la rentabilité à la carte")
    local fullLayout = state.useProc and true or false
    if state.layoutCooking ~= fullLayout then
        state.layoutCooking = fullLayout
        for key, fs in pairs(frame.headFS) do PlaceCol(fs, frame.head, key) end
        for _, row in ipairs(rows) do
            for key, fs in pairs(row.f) do PlaceCol(fs, row, key) end
        end
        if Hooks.PlaceHandles then Hooks.PlaceHandles() end
    end

    for i, e in ipairs(list) do
        local r = GetRow(i)
        r.entry = e
        r:Show()
        if state.stagger and i <= 18 then FadeIn(r, (i - 1) * 0.022) end
        r.icon:SetTexture(e.icon)
        local f = r.f
        f.name:SetText("|c" .. (diffColors[e.diff or -1] or "fff0f0f5") .. e.name .. "|r" ..
            StationTag(e) ..
            (e.learned and "" or "  |cff7a7a85[non apprise]|r"))
        f.cost:SetText(e.missing and Dim(Money(e.cost)) or Money(e.cost))
        f.sell:SetText(Money(e.sell))
        if e.missing then
            f.sellProc:SetText(DB.cordon and Money(e.sellProc) or Dim("—"))
            f.profit:SetText(Dim("prix manquant"))
            f.profitProc:SetText("")
            f.roi:SetText("")
        else
            f.sellProc:SetText(DB.cordon and Money(e.sellProc) or Dim("—"))
            f.profit:SetText(Profit(e.profit))
            f.profitProc:SetText(DB.cordon and Profit(e.profitProc) or Dim("—"))
            f.roi:SetText(e.roi and ("|cff9ca3af" .. string.format("%d%%", math.floor(e.roi + 0.5)) .. "|r") or "")
        end
    end
    for i = #list + 1, #rows do rows[i]:Hide() end
    state.stagger = false
    frame.content:SetHeight(math.max(1, #list * ROW_H))

    local info = string.format("Calcul pour %d craft%s · commission HV %d %%",
        DB.crafts, DB.crafts > 1 and "s" or "", (DB.ahCut or 5))
    if DB.minSold > 0 then
        if TSM_API then
            info = info .. string.format(" · filtre : min. %d vendus/jour (%d masquée%s)",
                DB.minSold, state.hidden or 0, (state.hidden or 0) > 1 and "s" or "")
        else
            info = info .. " · filtre ignoré (TSM absent)"
        end
    end
    if (state.hiddenFilter or 0) > 0 then
        info = info .. string.format(" · %d masquée%s par les filtres", state.hiddenFilter, state.hiddenFilter > 1 and "s" or "")
    end
    local parts = {}
    for _, st in pairs(state.stations or {}) do
        if st.used then parts[#parts + 1] = st end
    end
    table.sort(parts, function(x, y) return x.name < y.name end)
    state.infoParts = parts
    if #parts > 0 then
        info = info .. string.format(" · %d poste%s de travail (survole)", #parts, #parts > 1 and "s" or "")
    end
    frame.info:SetText(info)
    C_Timer.After(0, UpdateScrollbar)
end

---------------------------------------------------------------------
-- Fenêtre principale
---------------------------------------------------------------------
---------------------------------------------------------------------
-- Apparence et onglets
---------------------------------------------------------------------
local function ApplyAppearance()
    if not frame then return end
    local sc = math.max(60, math.min(160, tonumber(DB.scale) or 100)) / 100
    frame:SetScale(sc)
    if Hooks.PlaceHandles then Hooks.PlaceHandles() end
    if frame.scaleSlider then frame.scaleSlider:SetValue(sc * 100) end
    local a = math.max(0.4, math.min(1, (tonumber(DB.opacity) or 97) / 100))
    frame:SetBackdropColor(C.bg[1], C.bg[2], C.bg[3], a)
    local sp = _G.EtchebestCookMasterShop
    if sp then sp:SetBackdropColor(C.bg[1], C.bg[2], C.bg[3], a) end
end
Hooks.ApplyAppearance = ApplyAppearance

local tabN = 0
-- Peint une texture : couleur d'abord, opacité EN DERNIER (SetVertexColor peut réécrire l'alpha sur ce client)
local function PaintTex(tex, r, g, b, a)
    tex:SetVertexColor(r, g, b, 1)
    tex:SetAlpha(a)
end

-- Couleurs d'un onglet arrondi selon son état t : 0 repos, 0.45 survol, 1 sélectionné
local function RoundTabLook(tab, t)
    local acc = AccFor(tab)
    local k = math.max(0, math.min(1, (t - 0.45) / 0.55))          -- 0 = survol, 1 = sélectionné
    local hr, hg, hb = Mix(C.panel, { 1, 1, 1, 1 }, 0.30)           -- pastille de survol
    local sr, sg, sb = Mix(C.panel, acc, 0.78)                      -- pastille sélectionnée (couleur du thème)
    local lum = 0.2126 * sr + 0.7152 * sg + 0.0722 * sb
    if lum > 0.46 then local f = 0.46 / lum; sr, sg, sb = sr * f, sg * f, sb * f end   -- jamais trop claire : texte toujours blanc
    local pr, pg, pb = hr + (sr - hr) * k, hg + (sg - hg) * k, hb + (sb - hb) * k
    local alpha = math.min(1, t * 1.5)
    local cr, cg, cb = Mix(C.chalk, { 1, 1, 1, 1 }, math.min(1, t * 2))   -- texte : gris -> blanc
    return pr, pg, pb, alpha, cr, cg, cb
end

local function MakeTab(parent, text)
    tabN = tabN + 1
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(24)
    b.hueOff = (tabN * 0.21) % 1
    b.text = Label(b, 12, C.chalk, "CENTER")
    b.text:SetPoint("CENTER", 0, 1)
    b.text:SetText(text)
    local w = b.text:GetStringWidth() + 26
    b:SetWidth(w)
    b.line = b:CreateTexture(nil, "OVERLAY")
    b.line:SetColorTexture(AR())
    b.line:SetPoint("BOTTOM"); b.line:SetHeight(2); b.line:SetWidth(1)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints(); b.bg:SetColorTexture(1, 1, 1, 1); b.bg:SetAlpha(0)
    if ROUND then
        b.line:Hide(); b.bg:Hide()
        b.pill = RoundTex(b, "s", false, -6)
        PaintTex(b.pill, 1, 1, 1, 0)
    end
    if Hooks.fx then   -- onglet souligné, avec une lueur qui monte du trait
        b:SetHeight(30)
        b.pill:Hide(); b.bg:Show(); b.line:Show()
        b.text:SetPoint("CENTER", 0, 0)
        b.glow = b:CreateTexture(nil, "BACKGROUND", nil, 2)
        b.glow:SetTexture(MEDIA .. "rise.tga"); b.glow:SetAllPoints()
        b.line:SetTexture(FLAT); b.line:ClearAllPoints()
        b.line:SetPoint("BOTTOMLEFT"); b.line:SetPoint("BOTTOMRIGHT")
        b.bg:SetTexture(FLAT)
    end
    b.aCur, b.aTarget = 0, 0
    b.aApply = function(self, t)
        if Hooks.fx then
            local a, k = AccFor(self), math.max(0, math.min(1, (t - 0.45) / 0.55))   -- 0 = survol, 1 = sélectionné
            PaintTex(self.line, a[1], a[2], a[3], k)
            PaintTex(self.glow, a[1], a[2], a[3], 0.22 * k)
            PaintTex(self.bg, 1, 1, 1, 0.05 * math.min(1, t / 0.45) * (1 - k))
            local r, g, bl = Mix(C.chalk, { 1, 1, 1, 1 }, math.min(1, t * 2))
            self.text:SetTextColor(r, g, bl, 1)
            return
        end
        if ROUND then
            local pr, pg, pb, pa, cr, cg, cb = RoundTabLook(self, t)
            PaintTex(self.pill, pr, pg, pb, pa)
            self.text:SetTextColor(cr, cg, cb, 1)
            return
        end
        self.line:SetWidth(math.max(1, t * w))
        self.line:SetAlpha(math.min(1, t * 1.6))
        self.bg:SetAlpha(0.07 * math.min(1, t))
        local r, g, bl = Mix(C.chalk, { 1, 1, 1, 1 }, math.min(1, t))
        self.text:SetTextColor(r, g, bl, 1)
    end
    function b:SetActive(a)
        self.active = a and true or false
        AnimTo(self, self.active and 1 or 0)
    end
    b:SetScript("OnEnter", function(self) if not self.active then AnimTo(self, 0.45) end end)
    b:SetScript("OnLeave", function(self) if not self.active then AnimTo(self, 0) end end)
    OnAccent(function() if not Hooks.fx then b.line:SetColorTexture(AR()) end; b.aApply(b, b.aCur or 0) end)
    b.aApply(b, 0)   -- état de départ : AnimTo ne repeint pas un onglet déjà au repos
    return b
end

-- L'onglet Désenchantement n'existe que pour un enchanteur ; les suivants se décalent
Hooks.IsEnchanter = function()
    if not (GetProfessions and GetProfessionInfo) then return false end
    for _, i in pairs({ GetProfessions() }) do
        if select(7, GetProfessionInfo(i)) == 333 then return true end
    end
    return false
end
Hooks.LayoutTabs = function()
    if not frame or not frame.tabOrder then return end
    local ench = Hooks.IsEnchanter()
    if ench == frame.tabEnch then return end
    frame.tabEnch = ench
    local x = frame.tabX
    for _, k in ipairs(frame.tabOrder) do
        local tb = frame.tabs[k]
        local on = k ~= "de" or ench
        tb:SetShown(on)
        if on then
            tb:ClearAllPoints(); tb:SetPoint("TOPLEFT", x, Hooks.fx and -61 or -58)
            x = x + tb:GetWidth() + (ROUND and 2 or 6)
        end
    end
    if frame.seg then frame.seg:SetWidth(x - 14) end
end

local function SetTab(key, animate)
    if key ~= "options" and key ~= "journal" and not (key == "de" and Hooks.IsEnchanter()) then key = "list" end
    DB.tab = key
    for k, t in pairs(frame.tabs) do t:SetActive(k == key) end
    if animate then state.stagger = true end
    for _, w in ipairs(frame.listWidgets) do w:SetShown(key == "list") end
    frame.optSF:SetShown(key == "options")
    frame.jv:SetShown(key == "journal")
    if frame.dv then frame.dv:SetShown(key == "de") end
    if key == "options" and not state.stations then Compute() end
    Refresh()
    if animate then
        if key == "options" then FadeIn(frame.optSF) elseif key == "journal" then FadeIn(frame.jv) elseif key == "de" then FadeIn(frame.dv) end
    end
end
Hooks.SetTab = SetTab

---------------------------------------------------------------------
-- Onglet Options
---------------------------------------------------------------------
local TSM_PRESETS = {
    { "Prix min", "DBMinBuyout" },
    { "Moyenne marché", "DBMarket" },
    { "Historique", "DBHistorical" },
    { "Moyenne région", "DBRegionMarketAvg" },
    { "Min région", "DBRegionMinBuyoutAvg" },
}
local ACCENTS = {
    { "Orange", "f09840" }, { "Pêche", "e3b08c" }, { "Turquoise", "0cd29f" }, { "Bleu", "3b9cff" }, { "Violet", "a371f7" },
    { "Rose", "f472b6" }, { "Orange", "f59e0b" }, { "Rouge", "ef4444" },
}
local OPTION_KEYS = {
    "source", "tsmBuy", "tsmSell", "useVendor", "ahCut", "sellAdjust", "cordon", "cordonChance", "procMode",
    "useStations", "minSold", "deQ2", "deQ3", "deQ4", "deOnly", "deMinSold", "deMargin", "deMaxPrice", "deBudget", "minProfit", "minRoi", "hideLoss", "hideMissing", "onlyCraftable",
    "showUnlearned", "sortBy", "sortDesc", "logMargin", "logBuy", "logAll", "logCrafts", "animations", "theme", "minimapHide", "dockTrade", "dockAH", "shopOwned", "shopBank", "showShop", "scale", "opacity",
}

local function ResetOptions()
    for _, k in ipairs(OPTION_KEYS) do
        if DEFAULTS[k] ~= nil then DB[k] = DEFAULTS[k] end
    end
    DB.accent = nil
    DB.colW = {}
    DB.rainbow = false
end

local function HexToRGB(hex)
    local h = tostring(hex or ""):lower():match("^#?(%x%x%x%x%x%x)$")
    if not h then return nil end
    return tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255
end

local function BuildOptions()
    local sf = CreateFrame("ScrollFrame", nil, frame)
    sf:SetPoint("TOPLEFT", 16, -96)
    sf:SetPoint("BOTTOMRIGHT", -26, 14)
    local content = CreateFrame("Frame", nil, sf)
    content:SetSize(700, 10)
    sf:SetScrollChild(content)
    sf:SetScript("OnSizeChanged", function(_, w) content:SetWidth(math.max(1, w)) end)
    frame.optSF, frame.optContent = sf, content
    sf:Hide()

    local refreshers, y = {}, 0
    local function RefreshAll() for _, fn in ipairs(refreshers) do fn() end end
    local function OnRefresh(fn) refreshers[#refreshers + 1] = fn end

    local function Section(title)
        y = y + 10
        local fs = Label(content, 10, C.accent, "LEFT")
        SetFontSafe(fs, 10, "", "title")
        OnAccent(function() fs:SetTextColor(unpack(C.accent)) end)
        fs:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -y)
        fs:SetText(title:upper())
        local line = content:CreateTexture(nil, "ARTWORK")
        line:SetColorTexture(unpack(C.border)); Tint(line, "border")
        line:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(y + 16))
        line:SetPoint("TOPRIGHT", content, "TOPRIGHT", -8, -(y + 16))
        line:SetHeight(1)
        y = y + 26
    end

    -- libellé + description (sur une ligne, tronquée avant la zone du contrôle)
    local function RowLabel(label, desc, rowY, reserve, fullH)
        local card = content:CreateTexture(nil, "BACKGROUND")
        card:SetColorTexture(C.panel[1], C.panel[2], C.panel[3], 0.9)
        Tint(card, "panel", 0.9)
        if Hooks.fx then
            card:Hide()
            card = RoundTex(content, "s", false, 0)
            card:ClearAllPoints()
            local cd = card
            local function P() cd:SetVertexColor(C.card[1], C.card[2], C.card[3], 1) end
            P(); OnAccent(P)
        end
        card:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(rowY - 3))
        card:SetPoint("TOPRIGHT", content, "TOPRIGHT", -8, -(rowY - 3))
        local l = Label(content, 11, C.text, "LEFT")
        l:SetPoint("TOPLEFT", content, "TOPLEFT", 8, -rowY)
        l:SetText(label)
        local h = 16
        if desc and desc ~= "" then
            local d = Label(content, 10, C.muted, "LEFT")
            d:SetPoint("TOPLEFT", content, "TOPLEFT", 8, -(rowY + 15))
            d:SetPoint("RIGHT", content, "RIGHT", -(reserve or 200), 0)
            d:SetWordWrap(false)
            d:SetText(desc)
            h = 30
        end
        card:SetHeight(fullH or (math.max(h, 28) + 2))
        return h
    end

    local function StyleEdit(eb)
        SetFontSafe(eb, 12)
        eb:SetJustifyH("CENTER")
        eb:SetTextColor(unpack(C.text))
        eb:SetAutoFocus(false)
        eb:SetTextInsets(4, 4, 0, 0)
        Skin(eb, C.panel, C.border); HoverEdit(eb)
    end

    -- valide à la touche Entrée ou quand on quitte le champ (Échap annule)
    local function Commit(eb, fn)
        eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
        eb:SetScript("OnEscapePressed", function(self) self.cancel = true; self:ClearFocus() end)
        eb:SetScript("OnEditFocusGained", function(self)
            self:SetBackdropBorderColor(unpack(C.accent)); self:HighlightText()
        end)
        eb:SetScript("OnEditFocusLost", function(self)
            self:SetBackdropBorderColor(unpack(C.border))
            if self.cancel then self.cancel = nil else fn(self:GetText()) end
            RefreshAll()
        end)
    end

    local function Toggle(label, desc, get, set)
        local h = RowLabel(label, desc, y, 80)
        local c = Checkbox(content, "")
        c:SetPoint("TOPRIGHT", content, "TOPRIGHT", -12, -(y + 2))
        c:SetScript("OnClick", function() set(not get()); RefreshAll() end)
        OnRefresh(function() c:SetChecked(get() and true or false) end)
        y = y + math.max(h, 26) + 6
    end

    local function Number(label, desc, get, set, minv, maxv)
        local h = RowLabel(label, desc, y, 100)
        local eb = CreateFrame("EditBox", nil, content, "BackdropTemplate")
        eb:SetSize(64, 24)
        eb:SetPoint("TOPRIGHT", content, "TOPRIGHT", -12, -y)
        eb:SetNumeric(true); eb:SetMaxLetters(6)
        StyleEdit(eb)
        Commit(eb, function(txt)
            local n = tonumber(txt)
            if not n then return end
            if minv and n < minv then n = minv end
            if maxv and n > maxv then n = maxv end
            set(n)
        end)
        OnRefresh(function() if not eb:HasFocus() then eb:SetText(tostring(get())) end end)
        y = y + math.max(h, 28) + 6
    end

    local function TextRow(label, desc, get, set)
        local h = RowLabel(label, desc, y, 290)
        local eb = CreateFrame("EditBox", nil, content, "BackdropTemplate")
        eb:SetSize(220, 24)
        eb:SetPoint("TOPRIGHT", content, "TOPRIGHT", -12, -y)
        eb:SetMaxLetters(200)
        StyleEdit(eb)
        Commit(eb, function(txt) set(txt) end)
        OnRefresh(function() if not eb:HasFocus() then eb:SetText(tostring(get() or "")) end end)
        y = y + math.max(h, 28) + 6
    end

    -- libellé, puis une rangée de boutons collés (choix unique)
    local function Segmented(label, desc, choices, get, set)
        local hh = (desc and desc ~= "") and 30 or 16
        local h = RowLabel(label, desc, y, 20, hh + 36)
        local row = y + h + 4
        local btns, x = {}, 8
        for _, ch in ipairs(choices) do
            local b = FlatButton(content, 64, 24, ch[1])
            b:SetWidth(math.max(64, b.text:GetStringWidth() + 26))
            b:SetPoint("TOPLEFT", content, "TOPLEFT", x, -row)
            x = x + b:GetWidth() - 1
            b.value = ch[2]
            b:SetScript("OnClick", function() set(ch[2]); RefreshAll() end)
            btns[#btns + 1] = b
        end
        OnRefresh(function() for _, b in ipairs(btns) do b:SetActive(b.value == get()) end end)
        y = row + 24 + 12
    end

    local function ButtonRow(label, desc, text, onclick, w)
        local h = RowLabel(label, desc, y, (w or 150) + 30)
        local b = FlatButton(content, w or 150, 24, text)
        b:SetPoint("TOPRIGHT", content, "TOPRIGHT", -12, -y)
        b:SetScript("OnClick", onclick)
        y = y + math.max(h, 28) + 6
    end

    local function Gold(get) return get() end

    -- ================= PRIX =================
    Section("Prix")
    if not TSM_API then
        RowLabel("TSM n'est pas détecté", "Les choix de prix TSM ci-dessous seront sans effet", y, 20)
        y = y + 34
    end
    local presets = {}
    for _, pr in ipairs(TSM_PRESETS) do presets[#presets + 1] = { pr[1], pr[2] } end
    Segmented("TSM : prix d'achat des composants", "Prix TSM utilisé pour les ingrédients et les postes",
        presets, function() return DB.tsmBuy end, function(v) DB.tsmBuy = v end)
    Segmented("TSM : prix de vente des objets", "Prix TSM utilisé pour estimer la vente",
        presets, function() return DB.tsmSell end, function(v) DB.tsmSell = v end)
    Number("Marge de sécurité sur la vente (%)", "Retire X % du prix de vente estimé (sous-cotation)",
        function() return DB.sellAdjust or 0 end, function(n) DB.sellAdjust = n end, 0, 90)
    Toggle("Utiliser les prix marchands (PNJ)", "Compare avec l'HV et retient le moins cher",
        function() return DB.useVendor ~= false end, function(v) DB.useVendor = v end)

    -- ================= CALCUL =================
    Section("Calcul")
    Number("Commission de l'hôtel des ventes (%)", "Retirée du prix de vente (5 % par défaut)",
        function() return DB.ahCut or 5 end, function(n) DB.ahCut = n end, 0, 50)
    Segmented("Proc de la cuisine (Cordon bleu)", "Auto = actif seulement en cuisine",
        { { "Auto", "auto" }, { "Toujours", "on" }, { "Jamais", "off" } },
        function() return DB.procMode end, function(v) DB.procMode = v end)
    Number("Chance du proc Cordon bleu (%)", "50 % au rang 5/5 du talent héritage",
        function() return math.floor((DB.cordonChance or 0.5) * 100 + 0.5) end,
        function(n) DB.cordonChance = n / 100 end, 0, 100)
    Toggle("Compter les postes de travail", "Four en fer, forge arcanique... ajoutés une fois au coût",
        function() return DB.useStations ~= false end, function(v) DB.useStations = v end)

    -- ================= FILTRES =================
    Section("Filtres")
    Number("Profit minimum (en or)", "Masque les recettes sous ce profit net",
        function() return DB.minProfit or 0 end, function(n) DB.minProfit = n end, 0, 999999)
    Number("ROI minimum (%)", "Masque les recettes dont le retour sur coût est plus faible",
        function() return DB.minRoi or 0 end, function(n) DB.minRoi = n end, 0, 99999)
    Toggle("Masquer les recettes non rentables", "Cache celles dont le profit est négatif",
        function() return DB.hideLoss end, function(v) DB.hideLoss = v end)
    Toggle("Masquer les prix manquants", "Cache les recettes dont un prix est introuvable",
        function() return DB.hideMissing end, function(v) DB.hideMissing = v end)
    Toggle("Seulement ce que je peux fabriquer", "D'après mes sacs (et ma banque) pour le nombre de crafts",
        function() return DB.onlyCraftable end, function(v) DB.onlyCraftable = v end)


    -- ================= LISTE DE COURSES =================
    Section("Liste de courses")
    Toggle("Retirer ce que je possède déjà", "Décompte les objets de mes sacs",
        function() return DB.shopOwned ~= false end,
        function(v) DB.shopOwned = v; Hooks.ShopRefresh() end)
    Toggle("Compter aussi ma banque", "Inclut la banque dans ce que je possède",
        function() return DB.shopBank ~= false end,
        function(v) DB.shopBank = v; Hooks.ShopRefresh() end)

    -- ================= INTERFACE =================
    Section("Journal")
    Segmented("Détection des achats", "HV direct : au clic sur Acheter · Courrier : à la lecture de la facture",
        { { "HV direct", "hv" }, { "Courrier", "mail" }, { "Manuel", "off" } },
        function() return DB.logBuy end, function(v) DB.logBuy = v end)
    Toggle("Enregistrer les crafts", "Chaque fabrication consomme le stock acheté au coût réel",
        function() return DB.logCrafts ~= false end, function(v) DB.logCrafts = v end)
    Toggle("Journaliser tous les achats", "Sinon seuls les composants de tes recettes sont suivis",
        function() return DB.logAll end, function(v) DB.logAll = v end)

    Section("Interface")
    Toggle("Bouton de la minimap", "Clic gauche : ouvrir · clic droit : options · glisser pour le déplacer",
        function() return not DB.minimapHide end, function(v) DB.minimapHide = not v; Hooks.MinimapApply() end)
    Segmented("Onglet dans la fenêtre du métier", "Remplace l'ancien bouton : discret, en haut à gauche",
        { { "Dans la barre", "in" }, { "Au-dessus", "above" } },
        function() return DB.dockTrade end, function(v) DB.dockTrade = v; Hooks.DockApply() end)
    Segmented("Onglet sur l'hôtel des ventes", "Petit onglet en haut à gauche de la fenêtre",
        { { "Au-dessus", "above" }, { "Dans la barre", "in" } },
        function() return DB.dockAH end, function(v) DB.dockAH = v; Hooks.DockApply() end)
    Toggle("Animations au survol", "Fondus sur les boutons, lignes, onglets et interrupteurs",
        function() return DB.animations ~= false end, function(v) DB.animations = v end)
    Number("Opacité du fond (%)", "De 40 à 100",
        function() return DB.opacity or 97 end, function(n) DB.opacity = n; ApplyAppearance() end, 40, 100)

    ButtonRow("Réinitialiser les options", "Remet tous les réglages par défaut (Maj + clic)", "Réinitialiser",
        function()
            if not IsShiftKeyDown() then Chat("maintiens Maj en cliquant pour confirmer la réinitialisation."); return end
            ResetOptions(); Hooks.SetAccent(nil); ApplyAppearance(); Hooks.ShopApply(); RefreshAll()
            Chat("options réinitialisées.")
        end, 110)

    -- ================= DÉBOGAGE =================
    Section("Débogage")
    ButtonRow("Rapport de débogage", "Ouvre un texte à copier-coller en cas de bug (version, réglages, erreurs récentes)", "Ouvrir",
        function() Hooks.ShowDebug() end, 110)

    -- ================= POSTES DE TRAVAIL =================
    Section("Postes de travail du métier ouvert")
    local stNote = Label(content, 10, C.muted, "LEFT")
    stNote:SetPoint("TOPLEFT", content, "TOPLEFT", 8, -y)
    stNote:SetText("Aucun poste détecté : ouvre un métier, puis reviens ici.")
    local stTop = y
    local stRows = {}

    local RefreshStations
    local function StationRow(i)
        local r = {}
        r.name = Label(content, 11, C.text, "LEFT")
        r.info = Label(content, 10, C.muted, "LEFT")
        r.lbl = Label(content, 10, C.muted, "RIGHT")
        r.lbl:SetText("prix forcé (or) :")
        r.price = CreateFrame("EditBox", nil, content, "BackdropTemplate")
        r.price:SetSize(60, 22)
        r.price:SetNumeric(true); r.price:SetMaxLetters(6)
        StyleEdit(r.price)
        r.chk = Checkbox(content, "")
        r.chk:SetScript("OnClick", function()
            local st = r.st
            if not st then return end
            local o = DB.stations[st.key] or {}
            o.off = not st.off
            DB.stations[st.key] = o
            Compute(); RefreshStations()
        end)
        Commit(r.price, function(txt)
            local st = r.st
            if not st then return end
            local n = tonumber(txt)
            local o = DB.stations[st.key] or {}
            if n and n > 0 then o.price = math.floor(n * 10000); o.off = false else o.price = nil end
            DB.stations[st.key] = (next(o) ~= nil) and o or nil
            Compute(); RefreshStations()
        end)
        stRows[i] = r
        return r
    end

    RefreshStations = function()
        local list = {}
        for _, st in pairs(state.stations or {}) do list[#list + 1] = st end
        table.sort(list, function(a, b) return a.name < b.name end)
        stNote:SetShown(#list == 0)
        for i, st in ipairs(list) do
            local r = stRows[i] or StationRow(i)
            local ry = stTop + (i - 1) * 38
            r.st = st
            r.name:ClearAllPoints(); r.name:SetPoint("TOPLEFT", content, "TOPLEFT", 8, -(ry + 2))
            r.name:SetText(st.name)
            r.info:ClearAllPoints(); r.info:SetPoint("TOPLEFT", content, "TOPLEFT", 8, -(ry + 17))
            local status
            if not st.group then status = "outil (ignoré par défaut)"
            elseif st.price then status = Money(st.price) .. " (" .. tostring(st.src) .. ")"
            else status = "prix introuvable" end
            r.info:SetText(status)
            r.chk:ClearAllPoints(); r.chk:SetPoint("TOPRIGHT", content, "TOPRIGHT", -12, -(ry + 2))
            r.chk:SetChecked(not st.off)
            r.price:ClearAllPoints(); r.price:SetPoint("TOPRIGHT", content, "TOPRIGHT", -62, -ry)
            local o = DB.stations[st.key]
            if not r.price:HasFocus() then r.price:SetText((o and o.price) and tostring(math.floor(o.price / 10000)) or "") end
            r.lbl:ClearAllPoints(); r.lbl:SetPoint("RIGHT", r.price, "LEFT", -6, 0)
            r.name:Show(); r.info:Show(); r.lbl:Show(); r.price:Show(); r.chk:Show()
        end
        for i = #list + 1, #stRows do
            local r = stRows[i]
            r.name:Hide(); r.info:Hide(); r.lbl:Hide(); r.price:Hide(); r.chk:Hide()
        end
        content:SetHeight(stTop + math.max(1, #list) * 38 + 30)
    end

    content:SetHeight(stTop + 80)
    frame.RefreshOptions = function() RefreshAll(); RefreshStations() end
end

---------------------------------------------------------------------
-- Onglet Journal
---------------------------------------------------------------------
local JC = {   -- colonnes du tableau produits (r = distance au bord droit)
    { key = "market", title = "HV ACTUEL",   r = 8,   w = 92 },
    { key = "rec",    title = "CONSEILLÉ",   r = 104, w = 96 },
    { key = "be",     title = "SEUIL",       r = 204, w = 96 },
    { key = "unit",   title = "COÛT/UNITÉ",  r = 304, w = 96 },
    { key = "total",  title = "COÛT TOTAL",  r = 404, w = 96 },
    { key = "units",  title = "UNITÉS",      r = 504, w = 56 },
}
local J_NAME_R = 570

local function BuildJournal()
    local jv = CreateFrame("Frame", nil, frame)
    jv:SetPoint("TOPLEFT", 16, -96)
    jv:SetPoint("BOTTOMRIGHT", -16, 14)
    jv:Hide()
    frame.jv = jv

    local b1 = FlatButton(jv, 290, 24, "Marquer la liste de courses comme achetée")
    b1:SetPoint("TOPLEFT", 0, 0)
    b1:SetScript("OnClick", function()
        local n, total = BuyShoppingList()
        if n > 0 then
            Chat(string.format("%d composant%s enregistré%s au prix actuel (%s).", n, n > 1 and "s" or "", n > 1 and "s" or "", Money(total)))
        else
            Chat("rien à enregistrer (liste vide, ou composants déjà possédés).")
        end
        Refresh()
    end)
    b1:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Achat non détecté ?", 1, 1, 1)
        GameTooltip:AddLine("Enregistre ce qu'il te manque pour ta liste de courses, valorisé au prix HV actuel.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    b1:HookScript("OnLeave", function() GameTooltip:Hide() end)

    local lm = Label(jv, 11, C.text, "LEFT")
    lm:SetPoint("LEFT", b1, "RIGHT", 18, 0)
    lm:SetText("Marge")
    local eb = CreateFrame("EditBox", nil, jv, "BackdropTemplate")
    eb:SetSize(46, 24)
    eb:SetPoint("LEFT", lm, "RIGHT", 8, 0)
    eb:SetAutoFocus(false); eb:SetNumeric(true); eb:SetMaxLetters(3)
    SetFontSafe(eb, 12); eb:SetJustifyH("CENTER"); eb:SetTextColor(unpack(C.text))
    Skin(eb, C.panel, C.border); HoverEdit(eb)
    eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEscapePressed", function(self) self.cancel = true; self:ClearFocus() end)
    eb:SetScript("OnEditFocusGained", function(self) self:SetBackdropBorderColor(unpack(C.accent)); self:HighlightText() end)
    eb:SetScript("OnEditFocusLost", function(self)
        self:SetBackdropBorderColor(unpack(C.border))
        if self.cancel then self.cancel = nil
        else
            local n = tonumber(self:GetText())
            if n then DB.logMargin = math.max(0, math.min(500, n)) end
        end
        Refresh()
    end)
    local pc = Label(jv, 11, C.muted, "LEFT")
    pc:SetPoint("LEFT", eb, "RIGHT", 4, 0)
    pc:SetText("%")

    local bclr = FlatButton(jv, 130, 24, "Vider le journal")
    bclr:SetPoint("TOPRIGHT", -12, 0)
    bclr:SetScript("OnClick", function()
        if not IsShiftKeyDown() then Chat("maintiens Maj en cliquant pour vider le journal."); return end
        DB.journal = {}; J(); Chat("journal vidé."); Refresh()
    end)

    local hint = Label(jv, 10, C.muted, "LEFT")
    hint:SetPoint("TOPLEFT", 0, -32)
    hint:SetPoint("RIGHT", jv, "RIGHT", -12, 0)
    hint:SetWordWrap(false)
    hint:SetText("Achats HV et crafts détectés automatiquement · prix conseillé = seuil de rentabilité (commission incluse) + marge · Maj + clic droit sur un produit : le retirer")

    local jhead = CreateFrame("Frame", nil, jv)
    jhead:SetPoint("TOPLEFT", 0, -54)
    jhead:SetPoint("TOPRIGHT", -12, -54)
    jhead:SetHeight(20)
    local hline = jhead:CreateTexture(nil, "ARTWORK")
    hline:SetColorTexture(unpack(C.border)); Tint(hline, "border")
    hline:SetPoint("BOTTOMLEFT"); hline:SetPoint("BOTTOMRIGHT"); hline:SetHeight(1)
    if Hooks.fx then hline:Hide(); Hooks.FxPanel(jv, 0, -50, -12, 0) end
    local hname = Label(jhead, 10, C.chalk, "LEFT")
    hname:SetPoint("LEFT", 8, 0); hname:SetText("PRODUIT FABRIQUÉ")
    for _, c in ipairs(JC) do
        local fs = Label(jhead, 10, C.chalk, "RIGHT")
        fs:SetPoint("RIGHT", jhead, "RIGHT", -c.r, 0)
        fs:SetWidth(c.w)
        fs:SetText(c.title)
    end

    local sf = CreateFrame("ScrollFrame", nil, jv)
    sf:SetPoint("TOPLEFT", 0, -78)
    sf:SetPoint("BOTTOMRIGHT", -12, 0)
    local content = CreateFrame("Frame", nil, sf)
    content:SetSize(700, 10)
    sf:SetScrollChild(content)
    sf:SetScript("OnSizeChanged", function(_, w) content:SetWidth(math.max(1, w)) end)
    frame.jSF, frame.jContent = sf, content

    local JROW = 22
    local jrows = {}
    local function JRow(i)
        local r = jrows[i]
        if r then return r end
        r = CreateFrame("Button", nil, content)
        r:SetHeight(JROW)
        r:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(i - 1) * JROW)
        r:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -(i - 1) * JROW)
        r:RegisterForClicks("RightButtonUp")
        r.bg = r:CreateTexture(nil, "BACKGROUND")
        r.bg:SetAllPoints()
        r.hl = r:CreateTexture(nil, "BACKGROUND", nil, 1)
        r.hl:SetAllPoints()
        r.hl:SetColorTexture(unpack(C.hover))
        OnAccent(function() r.hl:SetColorTexture(unpack(C.hover)) end)
        r.hl:SetAlpha(0)
        r.name = Label(r, 11, C.text, "LEFT")
        r.name:SetWordWrap(false)
        r.f = {}
        for _, c in ipairs(JC) do
            local fs = Label(r, 11, C.text, "RIGHT")
            SetFontSafe(fs, 11, "", "num")
            fs:SetPoint("RIGHT", r, "RIGHT", -c.r, 0)
            fs:SetWidth(c.w)
            r.f[c.key] = fs
        end
        r.aCur, r.aTarget = 0, 0
        r.aApply = function(self, t) self.hl:SetAlpha(t) end
        r:SetScript("OnEnter", function(self)
            AnimTo(self, self.tip and 1 or 0)
            if self.tip then self.tip(self) end
        end)
        r:SetScript("OnLeave", function(self) AnimTo(self, 0); GameTooltip:Hide() end)
        r:SetScript("OnClick", function(self)
            if not self.outID then return end
            if IsShiftKeyDown() then J().prod[self.outID] = nil; Refresh()
            else Chat("Maj + clic droit pour retirer ce produit du journal.") end
        end)
        jrows[i] = r
        return r
    end

    local function Fill(r, kind, i)
        r.bg:SetColorTexture(unpack(i % 2 == 0 and C.zebra or { 0, 0, 0, 0 }))
        r.tip, r.outID = nil, nil
        r.name:ClearAllPoints()
        r.name:SetPoint("LEFT", r, "LEFT", 8, 0)
        if kind == "prod" then
            r.name:SetPoint("RIGHT", r, "RIGHT", -J_NAME_R, 0)
            for _, fs in pairs(r.f) do fs:Show() end
        else
            r.name:SetPoint("RIGHT", r, "RIGHT", -8, 0)
            for _, fs in pairs(r.f) do fs:Hide() end
        end
    end

    local function ProdTip(self, id, p, a)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(ItemName(id), 1, 1, 1)
        GameTooltip:AddDoubleLine("Crafts enregistrés", tostring(p.crafts), 0.7, 0.7, 0.7, 1, 1, 1)
        GameTooltip:AddDoubleLine("Unités produites (estim.)", string.format("%.1f", p.units), 0.7, 0.7, 0.7, 1, 1, 1)
        GameTooltip:AddDoubleLine("Coût total des composants", Money(p.cost), 0.7, 0.7, 0.7, 1, 1, 1)
        if (p.est or 0) > 0 then
            GameTooltip:AddDoubleLine("dont valorisé au prix actuel", Money(p.est), 0.7, 0.7, 0.7, 1, 0.8, 0.3)
            GameTooltip:AddLine("Cette part n'avait pas été achetée via le journal : elle est estimée au prix du marché.", 0.8, 0.6, 0.3, true)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Coût réel par unité", Money(a.unit), 0.7, 0.7, 0.7, 1, 1, 1)
        GameTooltip:AddDoubleLine("Seuil de rentabilité", Money(a.be), 0.7, 0.7, 0.7, 1, 1, 1)
        GameTooltip:AddDoubleLine("Conseillé (+" .. (DB.logMargin or 10) .. " %)", Money(a.rec), 0.7, 0.7, 0.7, AR())
        GameTooltip:AddLine("Le seuil tient compte de la commission de l'HV (" .. (DB.ahCut or 5) .. " %). En dessous, tu perds de l'argent.", 0.6, 0.7, 0.85, true)
        GameTooltip:Show()
    end

    frame.RefreshJournal = function()
        local j = J()
        if not eb:HasFocus() then eb:SetText(tostring(DB.logMargin or 10)) end
        local prods = {}
        for id, p in pairs(j.prod) do
            if p.units and p.units > 0 then prods[#prods + 1] = { id = id, p = p } end
        end
        table.sort(prods, function(a, b)
            if a.p.cost == b.p.cost then return a.id < b.id end
            return a.p.cost > b.p.cost
        end)
        local hist = {}
        for _, b in ipairs(j.buys) do hist[#hist + 1] = { t = b.t, kind = "buy", d = b } end
        for _, c in ipairs(j.crafts) do hist[#hist + 1] = { t = c.t2 or c.t, kind = "craft", d = c } end
        table.sort(hist, function(a, b) return a.t > b.t end)

        local lines = {}
        lines[#lines + 1] = { kind = "title", text = "PRODUITS (coût réel et prix conseillé)", rgb = { 1.00, 0.78, 0.30 }, hex = "ffc84d" }
        if #prods == 0 then
            lines[#lines + 1] = { kind = "note", text = "Aucun craft enregistré. Achète tes composants à l'HV puis fabrique : le journal calcule le coût réel tout seul." }
        end
        for _, pr in ipairs(prods) do lines[#lines + 1] = { kind = "prod", id = pr.id, p = pr.p } end
        lines[#lines + 1] = { kind = "title", text = "HISTORIQUE (80 derniers)", rgb = { 0.45, 0.78, 1.00 }, hex = "73c8ff" }
        if #hist == 0 then lines[#lines + 1] = { kind = "note", text = "Rien pour l'instant." } end
        for i = 1, math.min(80, #hist) do lines[#lines + 1] = { kind = "hist", h = hist[i] } end

        for i, ln in ipairs(lines) do
            local r = JRow(i)
            r:Show()
            Fill(r, ln.kind == "prod" and "prod" or "other", i)
            if ln.kind == "title" then
                r.bg:SetColorTexture(ln.rgb[1], ln.rgb[2], ln.rgb[3], 0.16)
                r.name:SetText("|cff" .. ln.hex .. ln.text .. "|r")
            elseif ln.kind == "note" then
                r.name:SetText(Dim(ln.text))
            elseif ln.kind == "prod" then
                local a = Advice(ln.id)
                local market = GetAHPrice(ln.id, "sell")
                local status = ""
                local col = string.format("ff%02x%02x%02x", math.floor(C.text[1] * 255 + 0.5), math.floor(C.text[2] * 255 + 0.5), math.floor(C.text[3] * 255 + 0.5))
                if market then
                    if market >= a.rec then col = "ff4ade80"; status = "  |cff4ade80à vendre|r"
                    elseif market >= a.be then col = "ffffd100"; status = "  |cffffd100marge faible|r"
                    else col = "fff87171"; status = "  |cfff87171sous le seuil|r" end
                end
                r.name:SetText(ItemName(ln.id) .. ((a.est or 0) > a.cost * 0.5 and "  |cffd0a050~|r" or "") .. status)
                r.f.units:SetText(string.format("%d", math.floor(a.units + 0.5)))
                r.f.total:SetText(Money(a.cost))
                r.f.unit:SetText(Money(a.unit))
                r.f.be:SetText(Money(a.be))
                r.f.rec:SetText("|cff" .. AccentHex() .. Money(a.rec) .. "|r")
                r.f.market:SetText(market and ("|c" .. col .. Money(market) .. "|r") or Dim("?"))
                r.outID = ln.id
                r.tip = function(self) ProdTip(self, ln.id, ln.p, a) end
            else
                local h = ln.h
                local when = date("%d/%m %H:%M", h.t)
                if h.kind == "buy" then
                    local b = h.d
                    r.name:SetText(string.format("|cff7a7a85%s|r  |cff8fd3ffAchat|r  %d× %s — %s  |cff7a7a85(%s /u · %s)|r",
                        when, b.qty, ItemName(b.id), Money(b.total), Money(b.total / b.qty), b.src or "HV"))
                else
                    local c = h.d
                    local name = (state.recipes and state.recipes[c.rid] and state.recipes[c.rid].name) or ItemName(c.out)
                    r.name:SetText(string.format("|cff7a7a85%s|r  |cffffd100Craft|r  %d× %s — coût %s  |cff7a7a85(~%.0f objets%s)|r",
                        when, c.casts, name, Money(c.cost), c.units, (c.est or 0) > 0 and ", part estimée" or ""))
                end
            end
        end
        for i = #lines + 1, #jrows do jrows[i]:Hide() end
        content:SetHeight(#lines * JROW + 8)
    end

    Hooks.JournalChanged = function()
        if not (frame and frame:IsShown() and DB.tab == "journal") or state.jrnPending then return end
        state.jrnPending = true
        C_Timer.After(0.3, function() state.jrnPending = false; Refresh() end)
    end
end

local LIVE_COLORS = {
    { "Défaut", nil, dot = "3b82f6" },
    { "Noir", "e2e2e8", preset = "noir", dot = "2a2a2e" },
    { "Rouge", "ff453a" },
    { "Rose", "ff375f", pink = true },
    { "Licorne", nil, unicorn = true },
}
Hooks.FX_COLORS = {
    { "Défaut", nil, dot = "ff8f38" },
    { "Bleu", "3b82f6" },
    LIVE_COLORS[2], LIVE_COLORS[3], LIVE_COLORS[4], LIVE_COLORS[5],
}
-- Arc-en-ciel : la teinte globale défile lentement tant que la fenêtre est ouverte
local rb = RB
rb.acc = 0
local rbFrame = CreateFrame("Frame")
local function ApplyBgAlpha()
    if not frame then return end
    local a = math.max(0.4, math.min(1, (tonumber(DB.opacity) or 97) / 100))
    frame:SetBackdropColor(C.bg[1], C.bg[2], C.bg[3], a)
    local sp = _G.EtchebestCookMasterShop
    if sp then sp:SetBackdropColor(C.bg[1], C.bg[2], C.bg[3], a) end
end
local function RainbowTick(_, dt)
    rb.acc = rb.acc + (dt or 0)
    if rb.acc < 0.12 then return end
    local el = rb.acc
    rb.acc = 0
    if not (frame and frame:IsShown()) then return end
    rb.hue = (rb.hue + el * 0.045) % 1
    SetTint(HSV(rb.hue, 0.72, 1))
    RecolorAll()
    ApplyBgAlpha()
end
local function RainbowRun(on) rbFrame:SetScript("OnUpdate", on and RainbowTick or nil) end
Hooks.RainbowRun = RainbowRun

-- Licorne : remplace l'icône ronde de la minimap et les icônes d'onglets
Hooks.UpdateUnicorn = function()
    local on = DB.rainbow
    local mi = state.miniIcon
    if mi then
        mi:ClearAllPoints()
        if on then
            mi:SetTexture(MEDIA .. "unicorn.tga"); mi:SetTexCoord(0, 1, 0, 1)
            mi:SetSize(28, 28); mi:SetPoint("CENTER", 0, 0)
        else
            mi:SetTexture(Hooks.CookIcon()); mi:SetTexCoord(0, 1, 0, 1)
            mi:SetSize(17, 17); mi:SetPoint("TOPLEFT", 7, -6)
        end
        if state.miniBG then state.miniBG:SetShown(not on) end
        if state.miniRing then state.miniRing:SetShown(not on) end
    end
    for _, d in ipairs({ state.launcher, state.ahLauncher }) do
        if d and d.icon then
            if on then d.icon:SetTexture(MEDIA .. "unicorn.tga"); d.icon:SetTexCoord(0, 1, 0, 1)
            else d.icon:SetTexture(Hooks.CookIcon()); d.icon:SetTexCoord(0, 1, 0, 1) end
        end
    end
end

Hooks.SetRainbow = function(on)
    DB.rainbow = on and true or false
    RainbowRun(DB.rainbow)
    if not DB.rainbow then
        if type(DB.accent) == "table" and DB.accent[1] then SetTint(DB.accent[1], DB.accent[2], DB.accent[3], DB.accentPreset)
        else SetTint(nil) end
    end
    RecolorAll()
    ApplyBgAlpha()
    if frame and frame.swatchRefresh then frame.swatchRefresh() end
    Hooks.UpdateUnicorn()
    Refresh()
end

-- Recettes affichées : objets fabriqués (sauf liés quand ramassés) et composants (hors vendeur)
local function ScanTargets()
    local seen, names, pending = {}, {}, 0
    local function add(id)
        seen[id] = true
        local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
        if name then names[#names + 1] = name
        else
            pending = pending + 1
            if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
        end
    end
    for _, e in ipairs(state.list or {}) do
        local id = e.itemID
        if id and not seen[id] and not (C_Item and C_Item.GetItemInfo and select(14, C_Item.GetItemInfo(id)) == 1) then add(id) end
    end
    for _, e in ipairs(state.list or {}) do
        for _, rg in ipairs(e.reagents or {}) do
            local id = rg.itemID
            if id and not seen[id] and not (DB.useVendor and GetVendorPrice(id)) then add(id) end
        end
    end
    return names, pending
end
Hooks.ScanTargets = ScanTargets
Hooks.UpdateScan = function()
    if not frame or not frame.scanBtn then return end
    local f = _G.AuctionHouseFrame or _G.AuctionFrame
    local show = (DB.tab == "list") and f and f:IsShown() and true or false
    frame.scanBtn:SetShown(show)
    if show then
        local names = ScanTargets()
        frame.scanBtn.text:SetText(string.format("Scanner (%d)", #names))
    end
    Hooks.LayoutScan()
end
-- « Scanner » : à gauche de « Métier » s'il y a la place, sinon à droite de la ligne d'infos
Hooks.LayoutScan = function()
    if not frame or not frame.scanBtn or not frame.stamp then return end
    local b, st = frame.scanBtn, frame.stamp
    local l, r = frame.minSold:GetRight(), frame.profBtn:GetLeft()
    local fits = not (l and r) or (r - l) >= 96 + 8 + 12
    b:ClearAllPoints(); st:ClearAllPoints()
    if fits then b:SetSize(96, 24); b:SetPoint("RIGHT", frame.profBtn, "LEFT", -8, 0)
    else b:SetSize(96, 20); b:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -16, -124) end
    if b:IsShown() and not fits then st:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -124, -128)
    else st:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -16, -128) end
end

Hooks.SetAccent = function(r, g, b, preset)
    if DB.rainbow then DB.rainbow = false; RainbowRun(false); Hooks.UpdateUnicorn() end
    SetTint(r, g, b, preset)
    DB.accent = r and { r, g, b } or nil
    DB.accentPreset = r and preset or nil
    RecolorAll()
    ApplyAppearance()
    if frame and frame.swatchRefresh then frame.swatchRefresh() end
    Refresh()
    if Hooks.ShopRefresh then Hooks.ShopRefresh() end
end

local function RelayoutCols()
    if not frame or not frame.headFS then return end
    for key, fs in pairs(frame.headFS) do PlaceCol(fs, frame.head, key) end
    for _, row in ipairs(rows) do
        for key, fs in pairs(row.f) do PlaceCol(fs, row, key) end
    end
    if Hooks.PlaceHandles then Hooks.PlaceHandles() end
end
Hooks.RelayoutCols = RelayoutCols

-- Taille d'un pixel écran en unités de la fenêtre (évite qu'un trait de 1 px disparaisse selon l'échelle)
local function PxSize()
    local px = 1
    if frame and frame.GetEffectiveScale and GetPhysicalScreenSize then
        local _, ph = GetPhysicalScreenSize()
        local es = frame:GetEffectiveScale()
        if ph and ph > 0 and es and es > 0 then px = (768 / ph) / es end
    end
    return math.max(px, 0.01)
end
local function NoSnap(t)
    if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false) end
    if t.SetTexelSnappingBias then t:SetTexelSnappingBias(0) end
end

-- Habillage Fojji d'une fenêtre : bandeau, lueurs dans deux coins, liseré du haut et trait qui s'estompe sous l'en-tête
Hooks.FxDress = function(f, headH, gw, gh)
    if not Hooks.fx then return end
    local function Tex(file, sub, layer)
        local t = f:CreateTexture(nil, layer or "BACKGROUND", nil, sub)
        t:SetTexture(file)
        return t
    end
    local band
    if headH then
        band = Tex(FLAT, -6)
        band:SetPoint("TOPLEFT", 1, -1); band:SetPoint("TOPRIGHT", -1, -1); band:SetHeight(headH - 1)
    end
    local g1 = Tex(MEDIA .. "glow.tga", -5)
    g1:SetPoint("BOTTOMRIGHT", -1, 1); g1:SetSize(gw, gh); g1:SetTexCoord(1, 0, 1, 0)
    local g2 = Tex(MEDIA .. "glow.tga", -5)
    g2:SetPoint("TOPLEFT", 1, -1); g2:SetSize(gw * 0.9, gh * 0.8)
    local rim = Tex(FLAT, 1, "BORDER")
    rim:SetPoint("TOPLEFT"); rim:SetPoint("TOPRIGHT"); rim:SetHeight(1); NoSnap(rim)
    local line
    if headH then
        line = Tex(MEDIA .. "fade.tga", 1, "BORDER")
        line:SetPoint("TOPLEFT", 1, -headH); line:SetPoint("TOPRIGHT", -1, -headH); line:SetHeight(1); NoSnap(line)
    end
    local function Paint()
        local a = C.accent
        if band then PaintTex(band, C.slate[1], C.slate[2], C.slate[3], 1) end
        PaintTex(g1, a[1], a[2], a[3], 0.17)
        if DB.accent or DB.rainbow then PaintTex(g2, a[1], a[2], a[3], 0.09) else PaintTex(g2, 0.92, 0.30, 0.62, 0.11) end
        PaintTex(rim, a[1], a[2], a[3], 0.45)
        if line then PaintTex(line, a[1], a[2], a[3], 0.9) end
    end
    Paint(); OnAccent(Paint)
end
-- Grand panneau arrondi derrière une liste (dessiné sur le cadre lui-même, donc toujours sous le texte)
Hooks.FxPanel = function(f, l, t, r, b)
    local p = RoundTex(f, "s", false, -4)
    p:ClearAllPoints(); p:SetPoint("TOPLEFT", l, t); p:SetPoint("BOTTOMRIGHT", r, b)
    local function Paint() p:SetVertexColor(C.card[1], C.card[2], C.card[3], 1); p:SetAlpha(0.78) end
    Paint(); OnAccent(Paint)
    return p
end
-- Croix : neutre au repos, rouge au survol
Hooks.FxClose = function(b)
    if not Hooks.fx then return end
    b.aApply = function(self, t)
        self:SetBackdropBorderColor(Mix(C.border, { 0.95, 0.32, 0.32, 1 }, t))
        self:SetBackdropColor(Mix(C.panel, { 0.45, 0.12, 0.12, 1 }, t * 0.8))
        self.text:SetTextColor(Mix(C.text, { 1, 0.65, 0.65, 1 }, t))
    end
    b.aApply(b, b.aCur or 0)
end

Hooks.PlaceHandles = function()
    if not frame or not frame.handles then return end
    local L = ColLayout()
    local px = PxSize()
    for key, h in pairs(frame.handles) do
        local c = L[key]
        if c then
            local x = c.r + c.w + (ROUND and 2 or 0) + COL_GAP / 2 - LINE_SHIFT - 3   -- un peu décalé vers la colonne de droite
            x = math.floor(x / px + 0.5) * px
            h:ClearAllPoints()
            h:SetPoint("TOPRIGHT", frame.head, "TOPRIGHT", -(x - 4), 0)
            h:Show()
            local ln = frame.colLines and frame.colLines[key]
            if h.base then h.base:SetWidth(px) end
            if ln then
                ln:SetWidth(px)
                ln:ClearAllPoints()
                ln:SetPoint("TOPRIGHT", frame.lineHost, "TOPRIGHT", -x, -8)
                ln:SetPoint("BOTTOMRIGHT", frame.lineHost, "BOTTOMRIGHT", -x, 8)
                ln:Show()
            end
        else
            h:Hide()
            if frame.colLines and frame.colLines[key] then frame.colLines[key]:Hide() end
        end
    end
end

-- Fenêtre du rapport de débogage : texte sélectionné d'avance, Ctrl+C pour copier
Hooks.ShowDebug = function()
    local f = state.dbgBox
    if not f then
        f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
        f:SetSize(620, 420); f:SetPoint("CENTER"); f:SetFrameStrata("FULLSCREEN_DIALOG")
        Skin(f, C.bg, C.border, "l")
        Hooks.FxDress(f, 50, 420, 260)
        f:EnableMouse(true); f:SetMovable(true); f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
        f:SetClampedToScreen(true)
        f.title = Label(f, 13, C.text, "LEFT"); f.title:SetPoint("TOPLEFT", 16, -14)
        f.title:SetText("Rapport de débogage")
        f.hint = Label(f, 10, C.muted, "LEFT"); f.hint:SetPoint("TOPLEFT", 16, -34)
        f.hint:SetText("Clique dans le texte, Ctrl+A puis Ctrl+C, et colle-le dans la conversation.")
        local sf = CreateFrame("ScrollFrame", nil, f)
        sf:SetPoint("TOPLEFT", 16, -54); sf:SetPoint("BOTTOMRIGHT", -16, 46)
        local eb = CreateFrame("EditBox", nil, sf)
        eb:SetMultiLine(true); eb:SetAutoFocus(false)
        if eb.SetFontObject then eb:SetFontObject("ChatFontNormal") end
        eb:SetWidth(580)
        eb:SetScript("OnEscapePressed", function() f:Hide() end)
        sf:SetScrollChild(eb)
        sf:EnableMouseWheel(true)
        sf:SetScript("OnMouseWheel", function(self, d)
            self:SetVerticalScroll(math.max(0, self:GetVerticalScroll() - d * 40))
        end)
        f.eb = eb
        local function Fill() eb:SetText(Hooks.BuildReport()); eb:SetFocus(); eb:HighlightText() end
        local b1 = FlatButton(f, 90, 24, "Actualiser"); b1:SetPoint("BOTTOMLEFT", 16, 12)
        b1:SetScript("OnClick", Fill)
        local b2 = FlatButton(f, 70, 24, "Vider"); b2:SetPoint("LEFT", b1, "RIGHT", 6, 0)
        b2:SetScript("OnClick", function() wipe(LOG); Fill() end)
        local b3 = FlatButton(f, 70, 24, "Fermer"); b3:SetPoint("BOTTOMRIGHT", -16, 12)
        b3:SetScript("OnClick", function() f:Hide() end)
        f.Fill = Fill
        state.dbgBox = f
    end
    f:Show()
    f.Fill()
end

-- Petite fenêtre avec un lien à copier (Ctrl+C) : un addon ne peut pas ouvrir le navigateur
Hooks.ShowURL = function(name, url)
    local f = state.urlBox
    if not f then
        f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
        f:SetSize(420, 96); f:SetPoint("CENTER"); f:SetFrameStrata("FULLSCREEN_DIALOG")
        Skin(f, C.bg, C.border, Hooks.fx and "l" or "s")
        Hooks.FxDress(f, nil, 260, 90)
        f:EnableMouse(true)
        f.title = Label(f, 12, C.text, "LEFT"); f.title:SetPoint("TOPLEFT", 14, -12)
        f.eb = CreateFrame("EditBox", nil, f)
        f.eb:SetSize(392, 22); f.eb:SetPoint("TOPLEFT", 14, -36)
        f.eb:SetAutoFocus(false)
        if f.eb.SetFontObject then f.eb:SetFontObject("ChatFontNormal") end
        f.eb:SetScript("OnEscapePressed", function() f:Hide() end)
        f.eb:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
        f.hint = Label(f, 10, C.muted, "LEFT"); f.hint:SetPoint("BOTTOMLEFT", 14, 12)
        f.hint:SetText("Ctrl+C pour copier le lien, puis colle-le dans ton navigateur.")
        local x = FlatButton(f, 60, 20, "Fermer"); x:SetPoint("BOTTOMRIGHT", -12, 10)
        x:SetScript("OnClick", function() f:Hide() end)
        state.urlBox = f
    end
    f.title:SetText("Télécharger " .. name)
    f.eb:SetText(url)
    f:Show()
    f.eb:SetFocus(); f.eb:HighlightText()
end

---------------------------------------------------------------------
-- Onglet Désenchantement : désenchanter, vendre à l'HV ou au PNJ ?
---------------------------------------------------------------------
Hooks.InitDez = function()   -- fonction à part : Lua limite à 200 variables locales par bloc
    -- Objets verts : niveau min, max, poussière, essence (armure), essence (arme), éclat,
    -- quantités de poussière { armure, arme } et d'essence { armure, arme } en moyenne par désenchantement, éclat, fourchettes affichées
    local DUST = {   -- lo, hi, poussière, essence armure, essence arme, éclat, qPous.Arm, qPous.Arme, qEss.Arm, qEss.Arme, qÉclat
        { 5, 15, 10940, 10938, 10938, nil, 1.2, 0.3, 0.3, 1.2, 0, 80, 20 },
        { 16, 20, 10940, 10939, 10939, 10978, 1.85, 0.5, 0.3, 1.1, 0.05, 75, 20 },
        { 21, 25, 10940, 10998, 10939, 10978, 3.75, 0.75, 0.22, 1.1, 0.10, 75, 15 },
        { 26, 30, 11083, 11082, 10939, 11084, 1.1, 0.3, 0.3, 1.1, 0.05, 75, 20 },
        { 31, 35, 11083, 11134, 11134, 11138, 2.55, 0.7, 0.3, 1.1, 0.05, 75, 20 },
        { 36, 40, 11137, 11135, 11135, 11139, 1.1, 0.3, 0.3, 1.1, 0.05, 75, 20 },
        { 41, 45, 11137, 11174, 11174, 11177, 2.55, 0.7, 0.3, 1.1, 0.05, 75, 20 },
        { 46, 50, 11176, 11175, 11175, 11178, 1.1, 0.3, 0.3, 1.1, 0.05, 75, 20 },
        { 51, 55, 11176, 16202, 16202, 14343, 2.55, 0.7, 0.3, 1.1, 0.05, 75, 20 },
        { 56, 60, 16204, 16203, 16203, 14344, 1.1, 0.3, 0.3, 1.1, 0.05, 75, 20 },
        { 61, 99, 16204, 16203, 16203, 14344, 2.55, 0.7, 0.5, 1.85, 0.05, 75, 20 },
    }
    local BLUE = { { 20, 25, 10978 }, { 26, 30, 11084 }, { 31, 35, 11138 }, { 36, 40, 11139 }, { 41, 45, 11177 },
        { 46, 50, 11178 }, { 51, 55, 14343 }, { 56, 60, 14344, 0.005 }, { 61, 99, 14344, 0.01 } }
    local EPIC = { { 40, 45, 11177, 3 }, { 46, 50, 11178, 3 }, { 51, 55, 14343, 3 }, { 56, 60, 20725, 1 }, { 61, 99, 20725, 1.67 } }
    -- Baguettes fabriquées par les enchanteurs : impossibles à désenchanter
    local NODE = { [11287] = true, [11288] = true, [11289] = true, [11290] = true, [247789] = true, [249144] = true,
        [249234] = true, [249232] = true, [249237] = true, [249385] = true }
    local DE_SPELL = 13262

    -- Tout ce qu'un désenchantement peut donner : 5 poussières, 10 essences, 8 éclats, 1 cristal
    local MATS = { 10940, 11083, 11137, 11176, 16204, 10938, 10939, 10998, 11082, 11134, 11135, 11174, 11175, 16202, 16203,
        10978, 11084, 11138, 11139, 11177, 11178, 14343, 14344, 20725 }
    Hooks.DezTargets = function()
        local names, pending = {}, 0
        for _, id in ipairs(MATS) do
            local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
            if name then names[#names + 1] = name
            else
                pending = pending + 1
                if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
            end
        end
        -- + les objets non liés de la liste (lié quand équipé), pour que leur prix HV soit frais aussi
        local seen = {}
        for _, e in ipairs(state.deAll or {}) do
            if not e.bound and not seen[e.name] then seen[e.name] = true; names[#names + 1] = e.name end
        end
        return names, pending
    end

    local function Find(t, lvl) for _, r in ipairs(t) do if lvl >= r[1] and lvl <= r[2] then return r end end end
    -- Renvoie { { id, quantité moyenne, chance en % }, ... } ou nil
    local function Outcomes(weapon, q, lvl)
        if q == 2 then
            local r = Find(DUST, lvl)
            if not r then return end
            local main, side = r[12], r[13]
            local o = { { r[3], weapon and r[8] or r[7], weapon and side or main }, { weapon and r[5] or r[4], weapon and r[10] or r[9], weapon and main or side } }
            if r[6] then o[3] = { r[6], r[11], r[11] * 100 } end
            return o
        elseif q == 3 then
            if lvl >= 5 and lvl <= 15 then   -- arme : estimation (proportions inversées, comme pour les objets verts)
                if weapon then return { { 10940, 0.5, 20 }, { 10938, 2, 80 } }, true end
                return { { 10940, 2, 80 }, { 10938, 0.5, 20 } }
            end
            if lvl >= 16 and lvl <= 19 then
                if weapon then return { { 10940, 0.7, 20 }, { 10939, 1.875, 75 }, { 10978, 0.05, 5 } } end
                return { { 10940, 2.625, 75 }, { 10939, 0.5, 20 }, { 10978, 0.05, 5 } }
            end
            local r = Find(BLUE, lvl)
            if not r then return end
            -- cristal de nexus à 0,5 % ou moins : trop rare, on ne compte que l'éclat (quantité 0 = affiché, pas compté)
            if r[4] and r[4] <= 0.005 then return { { r[3], 1, (1 - r[4]) * 100 }, { 20725, 0, r[4] * 100 } } end
            if r[4] then return { { r[3], 1 - r[4], (1 - r[4]) * 100 }, { 20725, r[4], r[4] * 100 } } end
            return { { r[3], 1, 100 } }
        elseif q == 4 then
            local r = Find(EPIC, lvl)
            return r and { { r[3], r[4], 100 } }
        end
    end

    local function TSMKey(link, id)
        if TSM_API and TSM_API.ToItemString then
            local ok, k = pcall(TSM_API.ToItemString, link)
            if ok and k then return k end
        end
        return "i:" .. id
    end
    -- Ventes par jour, moyenne régionale TSM (x 1000 car TSM arrondit à l'entier)
    local function SoldDay(key, id)
        if not HasTSM() then return end
        for _, k in ipairs({ key, "i:" .. id }) do
            local ok, v = pcall(TSM_API.GetCustomPriceValue, "DBRegionSoldPerDay * 1000", k)
            if ok and type(v) == "number" then return v / 1000 end
        end
    end
    local function RatesAvailable()
        for _, id in ipairs({ 10940, 11083, 11137, 11176, 16204, 10938, 10939 }) do
            if SoldDay("i:" .. id, id) then return true end
        end
        return false
    end
    -- Prix HV de l'objet lui-même (avec son suffixe éventuel)
    local function LinkPrice(link, id)
        if DB.source == "TSM" then
            local ok, v = pcall(TSM_API.GetCustomPriceValue, DB.tsmSell or "DBMarket", TSMKey(link, id))
            if ok and v then return v end
        else
            local A = HasAuc() and Auctionator.API.v1
            if A and A.GetAuctionPriceByItemLink then
                local ok, v = pcall(A.GetAuctionPriceByItemLink, ADDON, link)
                if ok and v then return v end
            end
        end
        return GetAHPrice(id, "sell")
    end
    local function Net(v) return v * (1 - AHCut()) end

    local function QHex(q) return ({ [2] = "ff1eff00", [3] = "ff4aa3ff", [4] = "ffc77dff" })[q] or "ffffffff" end
    -- Lignes de l'infobulle : objet impossible à désenchanter, ou rang d'enchantement requis
    local function TipCheck(bag, slot, link)
        local no, need = false, nil
        pcall(function()
            local d
            if link then d = C_TooltipInfo and C_TooltipInfo.GetHyperlink and C_TooltipInfo.GetHyperlink(link)
            else d = C_TooltipInfo and C_TooltipInfo.GetBagItem and C_TooltipInfo.GetBagItem(bag, slot) end
            local pat = ITEM_DISENCHANT_MIN_SKILL and ITEM_DISENCHANT_MIN_SKILL:gsub("%%%d?%$?s", ".+"):gsub("%(%%%d?%$?d%)", "%%((%%d+)%%)")
            for _, l in ipairs(d and d.lines or {}) do
                local t = l.leftText
                if type(t) == "string" and not (issecretvalue and issecretvalue(t)) then
                    if t == ITEM_DISENCHANT_NOT_DISENCHANTABLE then no = true end
                    if pat then need = need or tonumber(t:match(pat) or "") end
                end
            end
        end)
        return no, need
    end
    local function EnchantRank()
        if not (GetProfessions and GetProfessionInfo) then return end
        for _, i in pairs({ GetProfessions() }) do
            local name, _, rank, _, _, _, line = GetProfessionInfo(i)
            if line == 333 then return rank, name end
        end
    end

    -- Objet d'un ensemble enregistré dans le gestionnaire d'équipement du jeu
    local function InSet(bag, slot)
        if not C_Container.GetContainerItemEquipmentSetInfo then return false end
        local ok, v = pcall(C_Container.GetContainerItemEquipmentSetInfo, bag, slot)
        return ok and v and true or false
    end
    local function SortList(out)
        local key, desc = DB.deSort or "gain", DB.deDesc ~= false
        table.sort(out, function(a, b)
            local x, y = a[key], b[key]
            if x == nil or y == nil then
                if (x == nil) ~= (y == nil) then return y == nil end
            elseif x ~= y then
                if desc then return x > y else return x < y end
            end
            if a.name ~= b.name then return a.name < b.name end
            return (a.auc or a.bag * 100 + a.slot) < (b.auc or b.bag * 100 + b.slot)
        end)
    end
    -- Analyse des sacs
    local function ScanBags()
        local out, pending = {}, false
        local all, diag = {}, {}
        state.deAll, state.deDiag = all, diag
        if not (C_Container and C_Container.GetContainerNumSlots) then return out end
        local known, rank = RatesAvailable(), EnchantRank()
        state.deKnown, state.deRank = known, rank
        for bag = 0, 4 do
            for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
                local ci = C_Container.GetContainerItemInfo(bag, slot)
                local link, id = ci and ci.hyperlink, ci and ci.itemID
                if link and id then
                    local _, _, _, _, icon, class = C_Item.GetItemInfoInstant(id)
                    if class == 2 or class == 4 then
                        local name, _, q, _, _, _, _, _, _, _, vend, _, _, bind = C_Item.GetItemInfo(link)
                        if not name then
                            pending = true
                            if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
                        elseif q and q >= 2 and q <= 4 and DB["deQ" .. q] then
                            local eff, _, base = C_Item.GetDetailedItemLevelInfo(link)
                            local lvl = (base and base > 0) and base or eff or 0
                            local lots, guess = Outcomes(class == 2, q, lvl)
                            local function Why(t)
                                diag[#diag + 1] = string.format("%s (id %d, qualité %d, niveau %s/%s, %s, %s) : %s", name, id, q, tostring(base), tostring(eff),
                                    class == 2 and "arme" or "armure", (ci.isBound or bind == 1) and "lié" or "non lié", t)
                            end
                            local inSet = InSet(bag, slot)
                            local no, need = false, nil
                            no, need = TipCheck(bag, slot)
                            if DB.deIgnore[id] then Why("ignoré par toi")
                            elseif NODE[id] or no then Why("impossible à désenchanter")
                            else
                                local e = { bag = bag, slot = slot, link = link, id = id, name = name, q = q, icon = ci.iconFileID or icon,
                                    lots = lots or {}, guess = guess, lvl = lvl, bound = ci.isBound or bind == 1, vendor = (vend and vend > 0 and not ci.hasNoValue) and vend or nil }
                                local sum, missing = 0, false
                                for _, l in ipairs(e.lots) do
                                    l.price = GetAHPrice(l[1], "sell")
                                    if l.price then sum = sum + l[2] * l.price elseif l[3] > 10 then missing = true end
                                end
                                e.de = lots and not missing and math.floor(Net(sum) + 0.5) or nil
                                if not e.bound then
                                    local p = LinkPrice(link, id)
                                    e.ah = p and math.floor(Net(p) + 0.5) or nil
                                    e.rate = SoldDay(TSMKey(link, id), id)
                                    -- l'HV ne compte que si l'objet se vend vraiment (sans aucune donnée TSM, on ne peut pas juger)
                                    e.ahOK = e.ah and (not known or (e.rate or 0) >= (DB.deMinSold or 1)) or false
                                end
                                local alt = math.max(e.vendor or 0, e.ahOK and e.ah or 0)
                                if inSet then e.verdict = "set"   -- affiché, mais jamais désenchantable d'ici
                                elseif not lots then e.verdict = "unknown"
                                elseif need and rank and rank < need then e.need = need; e.verdict = "rank"
                                elseif not e.de then e.verdict = "missing"
                                else
                                    e.gain = e.de - alt
                                    e.verdict = e.gain > 0 and "de" or (e.ahOK and (e.ah or 0) >= (e.vendor or 0)) and "ah" or "vendor"
                                end
                                all[#all + 1] = e
                                Why(string.format("%s, dez %s, HV %s, ventes/jour %s, PNJ %s", e.verdict, tostring(e.de), tostring(e.ah), tostring(e.rate), tostring(e.vendor)))
                                if not DB.deOnly or e.verdict == "de" then out[#out + 1] = e end
                            end
                        end
                    end
                end
            end
        end
        state.dePending = pending
        SortList(out)
        return out
    end
    Hooks.DezScan = ScanBags

    local COLD = {   -- r = distance au bord droit, w = largeur
        { "gain", "GAIN SI DEZ", 158, 80 }, { "vendor", "PNJ", 252, 68 }, { "rate", "VENTES/J", 334, 56 }, { "ah", "HV NET", 404, 72 }, { "de", "DÉSENCH.", 490, 72 },
    }
    local NAME_R, ROWH = 576, 38
    local function Num(v)   -- 0,3 / 4,2 / 57
        if v >= 10 then return string.format("%d", v + 0.5) end
        return (string.format("%.1f", v):gsub("%.0$", ""):gsub("%.", ","))
    end
    local VERDICT = {
        de = { "Désenchanter", { 0.29, 0.87, 0.50, 1 } }, ah = { "Vendre à l'HV", { 1.00, 0.70, 0.36, 1 } },
        vendor = { "Vendre au PNJ", { 0.80, 0.82, 0.86, 1 } }, rank = { "Rang trop bas", { 0.55, 0.57, 0.61, 1 } },
        buy = { "Acheter", { 0.29, 0.87, 0.50, 1 } }, set = { "Ensemble", { 0.55, 0.57, 0.61, 1 } }, unknown = { "Dez inconnu", { 0.55, 0.57, 0.61, 1 } },
        missing = { "Prix manquant", { 0.55, 0.57, 0.61, 1 } }, back = { "Remettre", { 0.45, 0.78, 1.00, 1 } },
    }
    local dv, drows, RefreshDez = nil, {}, nil

    -----------------------------------------------------------------
    -- Vue « Acheter » : objets de l'HV vendus moins cher que leur valeur au désenchantement
    -----------------------------------------------------------------
    -- Le scan se fait en deux temps : 1) lecture de tout l'HV (prix le plus bas de chaque objet), gardée en mémoire ;
    -- 2) détail des annonces, seulement pour les objets qui passent les réglages. Changer un réglage ne relance donc que le 2),
    -- et uniquement pour les objets jamais vérifiés.
    local AS = { rows = {}, state = "idle", vals = {}, snap = {}, lots = {}, gone = {}, todo = 0 }
    local MAXKEYS = 100   -- objets vérifiés d'affilée
    -- Valeur moyenne nette d'un désenchantement ; nil si inconnue ou si un prix manque
    local function DeValue(weapon, q, lvl)
        local k = (weapon and "w" or "a") .. q .. ":" .. lvl
        local v = AS.vals[k]
        if v == nil then
            local lots, guess = Outcomes(weapon, q, lvl)
            local sum, missing = 0, not lots
            for _, l in ipairs(lots or {}) do
                l.price = GetAHPrice(l[1], "sell")
                if l.price then sum = sum + l[2] * l.price elseif l[3] > 10 then missing = true end
            end
            v = not missing and { de = math.floor(Net(sum) + 0.5), lots = lots, guess = guess } or false
            AS.vals[k] = v
        end
        return v or nil
    end
    -- Prix le plus haut accepté pour respecter la marge et le maximum par objet
    local function PriceLimit(de)
        return math.min(de / (1 + (DB.deMargin or 20) / 100), (DB.deMaxPrice or 5) * 10000)
    end
    local function KeyID(k) return (k.itemID or 0) .. ":" .. (k.itemLevel or 0) .. ":" .. (k.itemSuffix or 0) end
    local tick, aev = CreateFrame("Frame"), CreateFrame("Frame")
    local function Scanning() return AS.state == "browse" or AS.state == "filter" or AS.state == "search" end

    -- Applique les réglages au scan gardé en mémoire : lignes à afficher + objets encore à vérifier
    local function BuildRows()
        AS.vals = {}
        local rows, todo, rank = {}, {}, EnchantRank()
        for _, s in ipairs(AS.snap) do
            local v = DB["deQ" .. s.q] and not DB.deIgnore[s.id] and DeValue(s.weapon, s.q, s.lvl)
            if v and s.min <= PriceLimit(v.de) then
                local lots = AS.lots[s.kid]
                if not lots then s.est = v.de - s.min; todo[#todo + 1] = s
                else
                    for _, l in ipairs(lots) do
                        local lv = l.lvl and l.lvl ~= s.lvl and DeValue(s.weapon, s.q, l.lvl) or v
                        if not AS.gone[l.auc] and not l.no and l.price <= PriceLimit(lv.de) and not (l.need and rank and rank < l.need) then
                            rows[#rows + 1] = { auc = l.auc, s = s, id = s.id, link = l.link, q = s.q, lvl = l.lvl or s.lvl, icon = s.icon,
                                name = l.name, lots = lv.lots, guess = lv.guess, de = lv.de, ah = l.price, ahOK = true, vendor = l.vendor,
                                gain = lv.de - l.price, rate = l.price > 0 and (lv.de - l.price) / l.price * 100 or 0, verdict = "buy" }
                        end
                    end
                end
            end
        end
        table.sort(todo, function(a, b) return a.est > b.est end)
        AS.rows, AS.queue, AS.todo = rows, todo, #todo
    end
    local function ScanStop(state, msg)
        AS.state, AS.pending, AS.waiting = state or "idle", nil, nil
        tick:SetScript("OnUpdate", nil)
        if msg then Chat(msg) end
        RefreshDez()
    end
    local function Ask(name, ...) AS.pending, AS.waiting, AS.deadline = { name = name, ... }, nil, GetTime() + 30 end

    -- Réglages dont dépend la liste : s'ils changent pendant une vérification, il faut la compléter ensuite
    local function Sig() return table.concat({ tostring(DB.deMargin), tostring(DB.deMaxPrice), tostring(DB.deQ2), tostring(DB.deQ3), tostring(DB.source) }, "|") end
    local Verify
    local function NextKey()
        AS.idx = AS.idx + 1
        AS.cur = AS.keys[AS.idx]
        if not AS.cur then
            BuildRows()
            local fail = 0
            for _, q in ipairs(AS.queue) do if q.tries == 1 then fail = fail + 1 end end
            local changed = AS.sig ~= Sig()
            Log(string.format("vérification : %d objets, %d sans réponse, %d annonces, %d restants (marge %s %%%s)", #AS.keys, fail, #AS.rows, AS.todo,
                tostring(DB.deMargin), changed and ", réglages changés entre-temps" or ""))
            ScanStop("done")
            if changed then Verify() elseif fail > 0 then Verify(true) end
            return
        end
        AS.cur.tries = (AS.cur.tries or 0) + 1
        AS.state = "search"
        local sorts = Enum.AuctionHouseSortOrder and { { sortOrder = Enum.AuctionHouseSortOrder.Buyout, reverseSort = false } } or {}
        Ask("SendSearchQuery", AS.cur.key, sorts, true)
        RefreshDez()
    end
    local Tick
    -- Revérifie un seul objet juste avant l'achat (au survol) : l'annonce existe encore, et le jeu l'a en mémoire
    local function Fresh(e) return AS.loaded and AS.loaded.kid == e.s.kid and GetTime() - AS.loaded.t < 20 end
    local function Prep(e)
        if Scanning() or AS.state == "prep" or state.deBuying or not state.deSess or not Hooks.AHOpen() or Fresh(e) then return end
        AS.state, AS.cur, AS.loaded = "prep", e.s, nil
        Ask("SendSearchQuery", e.s.key, Enum.AuctionHouseSortOrder and { { sortOrder = Enum.AuctionHouseSortOrder.Buyout, reverseSort = false } } or {}, true)
        AS.deadline = GetTime() + 5
        tick:SetScript("OnUpdate", Tick)
        RefreshDez()
    end
    -- Ligne sous la souris : préparée après une très courte pause (la liste glisse après chaque achat)
    local function HoverPrep()
        AS.hov = (AS.hov or 0) + 1
        local n = AS.hov
        C_Timer.After(0.08, function()
            if AS.hov ~= n or not dv or dv.view ~= "buy" then return end
            for _, r in ipairs(drows) do
                if r:IsShown() and r.entry and r.entry.auc and (r:IsMouseOver() or r.act:IsMouseOver()) then Prep(r.entry); return end
            end
        end)
    end
    -- Vérifie les objets qui passent les réglages et dont on n'a pas encore le détail
    -- (retry : seulement ceux restés sans réponse au premier essai)
    Verify = function(retry)
        if Scanning() or AS.state == "prep" or state.deBuying or not state.deSess or #AS.snap == 0 or not Hooks.AHOpen() then return end
        BuildRows()
        if #AS.queue == 0 then RefreshDez(); return end
        AS.keys, AS.idx, AS.sig = {}, 0, Sig()
        for _, q in ipairs(AS.queue) do
            if #AS.keys < MAXKEYS and (not retry or q.tries == 1) then AS.keys[#AS.keys + 1] = q end
        end
        tick:SetScript("OnUpdate", Tick)
        NextKey()
    end
    -- Un réglage a changé : tri immédiat, puis vérification de ce qui manque
    local function Changed() RefreshDez(); if dv.view == "buy" then Verify() end end

    -- Lecture de l'HV : garde tout objet dont le prix le plus bas ne dépasse pas sa valeur au dez
    local function Filter()
        local n = 0
        while AS.fi <= #AS.all and n < 300 do
            local r = AS.all[AS.fi]
            AS.fi, n = AS.fi + 1, n + 1
            local id, lvl = r.itemKey.itemID, r.itemKey.itemLevel or 0
            local _, _, _, _, icon, class = C_Item.GetItemInfoInstant(id)
            local min, D = r.minPrice or 0, AS.diag
            if (class ~= 2 and class ~= 4) or NODE[id] then D.other = D.other + 1
            else
                local name, _, q, ilvl = C_Item.GetItemInfo(id)
                if not q then
                    local ok, ki = pcall(C_AuctionHouse.GetItemKeyInfo, r.itemKey)
                    q = ok and ki and ki.quality or nil
                end
                if lvl <= 0 then lvl = ilvl or 0 end
                local w = class == 2
                -- inutile de charger la fiche si le prix dépasse déjà la valeur en vert ET en bleu
                local a, b = lvl > 0 and DeValue(w, 2, lvl), lvl > 0 and DeValue(w, 3, lvl)
                if lvl > 0 and (a or b) and min > math.max(a and a.de or 0, b and b.de or 0) then D.dear = D.dear + 1
                elseif not q or lvl <= 0 then
                    if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
                    AS.late[#AS.late + 1] = r
                elseif q == 2 or q == 3 then
                    local v = DeValue(w, q, lvl)
                    if not v then D.noval = D.noval + 1
                    elseif min > v.de then D.dear = D.dear + 1
                    else AS.snap[#AS.snap + 1] = { key = r.itemKey, kid = KeyID(r.itemKey), id = id, q = q, lvl = lvl, weapon = w, min = min, icon = icon } end
                else D.other = D.other + 1 end
            end
        end
        if AS.fi <= #AS.all then return end
        if #AS.late > 0 and GetTime() < AS.lateEnd then
            AS.all, AS.late, AS.fi, AS.lateAt = AS.late, {}, 1, GetTime() + 0.5   -- fiches d'objets en cours de chargement
            return
        end
        local D = AS.diag
        D.late = #AS.late
        AS.all, AS.late, AS.time = {}, {}, GetTime()
        BuildRows()
        Log(string.format("scan HV : %d objets lus, %d plus chers que leur dez, %d sans valeur connue, %d autres, %d fiches non chargées, %d gardés, %d avec tes réglages (marge %s %%)",
            AS.total or 0, D.dear, D.noval, D.other, D.late, #AS.snap, #AS.queue, tostring(DB.deMargin)))
        for i = 1, math.min(5, #AS.queue) do
            local s = AS.queue[i]
            Log(string.format("  id %d niveau %d qualité %d : HV %d, dez %d", s.id, s.lvl, s.q, s.min, s.min + s.est))
        end
        AS.state = "done"
        if D.late > 0 then Chat(D.late .. " objets n'ont pas pu être lus (fiches non chargées). Un second scan les trouvera sans doute.") end
        if state.deSess and #AS.queue > 0 then Verify() else ScanStop("done") end
    end
    local function ReadLots()
        local s, list = AS.cur, {}
        local total = C_AuctionHouse.GetNumItemSearchResults(s.key) or 0
        if total == 0 and AS.state == "search" and s.tries == 1 then return end   -- réponse vide : second essai avant de conclure
        for i = 1, total do
            local r = C_AuctionHouse.GetItemSearchResultInfo(s.key, i)
            local price = r and r.buyoutAmount
            if r and r.auctionID and price and price > 0 and (r.quantity or 1) == 1 and not r.containsOwnerItem and not r.containsAccountItem then
                local no, need = TipCheck(nil, nil, r.itemLink)
                local name, _, _, _, _, _, _, _, _, _, vend = C_Item.GetItemInfo(s.id)
                local lvl
                if r.itemLink then
                    local ok, eff, _, base = pcall(C_Item.GetDetailedItemLevelInfo, r.itemLink)
                    lvl = ok and ((base and base > 0) and base or eff) or nil
                end
                list[#list + 1] = { auc = r.auctionID, price = price, link = r.itemLink, no = no, need = need, lvl = lvl and lvl > 0 and lvl or nil,
                    name = (r.itemLink and r.itemLink:match("%[(.-)%]")) or name or "?", vendor = vend and vend > 0 and vend or nil }
            end
        end
        AS.lots[s.kid] = list
    end
    Tick = function()
        if AS.state == "filter" then
            if AS.lateAt and GetTime() < AS.lateAt then return end
            Filter()
            return
        end
        if not Scanning() and AS.state ~= "prep" then tick:SetScript("OnUpdate", nil); return end
        if GetTime() > AS.deadline then
            if AS.state == "prep" then Log("vérification sans réponse : " .. AS.cur.kid); ScanStop("done")
            elseif AS.state == "search" then NextKey() else ScanStop("idle", "l'hôtel des ventes ne répond pas, relance le scan.") end
            return
        end
        local p = AS.pending
        if not p then return end
        if C_AuctionHouse.IsThrottledMessageSystemReady and not C_AuctionHouse.IsThrottledMessageSystemReady() then return end
        if p.name == "SendSearchQuery" and C_AuctionHouse.GetItemKeyInfo and not C_AuctionHouse.GetItemKeyInfo(AS.cur.key) then
            if AS.state == "search" and GetTime() > AS.deadline - 27 then NextKey() end   -- fiche introuvable après 3 s : objet suivant
            return
        end
        AS.pending, AS.waiting, AS.deadline = nil, true, GetTime() + (AS.state == "browse" and 30 or AS.state == "prep" and 4 or 6)
        AS.own = true
        local ok, err = pcall(C_AuctionHouse[p.name], unpack(p))
        AS.own = false
        if not ok then Log("scan HV : " .. tostring(err)); ScanStop("idle", "scan refusé par le jeu (détail dans /ecm log).") end
    end
    local function ScanStart()
        if not Hooks.AHOpen() then Chat("ouvre l'hôtel des ventes d'abord."); return end
        if not (C_AuctionHouse and C_AuctionHouse.SendBrowseQuery and C_AuctionHouse.PlaceBid) then Chat("cet hôtel des ventes n'est pas pris en charge."); return end
        if state.deBuying or AS.state == "prep" then return end
        AS.loaded = nil
        if not AS.hooked and hooksecurefunc then   -- une autre recherche (Auctionator, fenêtre du jeu) remplace la nôtre
            AS.hooked = true
            for _, n in ipairs({ "SendBrowseQuery", "SendSearchQuery", "SearchForItemKeys", "SearchForFavorites", "SendSellSearchQuery" }) do
                if C_AuctionHouse[n] then
                    hooksecurefunc(C_AuctionHouse, n, function()
                        if AS.own then return end
                        AS.loaded = nil
                        if AS.state == "prep" then ScanStop("done")
                        elseif Scanning() then ScanStop("done", "scan interrompu par une autre recherche à l'HV.") end
                    end)
                end
            end
        end
        AS.rows, AS.vals, AS.all, AS.late, AS.snap, AS.lots = {}, {}, {}, {}, {}, {}
        AS.fi, AS.idx, AS.cur, AS.total, AS.lateAt, AS.time, AS.todo, AS.queue = 1, 0, nil, 0, nil, nil, 0, {}
        AS.diag = { dear = 0, noval = 0, other = 0, late = 0 }
        AS.state = "browse"
        local f, F = {}, Enum.AuctionHouseFilter
        if F and F.UncommonQuality and F.RareQuality then f = { F.UncommonQuality, F.RareQuality } end
        Ask("SendBrowseQuery", { searchString = "", sorts = {}, filters = f, itemClassFilters = { { classID = 2 }, { classID = 4 } } })
        tick:SetScript("OnUpdate", Tick)
        RefreshDez()
    end

    -- Achat en un clic. Une annonce a un prix fixe : on achète exactement celle affichée, ou rien.
    -- La somme est réservée sur le budget dès le clic, et rendue seulement si l'achat échoue.
    local function BuyEnd(ok, msg)
        local b, S = state.deBuying, state.deSess
        if not b then return end
        state.deBuying = nil
        state.deBuyLock = GetTime() + 0.15
        AS.gone[b.e.auc] = true
        AS.loaded = nil
        if ok then
            if S then S.n, S.gain = S.n + 1, S.gain + b.e.gain end
            local l = DB.deBuys
            l[#l + 1] = { t = time(), id = b.e.id, link = b.e.link, q = b.e.q, price = b.e.ah, de = b.e.de }
            while #l > 500 do table.remove(l, 1) end
        elseif S then S.spent = S.spent - b.e.ah end
        Log("achat dez : " .. b.e.name .. " " .. b.e.ah .. " -> " .. (ok and "acheté" or "échec") .. (S and string.format(" (budget %d / %d)", S.spent, S.budget) or ""))
        if msg then Chat(msg) end
        RefreshDez()
        HoverPrep()
    end
    local function Buy(e)
        local S = state.deSess
        if not S or not e.auc or state.deBuying or GetTime() < (state.deBuyLock or 0) then return end
        if not Hooks.AHOpen() then Chat("l'hôtel des ventes est fermé."); return end
        if Scanning() then Chat("attends la fin du scan pour acheter."); return end
        if S.spent + e.ah > S.budget then
            Log("achat refusé : budget (" .. S.spent .. " + " .. e.ah .. " > " .. S.budget .. ")")
            Chat("il reste " .. Money(S.budget - S.spent) .. " dans le budget de la session, pas assez pour cet objet. « Terminer » permet d'en choisir un autre, sans rescanner.")
            return
        end
        if GetMoney() < e.ah then Chat("pas assez d'or."); return end
        if AS.state == "prep" then return end            -- vérification en cours, prête dans un instant
        if not Fresh(e) then Prep(e); return end
        if C_AuctionHouse.IsThrottledMessageSystemReady and not C_AuctionHouse.IsThrottledMessageSystemReady() then return end
        local b = { e = e, before = GetMoney() }
        state.deBuying = b
        S.spent = S.spent + e.ah
        local ok, err = pcall(C_AuctionHouse.PlaceBid, e.auc, e.ah)
        if not ok then Log("PlaceBid : " .. tostring(err)); BuyEnd(false, "achat refusé par le jeu (détail dans /ecm log)."); return end
        RefreshDez()
        -- L'or part aussitôt qu'un achat est accepté : sans mouvement après 4 s, il n'a pas eu lieu
        C_Timer.After(4, function()
            if state.deBuying ~= b then return end
            if b.before - GetMoney() >= e.ah then BuyEnd(true); return end
            state.deLate = { e = e, money = GetMoney(), S = S, t = GetTime() }   -- au cas où la réponse arriverait très tard
            BuyEnd(nil, "« " .. e.name .. " » : le jeu n'a pas répondu, rien n'a été dépensé. Annonce retirée.")
        end)
    end
    Hooks.DezBuyState = function() return AS end

    aev:SetScript("OnEvent", function(_, event, a1, a2)
        local b = state.deBuying
        if event == "AUCTION_HOUSE_CLOSED" then
            AS.loaded = nil
            if b then BuyEnd(b.before - GetMoney() >= b.e.ah and true or nil) end
            local S = state.deSess
            if S then
                state.deSess = nil
                if S.n > 0 then Chat(string.format("session dez terminée : %d achat%s, %s dépensés. Récupère les objets dans ta boîte aux lettres.", S.n, S.n > 1 and "s" or "", Money(S.spent))) end
            end
            ScanStop(#AS.snap > 0 and "done" or "idle")   -- le scan reste en mémoire
        elseif b and (event == "PLAYER_MONEY" or event == "AUCTION_HOUSE_PURCHASE_COMPLETED") then
            if a1 == b.e.auc and event ~= "PLAYER_MONEY" or b.before - GetMoney() >= b.e.ah then BuyEnd(true) end
        elseif event == "PLAYER_MONEY" then
            local L = state.deLate
            if L and GetTime() - L.t < 30 and L.money - GetMoney() == L.e.ah then   -- achat finalement accepté
                L.S.spent, L.S.n = L.S.spent + L.e.ah, L.S.n + 1
                DB.deBuys[#DB.deBuys + 1] = { t = time(), id = L.e.id, link = L.e.link, q = L.e.q, price = L.e.ah, de = L.e.de }
                Log("achat dez confirmé en retard : " .. L.e.name)
                RefreshDez()
            end
            state.deLate = nil
        elseif b and event == "AUCTION_HOUSE_SHOW_ERROR" then
            local why = tostring(a1)
            for k, v in pairs(Enum.AuctionHouseError or {}) do if v == a1 then why = k end end
            Log("erreur HV pendant l'achat : " .. why)
            BuyEnd(false, "« " .. b.e.name .. " » : achat refusé par l'HV (" .. why .. "), rien n'a été dépensé.")
        elseif b and event == "UI_ERROR_MESSAGE" then
            if type(a2) == "string" and not (issecretvalue and issecretvalue(a2)) then Log("message du jeu pendant l'achat : " .. a2) end
            for _, g in ipairs({ "ERR_NOT_ENOUGH_MONEY", "ERR_AUCTION_DATABASE_ERROR", "ERR_AUCTION_BID_OWN", "ERR_AUCTION_HIGHER_BID", "ERR_ITEM_NOT_FOUND", "ERR_AUCTION_ITEM_NOT_FOUND" }) do
                if _G[g] and not (issecretvalue and issecretvalue(a2)) and a2 == _G[g] then BuyEnd(false, "« " .. b.e.name .. " » : achat impossible, annonce retirée de la liste."); break end
            end
        elseif event == "AUCTION_HOUSE_BROWSE_FAILURE" then
            if AS.state == "browse" then ScanStop("idle", "le scan de l'HV a échoué, réessaie.") end
        elseif AS.state == "browse" and AS.waiting and (event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED") then
            local res = C_AuctionHouse.GetBrowseResults() or {}
            AS.total = #res
            if C_AuctionHouse.HasFullBrowseResults() then
                AS.all, AS.state, AS.waiting, AS.lateEnd, AS.lateAt = {}, "filter", nil, GetTime() + 25, nil
                for _, r in ipairs(res) do if r.itemKey then AS.all[#AS.all + 1] = r end end
            else Ask("RequestMoreBrowseResults") end
            RefreshDez()
        elseif (AS.state == "search" or AS.state == "prep") and AS.waiting and event == "ITEM_SEARCH_RESULTS_UPDATED" and type(a1) == "table" and KeyID(a1) == KeyID(AS.cur.key) then
            AS.waiting = nil
            ReadLots()
            AS.loaded = { kid = AS.cur.kid, t = GetTime() }
            if AS.state == "prep" then ScanStop("done"); HoverPrep() else NextKey() end
        end
    end)
    for _, n in ipairs({ "AUCTION_HOUSE_CLOSED", "PLAYER_MONEY", "AUCTION_HOUSE_PURCHASE_COMPLETED", "AUCTION_HOUSE_SHOW_ERROR", "UI_ERROR_MESSAGE", "AUCTION_HOUSE_BROWSE_FAILURE",
        "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "ITEM_SEARCH_RESULTS_UPDATED" }) do pcall(aev.RegisterEvent, aev, n) end

    -- Clic sur « Désenchanter » : tout est revérifié juste avant de lancer le sort
    -----------------------------------------------------------------
    -- Vue « Bilan » : prix payé, ce que le dez a vraiment donné, bénéfice réel
    -----------------------------------------------------------------
    -- Une ligne de DB.deBuys = un achat (price) et/ou un dez (dt, got = { { id, quantité }, ... }, val = valeur nette ce jour-là)
    local BL = { mat = {} }
    for _, id in ipairs(MATS) do BL.mat[id] = true end
    function BL.Name(link) return type(link) == "string" and link:match("%[(.-)%]") or "" end
    -- Plus ancien achat de cet objet pas encore désenchanté (même objet et même suffixe)
    function BL.Open(id, link)
        local n = BL.Name(link)
        for _, b in ipairs(DB.deBuys) do
            if b.id == id and b.price and not b.dt then
                local m = BL.Name(b.link)
                if m == n or m == "" then return b end
            end
        end
    end
    function BL.Value(got)
        local sum = 0
        for _, g in ipairs(got) do
            local p = GetAHPrice(g[1], "sell")
            if not p then return end
            sum = sum + p * g[2]
        end
        return #got > 0 and math.floor(Net(sum) + 0.5) or nil
    end
    function BL.Counts()
        local t = {}
        for _, id in ipairs(MATS) do t[id] = C_Item.GetItemCount and C_Item.GetItemCount(id) or 0 end
        return t
    end
    function BL.Bags()   -- armes et armures des sacs : lien -> nombre
        local t = {}
        for bag = 0, 4 do
            for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
                local ci = C_Container.GetContainerItemInfo(bag, slot)
                if ci and ci.hyperlink and ci.itemID then
                    local _, _, _, _, _, class = C_Item.GetItemInfoInstant(ci.itemID)
                    if class == 2 or class == 4 then t[ci.hyperlink] = (t[ci.hyperlink] or 0) + 1 end
                end
            end
        end
        return t
    end
    function BL.Arm()   -- début du sort : photo des sacs, pour reconnaître l'objet même si le dez est lancé à la main
        local c = state.deClick
        state.deClick = nil
        BL.cur = { bags = BL.Bags(), n = BL.Counts(), e = c and GetTime() - c.t < 2 and c.e or nil }
    end
    -- Quel objet a disparu des sacs ?
    function BL.Item(P)
        if P.e then return P.e.link, P.e.id end
        local now, found = BL.Bags(), nil
        for link, n in pairs(P.bags) do
            if (now[link] or 0) < n then
                if found then return end   -- plusieurs objets partis en même temps : on ne devine pas
                found = link
            end
        end
        return found, found and tonumber(found:match("item:(%d+)"))
    end
    function BL.Save(P, got)
        BL.cur = nil
        local link, id = BL.Item(P)
        if not id then Log("bilan dez : objet non reconnu"); return end
        local b = BL.Open(id, link)
        if not b then
            local l = DB.deBuys
            b = { t = time(), id = id, link = link, q = P.e and P.e.q or nil, de = P.e and P.e.de or nil }
            l[#l + 1] = b
            while #l > 500 do table.remove(l, 1) end
        end
        b.dt, b.got, b.val = time(), got, BL.Value(got)
        local o = {}
        for _, g in ipairs(got) do o[#o + 1] = g[2] .. "x" .. g[1] end
        Log(string.format("bilan dez : %s, payé %s, reçu %s (%s), par %s", BL.Name(link), tostring(b.price), table.concat(o, " "), tostring(b.val), P.how or "?"))
        RefreshDez()
    end
    -- Butin lu dans la fenêtre du jeu ; sinon (au bout de 2 s), par différence dans les sacs
    function BL.Check(P)
        if BL.cur ~= P or not P.done then return end
        local wait = GetTime() - P.done
        if P.got then
            if BL.Item(P) or wait > 20 then BL.Save(P, P.got); return end
        elseif wait >= 2 then
            local now, got = BL.Counts(), {}
            for _, id in ipairs(MATS) do if now[id] > P.n[id] then got[#got + 1] = { id, now[id] - P.n[id] } end end
            if #got > 0 or wait > 6 then P.how = #got > 0 and "les sacs" or "rien de lu"; BL.Save(P, got); return end
        end
        C_Timer.After(0.5, function() BL.Check(P) end)
    end
    function BL.Loot(P)
        local got = {}
        for i = 1, GetNumLootItems and GetNumLootItems() or 0 do
            local link = GetLootSlotLink(i)
            local _, _, n = GetLootSlotInfo(i)
            local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
            if id and BL.mat[id] then got[#got + 1] = { id, tonumber(n) or 1 } end
        end
        if #got > 0 then P.got, P.how = got, "la fenêtre de butin"; BL.Check(P) end
    end
    local lev = CreateFrame("Frame")
    for _, n in ipairs({ "LOOT_READY", "LOOT_OPENED", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED" }) do
        if n:find("^UNIT") and lev.RegisterUnitEvent then pcall(lev.RegisterUnitEvent, lev, n, "player") else pcall(lev.RegisterEvent, lev, n) end
    end
    lev:SetScript("OnEvent", function(_, event, unit, _, spell)
        local P = BL.cur
        if event == "LOOT_READY" or event == "LOOT_OPENED" then
            if P and P.done and not P.got and GetTime() - P.done < 6 then
                local ok, err = pcall(BL.Loot, P)
                if not ok then Log("bilan dez, butin illisible : " .. tostring(err)) end
            end
            return
        end
        if unit ~= "player" or (issecretvalue and issecretvalue(spell)) or spell ~= DE_SPELL then return end
        if event == "UNIT_SPELLCAST_START" then
            if P and P.done then   -- dez enchaîné : on clôt le précédent d'abord
                if P.got then BL.Save(P, P.got) else P.done = GetTime() - 6.1; BL.Check(P) end
            end
            BL.Arm()
        elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
            if not P or P.done then BL.Arm(); P = BL.cur end
            P.done = GetTime()
            C_Timer.After(0.5, function() BL.Check(P) end)
        elseif P and not P.done then BL.cur = nil end   -- sort raté ou interrompu
    end)
    -- Colonne de la liste -> champ de la ligne du bilan
    BL.KEY = { de = "paid", ah = "val", rate = "rate", vendor = "gain", gain = "sell" }
    -- Prix de vente conseillé à l'unité, un seul par composant : le prix actuel de l'HV, ou un peu plus (10 % maximum)
    -- s'il le faut pour rembourser le prix payé en moyenne sur la période, commission comprise
    function BL.Prices(list)
        local cost, qty, P = {}, {}, {}
        for _, e in ipairs(list) do
            local b, sum = e.log, 0
            for _, g in ipairs(b.got or {}) do
                if P[g[1]] == nil then local m = GetAHPrice(g[1], "sell"); P[g[1]] = m and { market = m } or false end
                sum = sum + (P[g[1]] and P[g[1]].market * g[2] or 0)
            end
            if b.price and sum > 0 then
                for _, g in ipairs(b.got) do
                    local m = P[g[1]]
                    if m then
                        cost[g[1]] = (cost[g[1]] or 0) + b.price * m.market * g[2] / sum
                        qty[g[1]] = (qty[g[1]] or 0) + g[2]
                    end
                end
            end
        end
        for id, m in pairs(P) do
            if m then
                m.need = cost[id] and math.ceil(cost[id] / qty[id] / (1 - AHCut()) / 100) * 100 or nil
                if not m.need or m.need <= m.market then m.sell, m.col = m.market, "ff4ade80"
                elseif m.need <= m.market * 1.1 then m.sell, m.col = m.need, "ffffb35c"
                else m.sell, m.col = m.market, "fff87171" end
            end
        end
        for _, e in ipairs(list) do
            local best = 0
            for _, g in ipairs(e.log.got or {}) do   -- plusieurs composants : le plus important, le reste dans l'infobulle
                local m = P[g[1]]
                if m and m.sell * g[2] > best then best = m.sell * g[2]; e.sell, e.sellCol = m.sell, m.col end
            end
        end
        BL.P = P
    end
    -- Lignes affichées et totaux de la période choisie
    function BL.List()
        local out, T = {}, { n = 0, paid = 0, got = 0, loot = 0, lootV = 0, wait = 0, waitV = 0, unk = 0 }
        local today, now = date("%d/%m/%Y"), time()
        for i, b in ipairs(DB.deBuys) do
            local t = b.dt or b.t
            if not dv.per or dv.per == 1 and date("%d/%m/%Y", t) == today or dv.per == 7 and now - t < 7 * 86400 then
                if b.dt and not b.val and b.got and #b.got > 0 then b.val = BL.Value(b.got) end
                local name, _, q = C_Item.GetItemInfo(b.link or b.id)
                local _, _, _, _, icon = C_Item.GetItemInfoInstant(b.id)
                local e = { log = b, idx = i, t = t, id = b.id, link = b.link, q = b.q or q or 2, icon = icon,
                    name = BL.Name(b.link) ~= "" and BL.Name(b.link) or name or ItemName(b.id),
                    paid = b.price, val = b.val, verdict = "log" }
                if b.price and b.val then
                    e.gain = b.val - b.price
                    e.rate = b.price > 0 and e.gain / b.price * 100 or nil
                    T.n, T.paid, T.got = T.n + 1, T.paid + b.price, T.got + b.val
                elseif b.dt and not b.val then T.unk = T.unk + 1
                elseif b.dt then T.loot, T.lootV = T.loot + 1, T.lootV + b.val
                else T.wait, T.waitV = T.wait + 1, T.waitV + b.price end
                out[#out + 1] = e
            end
        end
        BL.Prices(out)
        local key, up = BL.KEY[dv.logSort or ""] or "t", dv.logUp
        table.sort(out, function(a, b)
            local x, y = a[key], b[key]
            if x == nil or y == nil then if (x == nil) ~= (y == nil) then return y == nil end
            elseif x ~= y then if up then return x < y else return x > y end end
            return a.idx > b.idx
        end)
        BL.T = T
        return out
    end
    function BL.Got(b)
        if not b.dt then return "|cffffb35cÀ désenchanter|r" end
        local o = {}
        for _, g in ipairs(b.got or {}) do
            local _, _, _, _, icon = C_Item.GetItemInfoInstant(g[1])
            o[#o + 1] = g[2] .. " × " .. (icon and "|T" .. icon .. ":16:16:0:0:64:64:5:59:5:59|t" or ItemName(g[1]))
        end
        return #o > 0 and table.concat(o, "   ") or "|cff8b919cNon lu|r"
    end
    function BL.Info()
        local T, o = BL.T, {}
        if T.n > 0 then
            o[1] = string.format("%d dez : payé %s, reçu %s", T.n, Money(T.paid), Money(T.got))
            o[2] = "bénéfice " .. (T.got > T.paid and "|cff4ade80+|r" or "") .. Profit(T.got - T.paid)
        end
        if T.wait > 0 then o[#o + 1] = string.format("%d à dez (payé %s)", T.wait, Money(T.waitV)) end
        if T.loot > 0 then o[#o + 1] = string.format("%d non acheté%s : %s", T.loot, T.loot > 1 and "s" or "", Money(T.lootV)) end
        if T.unk > 0 then o[#o + 1] = T.unk .. " sans valeur, non compté" .. (T.unk > 1 and "s" or "") end
        return #o > 0 and table.concat(o, "   ·   ") or "Tes achats et tes désenchantements s'enregistrent tout seuls."
    end
    function BL.Tip(r)
        local e, b = r.entry, r.entry.log
        GameTooltip:SetOwner(r, "ANCHOR_BOTTOMRIGHT")
        GameTooltip:AddLine("|c" .. QHex(e.q) .. e.name .. "|r")
        if b.price then GameTooltip:AddDoubleLine("Acheté le " .. date("%d/%m à %H:%M", b.t), Money(b.price), 0.7, 0.7, 0.7, 1, 1, 1)
        else GameTooltip:AddLine("Pas acheté avec l'addon : non compté dans le bénéfice.", 0.7, 0.7, 0.7, true) end
        if b.de then GameTooltip:AddDoubleLine("Prévu en moyenne", Money(b.de), 0.7, 0.7, 0.7, 1, 1, 1) end
        if b.dt then
            GameTooltip:AddLine("Désenchanté le " .. date("%d/%m à %H:%M", b.dt), AR())
            for _, g in ipairs(b.got or {}) do GameTooltip:AddLine(g[2] .. " × " .. ItemName(g[1]), 1, 1, 1) end
            if #(b.got or {}) == 0 then GameTooltip:AddLine("Le résultat n'a pas pu être lu.", 1, 0.7, 0.36, true)
            elseif b.val then GameTooltip:AddDoubleLine("Valeur à l'HV ce jour-là, commission déduite", Money(b.val), 0.7, 0.7, 0.7, 1, 1, 1)
            else GameTooltip:AddLine("Prix d'un composant inconnu : lance le scan des compos.", 1, 0.7, 0.36, true) end
            for _, g in ipairs(b.got or {}) do
                local m = BL.P[g[1]]
                if m then
                    GameTooltip:AddLine(" ")
                    GameTooltip:AddDoubleLine("Vente conseil, l'unité : " .. ItemName(g[1]), "|c" .. m.col .. Money(m.sell) .. "|r", 1, 1, 1, 1, 1, 1)
                    if not m.need then GameTooltip:AddLine("C'est le prix actuel à l'HV.", 0.7, 0.7, 0.7, true)
                    elseif m.need <= m.market then GameTooltip:AddLine("C'est le prix actuel à l'HV. Tu rentres dans tes frais à partir de " .. Money(m.need) .. ".", 0.7, 0.7, 0.7, true)
                    elseif m.sell == m.need then GameTooltip:AddLine("L'HV est à " .. Money(m.market) .. " : à ce prix tu perds un peu. Celui-ci rembourse tes achats, mais peut mettre plus de temps à partir.", 1, 0.7, 0.36, true)
                    else GameTooltip:AddLine("Vente à perte : il faudrait " .. Money(m.need) .. " pour rembourser tes achats, trop loin du prix de l'HV.", 1, 0.5, 0.45, true) end
                end
            end
        else GameTooltip:AddLine("Pas encore désenchanté. Si tu l'as vendu ou gardé, retire la ligne avec ×.", 1, 0.7, 0.36, true) end
        GameTooltip:Show()
    end
    Hooks.DezBilan = BL

    local function PreDez(b)
        local e, why = b.entry, nil
        b:SetAttribute("type", nil)
        b.fired = false
        if not e or e.verdict ~= "de" then return end
        local now = GetTime()
        if InCombatLockdown() then why = "impossible en combat."
        elseif now < (state.deLock or 0) or (UnitCastingInfo and UnitCastingInfo("player")) then return   -- double clic ou sort en cours
        elseif e.q >= 4 then why = "les objets épiques ne se désenchantent pas depuis cette liste, par sécurité."
        elseif not ((IsPlayerSpell and IsPlayerSpell(DE_SPELL)) or (IsSpellKnown and IsSpellKnown(DE_SPELL))) then why = "tu ne connais pas le sort Désenchanter."
        else
            local ci = C_Container.GetContainerItemInfo(e.bag, e.slot)
            if not ci or ci.hyperlink ~= e.link or ci.isLocked then why = "l'objet a bougé, la liste est actualisée."; RefreshDez()
            elseif InSet(e.bag, e.slot) then why = "cet objet fait partie d'un ensemble d'équipement."; RefreshDez() end
        end
        if why then Chat(why); return end
        b:SetAttribute("type", "spell")
        b:SetAttribute("spell", (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(DE_SPELL)) or (GetSpellInfo and GetSpellInfo(DE_SPELL)))
        b:SetAttribute("target-bag", e.bag)
        b:SetAttribute("target-slot", e.slot)
        b.fired = true
        state.deClick = { e = e, t = GetTime() }
        Log("désenchanter : " .. e.name .. " (sac " .. e.bag .. ", case " .. e.slot .. ")")
    end
    local function PostDez(b)
        b:SetAttribute("type", nil)
        if b.fired then b.fired = false; state.deLock = GetTime() + 1; return end
        local e = b.entry
        if e and e.verdict == "buy" then Buy(e)
        elseif e and e.verdict == "back" then DB.deIgnore[e.id] = nil; RefreshDez() end
    end

    local function Search(e, retried)
        if Scanning() then Chat("scan de l'HV en cours, attends qu'il se termine."); return end
        if not Hooks.AHOpen() then Chat("ouvre l'hôtel des ventes d'abord."); return end
        local A = HasAuc() and Auctionator.API.v1
        if not A then Chat("Auctionator introuvable : recherche impossible."); return end
        local names, terms, missing = {}, {}, false
        local function Add(name) names[#names + 1] = name; terms[#terms + 1] = { searchString = name, isExact = true } end
        if not e.bound and e.name then Add(e.name) end   -- un objet lié ne se vend pas : seulement ses composants
        for _, l in ipairs(e.lots or {}) do
            local n = l[2] > 0 and C_Item.GetItemNameByID and C_Item.GetItemNameByID(l[1])
            if n then Add(n) elseif l[2] > 0 then missing = true; if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(l[1]) end end
        end
        if missing and not retried then C_Timer.After(0.6, function() Search(e, true) end); return end
        if #names == 0 then Chat("rien à chercher pour cet objet."); return end
        local ok = A.MultiSearchAdvanced and pcall(A.MultiSearchAdvanced, ADDON, terms)
        if not ok then ok = A.MultiSearchExact and pcall(A.MultiSearchExact, ADDON, names) end
        if not ok then Chat("recherche refusée par Auctionator."); return end
        for _, d in ipairs({ 3, 8 }) do C_Timer.After(d, function() Hooks.DezSoon() end) end   -- relit les prix
    end

    local function RowTip(r)
        local e = r.entry
        if e and e.log then BL.Tip(r); return end
        if not e or not e.lots then return end
        GameTooltip:SetOwner(r, "ANCHOR_BOTTOMRIGHT")
        GameTooltip:AddLine("|c" .. QHex(e.q) .. e.name .. "|r")
        GameTooltip:AddLine("Ce que le désenchantement peut donner", AR())
        if #e.lots == 0 then GameTooltip:AddLine("Résultat inconnu pour ce niveau d'objet (" .. tostring(e.lvl) .. ").", 1, 0.7, 0.36, true) end
        if e.guess then GameTooltip:AddLine("Estimation : pas de statistiques sûres pour ce type d'objet.", 1, 0.7, 0.36, true) end
        for _, l in ipairs(e.lots) do
            GameTooltip:AddDoubleLine(string.format("%s %%  %s", (string.format("%.1f", l[3]):gsub("%.0$", "")), ItemName(l[1])),
                l[2] == 0 and "trop rare, non compté" or l.price and (Money(l.price) .. "/u") or "prix introuvable", 1, 1, 1, 0.8, 0.8, 0.8)
        end
        if e.de then GameTooltip:AddDoubleLine("En moyenne, commission déduite", Money(e.de), 0.7, 0.7, 0.7, 1, 1, 1) end
        local paid = not e.auc and BL.Open(e.id, e.link)
        if paid then GameTooltip:AddDoubleLine("Tu l'as payé", Money(paid.price), 0.7, 0.7, 0.7, 1, 1, 1) end
        GameTooltip:AddLine(" ")
        if e.auc then
            GameTooltip:AddDoubleLine("Prix de l'annonce", Money(e.ah), 0.7, 0.7, 0.7, 1, 1, 1)
            GameTooltip:AddLine("Le dez peut donner moins que cette moyenne.", 1, 0.7, 0.36, true)
        elseif e.bound then GameTooltip:AddLine("Objet lié : invendable à l'hôtel des ventes.", 0.7, 0.7, 0.7, true)
        elseif not e.ah then GameTooltip:AddLine("Aucun prix connu à l'hôtel des ventes.", 0.7, 0.7, 0.7, true)
        elseif not state.deKnown then GameTooltip:AddLine("Ventes par jour inconnues (données TSM absentes) : l'HV est comptée quand même.", 0.7, 0.7, 0.7, true)
        elseif not e.ahOK then
            GameTooltip:AddLine(string.format("HV non comptée : %s. Minimum demandé : %s par jour.",
                e.rate and (e.rate < 0.05 and "presque aucune vente" or Num(e.rate) .. " vendu(s) par jour") or "aucune vente connue dans la région", Num(DB.deMinSold or 1)), 1, 0.5, 0.45, true)
        else GameTooltip:AddLine("Se vend correctement : " .. Num(e.rate) .. " par jour (moyenne régionale TSM).", 0.4, 0.9, 0.5, true) end
        if e.verdict == "set" then GameTooltip:AddLine("Fait partie d'un ensemble d'équipement : protégé, impossible à dez d'ici.", 1, 0.7, 0.36, true)
        elseif e.verdict == "ah" then GameTooltip:AddLine("Pas conseillé à dez : la vente à l'HV rapporte plus.", 1, 0.7, 0.36, true)
        elseif e.verdict == "vendor" then GameTooltip:AddLine("Pas conseillé à dez : le marchand paie plus.", 1, 0.7, 0.36, true)
        elseif e.verdict == "missing" then GameTooltip:AddLine("Il manque le prix d'un composant : lance « Scanner ».", 1, 0.7, 0.36, true) end
        if e.need then GameTooltip:AddLine("Enchantement " .. e.need .. " requis.", 1, 0.5, 0.45) end
        GameTooltip:Show()
    end

    local function DRow(i)
        local r = drows[i]
        if r then return r end
        r = CreateFrame("Button", nil, dv.content)
        r:SetHeight(ROWH)
        r:SetPoint("TOPLEFT", dv.content, "TOPLEFT", 0, -(i - 1) * ROWH)
        r:SetPoint("TOPRIGHT", dv.content, "TOPRIGHT", 0, -(i - 1) * ROWH)
        r.bg = r:CreateTexture(nil, "BACKGROUND"); r.bg:SetAllPoints()
        r.bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.03 or 0)
        r.hl = r:CreateTexture(nil, "BACKGROUND", nil, 1); r.hl:SetAllPoints(); r.hl:SetColorTexture(1, 1, 1, 0.06); r.hl:SetAlpha(0)
        r.aCur, r.aTarget = 0, 0
        r.aApply = function(self, t) self.hl:SetAlpha(t) end
        r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(24, 24); r.icon:SetPoint("LEFT", 10, 0); r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = Label(r, 11, C.text, "LEFT"); r.name:SetWordWrap(false)
        r.name:SetPoint("LEFT", 44, 0); r.name:SetPoint("RIGHT", r, "RIGHT", -NAME_R, 0)
        r.f = {}
        for _, c in ipairs(COLD) do
            local fs = Label(r, 11, C.text, "RIGHT")
            fs:SetPoint("RIGHT", r, "RIGHT", -c[3], 0); fs:SetWidth(c[4]); fs:SetWordWrap(false)
            r.f[c[1]] = fs
        end
        local b = FlatButton(r, 114, 22, "", "InsecureActionButtonTemplate")
        b:SetPoint("RIGHT", -30, 0)
        b:RegisterForClicks("LeftButtonUp"); b:SetAttribute("useOnKeyDown", false)
        b:SetScript("PreClick", PreDez); b:SetScript("PostClick", PostDez)
        b.aApply = function(self, t)
            local v = self.vcol or C.muted
            self:SetBackdropBorderColor(Mix(C.border, v, 0.45 + 0.45 * t))
            self:SetBackdropColor(Mix(C.panel, v, 0.06 + 0.16 * t))
            self.text:SetTextColor(v[1], v[2], v[3], 1)
        end
        r.act = b
        r.got = Label(r, 11, C.text, "CENTER"); r.got:SetPoint("RIGHT", -30, 0); r.got:SetWidth(114); r.got:SetWordWrap(false)
        local x = CreateFrame("Button", nil, r)
        x:SetSize(20, 20); x:SetPoint("RIGHT", -6, 0)
        x.t = Label(x, 15, C.muted, "CENTER"); x.t:SetPoint("CENTER"); x.t:SetText("×")
        x.aCur, x.aTarget = 0, 0
        x.aApply = function(self, t) self.t:SetTextColor(Mix(C.muted, { 1, 0.55, 0.5, 1 }, t)) end
        x:SetScript("OnEnter", function(self)
            AnimTo(self, 1)
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            if r.entry and r.entry.log then
                GameTooltip:AddLine("Retirer cette ligne du bilan", 1, 1, 1)
                GameTooltip:AddLine("Définitif : elle ne comptera plus dans les totaux.", 0.75, 0.75, 0.75, true); GameTooltip:Show(); return
            end
            GameTooltip:AddLine("Ignorer cet objet", 1, 1, 1)
            GameTooltip:AddLine("Tous les exemplaires seront cachés. Pour le remettre : bouton « Ignorés ».", 0.75, 0.75, 0.75, true); GameTooltip:Show()
        end)
        x:SetScript("OnLeave", function(self) AnimTo(self, 0); GameTooltip:Hide() end)
        x:SetScript("OnClick", function()
            local e = r.entry
            if e and e.log then
                for i, b in ipairs(DB.deBuys) do if b == e.log then table.remove(DB.deBuys, i); break end end
                RefreshDez()
            elseif e and e.lots then
                DB.deIgnore[e.id] = e.link
                RefreshDez()
            end
        end)
        r.x = x
        r:SetScript("OnEnter", function(self) AnimTo(self, 1); RowTip(self); if self.entry and self.entry.auc then HoverPrep() end end)
        b:HookScript("OnEnter", function(self) if self.entry and self.entry.auc then HoverPrep() end end)
        r:SetScript("OnLeave", function(self) AnimTo(self, 0); GameTooltip:Hide() end)
        r:SetScript("OnClick", function(self)
            if not self.entry then return end
            if IsShiftKeyDown() then LinkItem(self.entry.id) elseif not self.entry.log then Search(self.entry) end
        end)
        drows[i] = r
        return r
    end

    local function Grey(t) return "|cff8b919c" .. t .. "|r" end

    RefreshDez = function()
        if not dv or not frame:IsShown() or DB.tab ~= "de" then return end
        NormalizeSource()
        dv.tsm:SetShown(HasTSM()); dv.auc:SetShown(HasAuc())
        dv.tsm:SetActive(DB.source == "TSM"); dv.auc:SetActive(DB.source ~= "TSM")
        dv.scan:SetAlpha(Hooks.AHOpen() and 1 or 0.5)   -- estompé tant que l'hôtel des ventes est fermé
        for q = 2, 4 do dv["q" .. q]:SetChecked(DB["deQ" .. q]) end
        dv.only:SetChecked(DB.deOnly)
        if not dv.rate:HasFocus() then dv.rate:SetText(Num(DB.deMinSold or 1)) end
        local nIgn = 0
        for _ in pairs(DB.deIgnore) do nIgn = nIgn + 1 end
        local buy, log = dv.view == "buy", dv.view == "log"
        local S = state.deSess
        local ignView = dv.ignView and not buy and not log
        dv.vBag:SetActive(not buy and not log); dv.vBuy:SetActive(buy); dv.vLog:SetActive(log)
        for _, w in ipairs(dv.bagUI) do w:SetShown(not buy and not log) end
        for _, w in ipairs(dv.logUI) do w:SetShown(log) end
        for _, w in ipairs({ dv.q2, dv.q3, dv.scan }) do w:SetShown(not log) end
        if log then
            dv.tsm:Hide(); dv.auc:Hide()
            for _, b in ipairs(dv.logUI) do b:SetActive(b.per == dv.per) end
        end
        dv.info:SetPoint("RIGHT", dv, "TOPRIGHT", log and 0 or -200, -42)
        for _, w in ipairs(dv.buyUI) do w:SetShown(buy) end
        dv.warn:SetShown(buy and not S)
        dv.fin:SetShown(buy and S and true or false)
        if buy then
            for eb, v in pairs({ [dv.margin] = DB.deMargin or 20, [dv.maxP] = DB.deMaxPrice or 5, [dv.budget] = DB.deBudget or 20 }) do
                if not eb:HasFocus() then eb:SetText(Num(v)) end
            end
            dv.scan.text:SetText(Scanning() and "Arrêter le scan" or #AS.snap == 0 and "Scanner l'HV"
                or AS.todo > 0 and string.format("Vérifier la suite (%d)", AS.todo) or "Rescanner l'HV")
            dv.scan:SetAlpha(S and Hooks.AHOpen() and 1 or 0.5)
        end
        dv.ign:SetActive(ignView)
        dv.ign.text:SetText(ignView and "Retour" or string.format("Ignorés (%d)", nIgn))
        local list
        if ignView then
            list = {}
            for id, link in pairs(DB.deIgnore) do
                local name, _, q = C_Item.GetItemInfo(id)
                local _, _, _, _, icon = C_Item.GetItemInfoInstant(id)
                list[#list + 1] = { id = id, link = link, name = name or ItemName(id), q = q or 1, icon = icon, verdict = "back" }
            end
            table.sort(list, function(a, b) return a.name < b.name end)
        elseif buy then
            list = {}
            if S and AS.state ~= "browse" and AS.state ~= "filter" then
                BuildRows()
                for _, e in ipairs(AS.rows) do list[#list + 1] = e end
            end
            SortList(list)
        elseif log then list = BL.List()
        else list = ScanBags() end
        -- la liste a changé sous la souris : court délai avant d'accepter un nouveau clic
        local sig = {}
        for _, e in ipairs(list) do sig[#sig + 1] = (e.bag or "") .. ":" .. (e.slot or "") .. ":" .. (e.auc or e.id) end
        sig = table.concat(sig, ",")
        if sig ~= dv.sig then dv.sig = sig; state.deLock = math.max(state.deLock or 0, GetTime() + 0.6) end

        if not ignView and not buy and not log then
            local nm, k = {}, 0
            for _, e in ipairs(state.deAll or {}) do if not e.bound and not nm[e.name] then nm[e.name] = true; k = k + 1 end end
            dv.scan.text:SetText(string.format("Scanner compos + objets (%d)", dv.scanN + k))
        end
        local n, total = 0, 0
        for i, e in ipairs(list) do
            local r = DRow(i)
            r.entry, r.act.entry = e, e
            r:Show()
            r.icon:SetTexture(e.icon)
            r.name:SetText("|c" .. QHex(e.q) .. e.name .. "|r")
            local f = r.f
            r.act:SetShown(not log); r.got:SetShown(log)
            if ignView then for _, fs in pairs(f) do fs:SetText("") end
            elseif log then
                f.de:SetText(e.paid and Money(e.paid) or Grey("non acheté"))
                f.ah:SetText(e.val and Money(e.val) or Grey("—"))
                f.rate:SetText(e.rate and string.format("%d %%", e.rate) or Grey("—"))
                f.vendor:SetText(e.gain and ((e.gain > 0 and "|cff4ade80+|r" or "") .. Profit(e.gain)) or Grey("—"))
                f.gain:SetText(e.sell and "|c" .. e.sellCol .. Money(e.sell) .. "|r" or Grey("—"))
                r.got:SetText(BL.Got(e.log))
            else
                f.de:SetText(e.de and Money(e.de) or Grey("?"))
                f.ah:SetText(e.bound and Grey("lié") or e.ah and (e.ahOK and Money(e.ah) or Grey(Money(e.ah))) or Grey("—"))
                if e.auc then f.rate:SetText(string.format("%d %%", e.rate))
                elseif e.bound then f.rate:SetText("")
                elseif e.rate then f.rate:SetText("|c" .. (e.rate >= (DB.deMinSold or 1) and "ff4ade80" or "fff87171") .. (e.rate > 0 and e.rate < 0.05 and "< 0,1" or Num(e.rate)) .. "|r")
                else f.rate:SetText(Grey("?")) end
                f.vendor:SetText(e.vendor and Money(e.vendor) or Grey("—"))
                f.gain:SetText(e.gain and ((e.gain > 0 and "|cff4ade80+|r" or "") .. Profit(e.gain)) or Grey("—"))
                if e.verdict == "de" then n = n + 1; total = total + e.gain end
            end
            local v = VERDICT[e.verdict] or VERDICT.set
            r.act.vcol = v[2]; r.act.text:SetText(v[1])
            r.act:EnableMouse(e.verdict == "de" or e.verdict == "back" or e.verdict == "buy")
            if e.auc then   -- achat en cours, ou trop cher pour ce qui reste du budget
                if state.deBuying and state.deBuying.e.auc == e.auc then r.act.text:SetText("Achat...")
                elseif AS.state == "prep" and AS.cur == e.s then r.act.text:SetText("Vérif...")
                elseif S and S.spent + e.ah > S.budget then r.act.vcol = VERDICT.set[2]; r.act.text:SetText("Hors budget") end
            end
            r.act.aCur, r.act.aTarget = 0, 0
            r.act.aApply(r.act, 0)
            r.x:SetShown(not ignView)
            r:SetAlpha((e.verdict == "rank" or e.verdict == "set") and 0.55 or 1)
        end
        for i = #list + 1, #drows do drows[i]:Hide(); drows[i].entry, drows[i].act.entry = nil, nil end
        dv.content:SetHeight(math.max(1, #list * ROWH))
        local maxS = math.max(0, #list * ROWH - dv.sf:GetHeight())
        if dv.sf:GetVerticalScroll() > maxS then dv.sf:SetVerticalScroll(maxS) end
        dv.empty:SetShown(#list == 0)
        if buy and not S then dv.empty:Hide() end
        dv.empty:SetText(log and (dv.per and "Rien sur cette période." or "Aucun achat ni désenchantement enregistré pour l'instant.") or ignView and "Aucun objet ignoré." or buy and (Scanning() and "Scan de l'hôtel des ventes en cours..."
            or #AS.snap > 0 and "Aucune annonce avec ces réglages. Baisse la marge : le tri se fait sans rescanner." or "Clique sur « Scanner l'HV » pour commencer.") or "Aucun objet à désenchanter dans tes sacs avec ces filtres.")
        for key, h in pairs(dv.heads) do
            local on = (log and dv.logSort or not log and (DB.deSort or "gain")) == key and not ignView
            h.fs:SetTextColor(unpack(on and C.accent or C.chalk))
            h.fs:SetText(log and h.logT or buy and h.buyT or h.bagT)
        end
        dv.hn:SetText(log and "OBJET" or buy and "OBJET À L'HV" or "OBJET DU SAC"); dv.ha:SetText(log and "OBTENU" or buy and "" or "CONSEIL")
        dv.hint:SetText(buy and "« Acheter » : achat immédiat, sans confirmation   ·   Clic : voir à l'HV   ·   × : ignorer cet objet" or log and "Survol : détail   ·   Maj + clic : lien   ·   × : retirer la ligne   ·   « Reçu » : commission déduite   ·   « Vente conseil » : prix à l'unité" or dv.hintBag)
        if buy then
            local t
            if not S then t = "Session non commencée"
            elseif AS.state == "browse" then t = string.format("Lecture de l'HV : %d objets", AS.total or 0)
            elseif AS.state == "filter" then t = "Tri des objets..."
            elseif AS.state == "search" then t = string.format("Vérification %d / %d · %d annonce%s", AS.idx, #AS.keys, #AS.rows, #AS.rows > 1 and "s" or "")
            else
                t = string.format("%d annonce%s", #AS.rows, #AS.rows > 1 and "s" or "")
                if AS.time then local m = math.floor((GetTime() - AS.time) / 60); t = t .. " · scan " .. (m < 1 and "à l'instant" or "il y a " .. m .. " min") end
            end
            if S then t = t .. string.format(" · %d acheté%s · dépensé %s sur %s", S.n, S.n > 1 and "s" or "", S.spent > 0 and Money(S.spent) or "0", Money(S.budget)) end
            dv.info:SetText(t)
        elseif log then dv.info:SetText(BL.Info())
        elseif ignView then dv.info:SetText("Objets ignorés : clique sur « Remettre » pour qu'un objet revienne dans la liste.")
        else
            local t = string.format("%d objet%s", #list, #list > 1 and "s" or "")
            if state.deRank then t = t .. " · Enchantement " .. state.deRank end
            t = t .. string.format(" · %d à désenchanter", n)
            if n > 0 then t = t .. " : +" .. Money(total) .. " par rapport à la vente" end
            if not state.deKnown then t = t .. " · |cffffb35cventes par jour indisponibles (données TSM absentes)|r" end
            dv.info:SetText(t)
        end
    end
    Hooks.RefreshDez = RefreshDez
    Hooks.DezSoon = function()
        if state.deSoon or not dv or dv.view == "buy" or DB.tab ~= "de" or not frame:IsShown() then return end
        state.deSoon = true
        C_Timer.After(0.25, function() state.deSoon = false; RefreshDez() end)
    end

    Hooks.BuildDez = function()
        dv = CreateFrame("Frame", nil, frame)
        dv:SetPoint("TOPLEFT", 16, -104); dv:SetPoint("BOTTOMRIGHT", -16, 14)
        dv:Hide()
        frame.dv = dv
        dv.tsm = FlatButton(dv, 60, 24, "TSM"); dv.tsm:SetPoint("TOPLEFT", 0, 0)
        dv.tsm:SetScript("OnClick", function() DB.source = "TSM"; Changed() end)
        dv.auc = FlatButton(dv, 90, 24, "Auctionator"); dv.auc:SetPoint("LEFT", dv.tsm, "RIGHT", 4, 0)
        dv.auc:SetScript("OnClick", function() DB.source = "Auctionator"; Changed() end)
        local prev = dv.auc
        for _, c in ipairs({ { "q2", "Vert", "deQ2" }, { "q3", "Bleu", "deQ3" }, { "q4", "Épique", "deQ4" }, { "only", "À dez seulement", "deOnly" } }) do
            local ch = Checkbox(dv, c[2])
            ch:SetPoint("LEFT", prev, "RIGHT", prev == dv.auc and 14 or 6, 0)
            ch:SetScript("OnClick", function() DB[c[3]] = not DB[c[3]]; Changed() end)
            dv[c[1]] = ch; prev = ch
        end
        dv.ign = FlatButton(dv, 88, 24, "Ignorés"); dv.ign:SetPoint("TOPRIGHT", 0, 0)
        dv.ign:SetScript("OnClick", function() dv.ignView = not dv.ignView; dv.sf:SetVerticalScroll(0); RefreshDez() end)
        local eb = CreateFrame("EditBox", nil, dv, "BackdropTemplate")
        eb:SetSize(40, 24); eb:SetPoint("RIGHT", dv.ign, "LEFT", -10, 0)
        eb:SetAutoFocus(false); eb:SetMaxLetters(4)
        SetFontSafe(eb, 12); eb:SetJustifyH("CENTER"); eb:SetTextColor(unpack(C.text))
        Skin(eb, C.panel, C.border)
        eb:SetScript("OnEnterPressed", eb.ClearFocus)
        eb:SetScript("OnEscapePressed", function(self) self.cancel = true; self:ClearFocus() end)
        eb:SetScript("OnEditFocusGained", function(self) self:SetBackdropBorderColor(unpack(C.accent)); self:HighlightText() end)
        eb:SetScript("OnEditFocusLost", function(self)
            self:SetBackdropBorderColor(unpack(C.border))
            local v = tonumber((self:GetText():gsub(",", ".")))
            if v and not self.cancel then DB.deMinSold = math.max(0, math.min(9999, v)) end
            self.cancel = nil
            RefreshDez()
        end)
        eb:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM"); GameTooltip:AddLine("Ventes par jour minimum", 1, 1, 1)
            GameTooltip:AddLine("En dessous, l'objet part trop rarement : son prix HV n'est pas compté dans le conseil. Moyenne régionale de TSM. 0 = toujours compter l'HV. Exemple : 0,5 = une vente tous les deux jours.", 0.8, 0.8, 0.8, true); GameTooltip:Show()
        end)
        eb:SetScript("OnLeave", function() GameTooltip:Hide() end)
        dv.rate = eb
        local rl = Label(dv, 11, C.text, "RIGHT"); rl:SetPoint("RIGHT", eb, "LEFT", -8, 0); rl:SetText("Vendus/jour min")
        dv.bagUI = { dv.q4, dv.only, dv.ign, eb, rl }
        dv.buyUI = {}
        -- champ numérique relié à un réglage
        local function Field(parent, w, key, def, lo, hi, tip)
            local f = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
            f:SetSize(w, 24); f:SetAutoFocus(false); f:SetMaxLetters(6)
            SetFontSafe(f, 12); f:SetJustifyH("CENTER"); f:SetTextColor(unpack(C.text))
            Skin(f, C.panel, C.border)
            f:SetScript("OnEnterPressed", f.ClearFocus)
            f:SetScript("OnEscapePressed", function(self) self.cancel = true; self:ClearFocus() end)
            local function Take(self)
                local v = tonumber((self:GetText():gsub(",", ".")))
                if v then DB[key] = math.max(lo, math.min(hi, v)) end
            end
            f:SetScript("OnEditFocusGained", function(self) self.prev = DB[key]; self:SetBackdropBorderColor(unpack(C.accent)); self:HighlightText() end)
            f:SetScript("OnTextChanged", function(self, user)
                if not user then return end
                self.n = (self.n or 0) + 1
                local n = self.n
                C_Timer.After(0.6, function() if self.n == n and self:HasFocus() then Take(self); Changed() end end)
            end)
            f:SetScript("OnEditFocusLost", function(self)
                self:SetBackdropBorderColor(unpack(C.border))
                self.n = (self.n or 0) + 1
                if self.cancel then DB[key] = self.prev or DB[key] else Take(self) end
                self.cancel = nil
                self:SetText(Num(DB[key] or def))
                if not dv.quiet then Changed() end
            end)
            f:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_BOTTOM"); GameTooltip:AddLine(tip, 1, 1, 1, true); GameTooltip:Show() end)
            f:SetScript("OnLeave", function() GameTooltip:Hide() end)
            return f
        end
        -- cliquer sur un bouton ne quitte pas un champ : on valide ce qui est tapé avant d'agir
        function dv.Commit()
            dv.quiet = true
            for _, f in ipairs({ dv.margin, dv.maxP, dv.budget }) do if f:HasFocus() then f:ClearFocus() end end
            dv.quiet = nil
        end
        dv.fin = FlatButton(dv, 88, 24, "Terminer"); dv.fin:SetPoint("TOPRIGHT", 0, 0)
        dv.fin:SetScript("OnClick", function()
            if state.deBuying then return end
            local S = state.deSess
            state.deSess = nil
            if S and S.n > 0 then Chat(string.format("session dez terminée : %d achat%s, %s dépensés. Récupère les objets dans ta boîte aux lettres.", S.n, S.n > 1 and "s" or "", Money(S.spent))) end
            ScanStop(#AS.snap > 0 and "done" or "idle")
        end)
        dv.maxP = Field(dv, 44, "deMaxPrice", 5, 0.01, 99999, "Prix maximum pour un seul objet, en or. La liste se met à jour sans rescanner.")
        dv.maxP:SetPoint("TOPRIGHT", -98, 0)
        local ml = Label(dv, 11, C.text, "RIGHT"); ml:SetPoint("RIGHT", dv.maxP, "LEFT", -8, 0); ml:SetText("Prix max (po)")
        dv.margin = Field(dv, 40, "deMargin", 20, 0, 999, "Marge minimum entre le prix d'achat et la valeur moyenne du dez, en %. 0 = tout ce qui ne perd pas en moyenne. La liste se met à jour sans rescanner.")
        dv.margin:SetPoint("RIGHT", ml, "LEFT", -14, 0)
        local gl = Label(dv, 11, C.text, "RIGHT"); gl:SetPoint("RIGHT", dv.margin, "LEFT", -8, 0); gl:SetText("Marge min %")
        for _, w in ipairs({ dv.maxP, ml, dv.margin, gl }) do dv.buyUI[#dv.buyUI + 1] = w end
        -- choix de la vue, à gauche de la ligne d'infos
        dv.vBag = FlatButton(dv, 72, 20, "Mes sacs"); dv.vBag:SetPoint("TOPLEFT", 0, -32)
        dv.vBuy = FlatButton(dv, 66, 20, "Acheter"); dv.vBuy:SetPoint("LEFT", dv.vBag, "RIGHT", 4, 0)
        dv.vBag:SetScript("OnClick", function() dv.view = nil; dv.sf:SetVerticalScroll(0); RefreshDez() end)
        dv.vBuy:SetScript("OnClick", function() dv.view = "buy"; dv.ignView = nil; dv.sf:SetVerticalScroll(0); RefreshDez() end)
        -- avertissement avant la session d'achat
        local wn = CreateFrame("Frame", nil, dv, "BackdropTemplate")
        wn:SetSize(500, 262); wn:SetPoint("TOP", 0, -102); wn:SetFrameLevel(dv:GetFrameLevel() + 20); wn:EnableMouse(true)
        Skin(wn, Hooks.fx and C.card or C.panel, C.border, "s")
        local wt = Label(wn, 14, { 1, 0.70, 0.36, 1 }, "CENTER"); wt:SetPoint("TOP", 0, -18); wt:SetText("Avant de commencer la session")
        for i, t in ipairs({ "Chaque clic sur « Acheter » dépense ton or tout de suite, sans confirmation.",
            "La valeur du dez est une moyenne : un objet peut rapporter moins que son prix.",
            "Scanne d'abord les compos dans « Mes sacs » : de vieux prix faussent tout.",
            "Les achats sont bloqués dès que le budget ci-dessous est atteint." }) do
            local d = Label(wn, 11, C.accent, "LEFT"); d:SetPoint("TOPLEFT", 22, -28 - i * 24); d:SetText("•"); OnAccent(function() d:SetTextColor(unpack(C.accent)) end)
            local l = Label(wn, 11, C.text, "LEFT"); l:SetPoint("TOPLEFT", 36, -28 - i * 24); l:SetText(t)
        end
        dv.budget = Field(wn, 60, "deBudget", 20, 0.01, 99999, "Somme maximum dépensée pendant cette session, en or.")
        dv.budget:SetPoint("TOP", 60, -164)
        local bl = Label(wn, 12, C.text, "RIGHT"); bl:SetPoint("RIGHT", dv.budget, "LEFT", -10, 0); bl:SetText("Budget de la session (po)")
        local go = FlatButton(wn, 200, 28, "J'ai compris, commencer"); go:SetPoint("BOTTOM", 0, 20); go:SetActive(true)
        go:SetScript("OnClick", function()
            dv.Commit()
            if not Hooks.AHOpen() then Chat("ouvre l'hôtel des ventes d'abord."); return end
            Log("session dez : budget " .. tostring(DB.deBudget) .. " po, prix max " .. tostring(DB.deMaxPrice) .. " po, marge " .. tostring(DB.deMargin) .. " %")
            state.deSess = { budget = math.floor((DB.deBudget or 20) * 10000 + 0.5), spent = 0, n = 0, gain = 0 }
            -- un scan de moins de 30 minutes est réutilisé
            if #AS.snap > 0 and AS.time and GetTime() - AS.time < 1800 then Changed() else ScanStart() end
            RefreshDez()
        end)
        dv.warn, dv.go = wn, go

        dv.vLog = FlatButton(dv, 54, 20, "Bilan"); dv.vLog:SetPoint("LEFT", dv.vBuy, "RIGHT", 4, 0)
        dv.vLog:SetScript("OnClick", function() dv.view = "log"; dv.ignView = nil; dv.sf:SetVerticalScroll(0); RefreshDez() end)
        dv.logUI = {}
        for i, c in ipairs({ { "Aujourd'hui", 90, 1 }, { "7 jours", 66, 7 }, { "Tout", 54 } }) do
            local b = FlatButton(dv, c[2], 24, c[1])
            if i == 1 then b:SetPoint("TOPLEFT", 0, 0) else b:SetPoint("LEFT", dv.logUI[i - 1], "RIGHT", 4, 0) end
            b.per = c[3]
            b:SetScript("OnClick", function() dv.per = c[3]; dv.sf:SetVerticalScroll(0); RefreshDez() end)
            dv.logUI[i] = b
        end

        dv.info = Label(dv, 10, C.muted, "LEFT")
        dv.info:SetPoint("LEFT", dv.vLog, "RIGHT", 12, 0); dv.info:SetWordWrap(false)
        -- Mise à jour des prix des composants (hôtel des ventes ouvert)
        local sc = FlatButton(dv, 190, 20, "Scanner")
        sc:SetPoint("TOPRIGHT", 0, -32)
        dv.scanN = #MATS
        sc:SetScript("OnClick", function()
            dv.Commit()
            if dv.view ~= "buy" then
                if not Scanning() then Hooks.ScanComponents(Hooks.DezTargets) end
            elseif Scanning() then ScanStop("done")
            elseif state.deSess then
                if #AS.snap > 0 and AS.todo > 0 and not IsShiftKeyDown() then Verify() else ScanStart() end
            else Chat("lis l'avertissement et commence la session d'abord.") end
        end)
        sc:HookScript("OnEnter", function(self)
            if dv.view == "buy" then
                GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
                GameTooltip:AddLine("Scanner l'hôtel des ventes", 1, 1, 1)
                GameTooltip:AddLine("Cherche les armes et armures vendues moins cher que leur valeur au dez. Les " .. MAXKEYS .. " objets les plus prometteurs sont vérifiés d'affilée.", 0.75, 0.75, 0.75, true)
                GameTooltip:AddLine("Le scan reste en mémoire : change la marge, le prix ou la qualité, la liste se trie toute seule.", 0.75, 0.75, 0.75, true)
                if #AS.snap > 0 then GameTooltip:AddLine("Maj + clic : tout rescanner.", 0.6, 0.8, 1, true) end
                GameTooltip:Show()
                return
            end
            local noPrice, oldest = 0, nil
            local A = HasAuc() and Auctionator.API.v1
            for _, id in ipairs(MATS) do
                if not GetAHPrice(id, "sell") then noPrice = noPrice + 1 end
                if A and A.GetAuctionAgeByItemID then
                    local ok, age = pcall(A.GetAuctionAgeByItemID, ADDON, id)
                    if ok and type(age) == "number" then oldest = math.max(oldest or 0, age) end
                end
            end
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:AddLine("Scanner les composants et mes objets", 1, 1, 1)
            GameTooltip:AddLine("Cherche dans Auctionator toutes les poussières, essences, éclats et cristaux, plus les objets non liés de la liste, puis relit les prix.", 0.75, 0.75, 0.75, true)
            if noPrice > 0 then GameTooltip:AddLine(noPrice .. " composant" .. (noPrice > 1 and "s" or "") .. " sans prix connu.", 1, 0.7, 0.36) end
            if oldest and DB.source ~= "TSM" then GameTooltip:AddLine("Prix Auctionator le plus ancien : " .. (oldest == 0 and "aujourd'hui" or oldest .. " jour" .. (oldest > 1 and "s" or "")) .. ".", 0.75, 0.75, 0.75) end
            if not Hooks.AHOpen() then GameTooltip:AddLine("Ouvre l'hôtel des ventes pour lancer le scan.", 1, 0.5, 0.45) end
            GameTooltip:Show()
        end)
        sc:HookScript("OnLeave", function() GameTooltip:Hide() end)
        dv.scan = sc
        dv.info:SetPoint("RIGHT", dv, "TOPRIGHT", -200, -42)
        if ROUND then Hooks.FxPanel(dv, 0, -60, 0, 24) end

        local head = CreateFrame("Frame", nil, dv)
        head:SetPoint("TOPLEFT", 0, -65); head:SetPoint("TOPRIGHT", 0, -65); head:SetHeight(20)
        local hn = Label(head, 10, C.chalk, "LEFT"); hn:SetPoint("LEFT", 44, 0); dv.hn = hn
        local ha = Label(head, 10, C.chalk, "CENTER"); ha:SetPoint("RIGHT", -30, 0); ha:SetWidth(114); dv.ha = ha
        dv.heads = {}
        for _, c in ipairs(COLD) do
            local h = CreateFrame("Button", nil, head)
            h:SetSize(c[4] + 6, 20); h:SetPoint("RIGHT", -c[3] + 2, 0)
            h.fs = Label(h, 10, C.chalk, "RIGHT"); h.fs:SetPoint("RIGHT", -2, 0)
            h.bagT, h.buyT = c[2], ({ gain = "PROFIT", rate = "MARGE", ah = "PRIX HV", de = "VAL. DEZ" })[c[1]] or c[2]
            h.logT = ({ gain = "VENTE CONSEIL", rate = "MARGE", ah = "REÇU", de = "PAYÉ", vendor = "PROFIT" })[c[1]]
            h:SetScript("OnClick", function()
                if dv.view == "log" then   -- décroissant, croissant, puis retour à l'ordre des dates
                    if dv.logSort ~= c[1] then dv.logSort, dv.logUp = c[1], false
                    elseif not dv.logUp then dv.logUp = true
                    else dv.logSort, dv.logUp = nil, nil end
                elseif (DB.deSort or "gain") == c[1] then DB.deDesc = not (DB.deDesc ~= false) else DB.deSort, DB.deDesc = c[1], true end
                RefreshDez()
            end)
            dv.heads[c[1]] = h
        end
        OnAccent(function() if DB.tab == "de" then RefreshDez() end end)

        local sf = CreateFrame("ScrollFrame", nil, dv)
        sf:SetPoint("TOPLEFT", 0, -90); sf:SetPoint("BOTTOMRIGHT", 0, 28)
        local content = CreateFrame("Frame", nil, sf); content:SetSize(700, 10); sf:SetScrollChild(content)
        sf:SetScript("OnSizeChanged", function(_, w) content:SetWidth(math.max(1, w)) end)
        dv.sf, dv.content = sf, content
        -- traits entre les colonnes, marge de 8 px en haut et en bas
        local lines = CreateFrame("Frame", nil, dv); lines:SetAllPoints(sf); lines:SetFrameLevel(sf:GetFrameLevel() + 3)
        for _, c in ipairs(COLD) do
            for _, x in ipairs(c[1] == "gain" and { c[3] - 7, c[3] + c[4] + 7 } or { c[3] + c[4] + 7 }) do
                local t = lines:CreateTexture(nil, "OVERLAY")
                t:SetColorTexture(C.chalk[1], C.chalk[2], C.chalk[3], 0.14); t:SetWidth(1); NoSnap(t)
                t:SetPoint("TOPRIGHT", -x, -8); t:SetPoint("BOTTOMRIGHT", -x, 8)
            end
        end
        dv.empty = Label(dv, 12, C.muted, "CENTER"); dv.empty:SetPoint("CENTER", 0, -20); dv.empty:Hide()
        local hint = Label(dv, 10, C.muted, "LEFT"); hint:SetPoint("BOTTOMLEFT", 2, 2)
        dv.hint, dv.hintBag = hint, ("Clic : chercher l'objet et ses compos à l'HV   ·   Maj + clic : lien   ·   « Désenchanter » : détruit l'objet   ·   × : ignorer")
    end
end
Hooks.InitDez()

local function CreateUI()
    frame = CreateFrame("Frame", "EtchebestCookMasterFrame", UIParent, "BackdropTemplate")
    frame:SetSize(math.max(820, DB.width or 840), DB.height or 560)
    frame:SetResizable(true)
    if frame.SetResizeBounds then frame:SetResizeBounds(820, 300, 1600, 1000)
    elseif frame.SetMinResize then frame:SetMinResize(820, 300) end
    frame:SetPoint("CENTER")
    Skin(frame, C.bg, C.border, "l")
    Hooks.FxDress(frame, 91, 620, 290)
    frame:SetMovable(true); frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetFrameStrata("HIGH")
    frame:SetClampedToScreen(true)
    tinsert(UISpecialFrames, "EtchebestCookMasterFrame")

    -- En-tête : bandeau sombre, filet fin et petit repère d'accent
    local top = frame:CreateTexture(nil, "BACKGROUND")
    top:SetColorTexture(unpack(C.slate)); Tint(top, "slate")
    top:SetPoint("TOPLEFT", 1, -1); top:SetPoint("TOPRIGHT", -1, -1); top:SetHeight(84)
    local sep = frame:CreateTexture(nil, "ARTWORK")
    sep:SetColorTexture(unpack(C.border)); Tint(sep, "border")
    sep:SetPoint("TOPLEFT", 1, -85); sep:SetPoint("TOPRIGHT", -1, -85); sep:SetHeight(1)
    local mark = frame:CreateTexture(nil, "OVERLAY")
    mark:SetColorTexture(AR())
    mark:SetPoint("TOPLEFT", 1, -1); mark:SetSize(56, 3)
    if ROUND then top:Hide(); sep:Hide(); mark:Hide() end

    local caps = Label(frame, 9, C.accent, "LEFT")
    caps:SetPoint("TOPLEFT", 17, -9)
    caps:SetText("OUTILS MÉTIERS")
    local title = Label(frame, 18, C.text, "LEFT")
    title:SetPoint("TOPLEFT", 16, -22)
    title:SetText("Etchebest |cff" .. AccentHex() .. "CookMaster|r")
    SetFontSafe(title, 18, "", true)
    if ROUND then
        caps:Hide()
        SetFontSafe(title, 21, "", true)
        title:ClearAllPoints(); title:SetPoint("TOPLEFT", 16, -11)
        title:SetText(Hooks.fx and ("Etchebest |cff" .. AccentHex() .. "CookMaster|r") or "Etchebest CookMaster")
    end
    local sub = Label(frame, 10, C.muted, "LEFT")
    frame.sub = sub
    sub:SetPoint("TOPLEFT", 16, ROUND and -39 or -45)
    sub:SetText("la rentabilité à la carte")

    local close = FlatButton(frame, 26, 26, "×")
    if ROUND then close:SetSize(24, 24) end
    if ROUND then close:SetPoint("TOPRIGHT", -16, -11) else close:SetPoint("TOPRIGHT", -10, -10) end
    SetFontSafe(close.text, 16)
    close.aApply = function(self, t)
        self:SetBackdropBorderColor(Mix({ 0.62, 0.20, 0.20, 1 }, { 0.95, 0.32, 0.32, 1 }, t))
        self:SetBackdropColor(Mix(C.panel, { 0.45, 0.12, 0.12, 1 }, t * 0.8))
        self.text:SetTextColor(Mix({ 0.95, 0.35, 0.35, 1 }, { 1, 0.65, 0.65, 1 }, t))
    end
    close.aApply(close, 0)
    Hooks.FxClose(close)
    close:SetScript("OnClick", function() frame:Hide() end)

    -- Curseur d'échelle de la fenêtre (appliqué au relâchement)
    local sVal = Label(frame, 11, C.text, "RIGHT")
    SetFontSafe(sVal, 11, "", "num")
    sVal:SetPoint("RIGHT", close, "LEFT", -10, 0)
    sVal:SetWidth(36)
    sVal:SetText((DB.scale or 100) .. "%")
    local sl = CreateFrame("Slider", nil, frame)
    sl:SetOrientation("HORIZONTAL")
    sl:EnableMouse(true)
    sl:SetSize(120, 14)
    sl:SetPoint("RIGHT", sVal, "LEFT", -8, 0)
    local track = sl:CreateTexture(nil, "BACKGROUND")
    track:SetColorTexture(1, 1, 1, 0.12)
    track:SetPoint("LEFT"); track:SetPoint("RIGHT"); track:SetHeight(3)
    sl.fill = sl:CreateTexture(nil, "ARTWORK")
    sl.fill:SetColorTexture(AR())
    sl.fill:SetPoint("LEFT"); sl.fill:SetHeight(3); sl.fill:SetWidth(1)
    sl:SetThumbTexture(FLAT)
    local sth = sl:GetThumbTexture()
    sth:SetColorTexture(AR()); sth:SetSize(8, 14)
    if ROUND then sth:SetTexture(MEDIA .. "circle.tga"); sth:SetVertexColor(1, 1, 1, 1); sth:SetSize(14, 14) end
    sl:SetMinMaxValues(60, 160)
    sl:SetValueStep(5)
    if sl.SetObeyStepOnDrag then sl:SetObeyStepOnDrag(true) end
    sl:SetScript("OnValueChanged", function(self, v)
        v = math.floor(v + 0.5)
        sVal:SetText(v .. "%")
        self.fill:SetWidth(math.max(1, (v - 60) / 100 * 120))
        self.pending = v
    end)
    sl:SetScript("OnMouseUp", function(self)
        if self.pending and self.pending ~= DB.scale then DB.scale = self.pending; Hooks.ApplyAppearance() end
    end)
    sl:SetValue(DB.scale or 100)
    local sLbl = Label(frame, 10, C.muted, "RIGHT")
    sLbl:SetPoint("RIGHT", sl, "LEFT", -10, 0)
    sLbl:SetText("Échelle de la fenêtre")
    frame.scaleSlider = sl
    sl.hv = { aCur = 0, aTarget = 0, aApply = function(_, t)
        local w, h = ROUND and 14 or 8, 14
        sth:SetSize(w + 3 * t, h + 3 * t)
    end }
    sl:HookScript("OnEnter", function() AnimTo(sl.hv, 1) end)
    sl:HookScript("OnLeave", function() AnimTo(sl.hv, 0) end)

    -- Pastilles de couleur : recoloration en direct de l'addon
    local swHolder = CreateFrame("Frame", nil, frame)
    local LIVE_COLORS = Hooks.fx and Hooks.FX_COLORS or LIVE_COLORS
    swHolder:SetSize(#LIVE_COLORS * 20, 18)
    swHolder:SetPoint("RIGHT", sLbl, "LEFT", -20, 0)
    local sws = {}
    for i, c in ipairs(LIVE_COLORS) do
        local r, g, bl
        if c[2] then r, g, bl = HexToRGB(c[2]) else r, g, bl = 0.62, 0.62, 0.66 end
        local dr, dg, db = r, g, bl
        if c.dot then dr, dg, db = HexToRGB(c.dot) end
        local b = CreateFrame("Button", nil, swHolder)
        b:SetSize(18, 18)
        b:SetPoint("LEFT", (i - 1) * 20, 0)
        b.ring = b:CreateTexture(nil, "BACKGROUND")
        b.ring:SetTexture(MEDIA .. "circle.tga"); b.ring:SetAllPoints(); b.ring:SetVertexColor(1, 1, 1, 1); b.ring:SetAlpha(0)
        b.dot = b:CreateTexture(nil, "ARTWORK")
        b.base = c.unicorn and 17 or 12
        b.dot:SetTexture(MEDIA .. (c.unicorn and "unicorn.tga" or "circle.tga"))
        b.dot:SetSize(b.base, b.base); b.dot:SetPoint("CENTER")
        if c.unicorn then b.dot:SetVertexColor(1, 1, 1, 1) else b.dot:SetVertexColor(dr, dg, db, 1) end
        b.preset = c.preset
        b.uni = c.unicorn
        b.rgb = c.unicorn and nil or (c[2] and { r, g, bl } or nil)
        b.aCur, b.aTarget = 0, 0
        b.aApply = function(self, t)
            self.dot:SetSize(self.base + t * 3, self.base + t * 3)
            self.ring:SetAlpha(self.sel and 0.9 or 0)
        end
        b:SetScript("OnEnter", function(self)
            AnimTo(self, 1)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM"); GameTooltip:AddLine(c[1], 1, 1, 1); GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function(self) AnimTo(self, 0); GameTooltip:Hide() end)
        b:SetScript("OnClick", function(self)
            if self.uni then Hooks.SetRainbow(not DB.rainbow)
            elseif self.rgb then Hooks.SetAccent(self.rgb[1], self.rgb[2], self.rgb[3], self.preset)
            else Hooks.SetAccent(nil) end
        end)
        sws[i] = b
    end
    frame.swatchRefresh = function()
        for _, b in ipairs(sws) do
            local a = DB.accent
            if b.uni then
                b.sel = DB.rainbow and true or false
            elseif DB.rainbow then
                b.sel = false
            elseif b.rgb and type(a) == "table" then
                b.sel = math.abs(b.rgb[1] - a[1]) < 0.012 and math.abs(b.rgb[2] - a[2]) < 0.012
                    and math.abs(b.rgb[3] - a[3]) < 0.012 and (b.preset == DB.accentPreset)
            else
                b.sel = (not b.rgb) and not a
            end
            b.aApply(b, b.aCur or 0)
        end
    end
    frame.swatchRefresh()

    -- Onglets
    frame.tabs, frame.tabOrder = {}, {}
    local tx = 16
    if Hooks.fx then tx = 12
    elseif ROUND then
        local seg = CreateFrame("Frame", nil, frame, "BackdropTemplate")
        seg:SetPoint("TOPLEFT", 16, -55)
        seg:SetSize(268, 30)
        seg:SetSize(392, 30)
        Skin(seg, C.panel, { 0, 0, 0, 0 }, "s")
        frame.seg = seg
        tx = 19
    end
    frame.tabX = tx
    for _, t in ipairs({ { "list", "Recettes" }, { "de", "Désenchantement" }, { "journal", "Journal" }, { "options", "Options" } }) do
        local tb = MakeTab(frame, t[2])
        tb:SetPoint("TOPLEFT", tx, Hooks.fx and -61 or -58)
        if ROUND then local tw = t[1] == "de" and 128 or 84; tb:SetWidth(tw); tx = tx + tw + 2 else tx = tx + tb:GetWidth() + 6 end
        local key = t[1]
        frame.tabOrder[#frame.tabOrder + 1] = key
        tb:SetScript("OnClick", function() SetTab(key, true) end)
        frame.tabs[key] = tb
    end

    -- Barre d'outils
    local btnTSM = FlatButton(frame, 60, 24, "TSM")
    btnTSM:SetPoint("TOPLEFT", 16, -96)
    btnTSM:SetScript("OnClick", function() DB.source = "TSM"; Refresh() end)
    local btnAuc = FlatButton(frame, 90, 24, "Auctionator")
    btnAuc:SetPoint("LEFT", btnTSM, "RIGHT", ROUND and 4 or -1, 0)
    btnAuc:SetScript("OnClick", function() DB.source = "Auctionator"; Refresh() end)
    frame.btnTSM, frame.btnAuc = btnTSM, btnAuc
    -- Aucun addon de prix : liens pour les télécharger
    local dlAuc = FlatButton(frame, 150, 24, "Obtenir Auctionator")
    dlAuc:SetPoint("TOPLEFT", 16, -96)
    dlAuc:SetScript("OnClick", function() Hooks.ShowURL("Auctionator", "https://www.curseforge.com/wow/addons/auctionator") end)
    local dlTSM = FlatButton(frame, 130, 24, "Obtenir TSM")
    dlTSM:SetPoint("LEFT", dlAuc, "RIGHT", 4, 0)
    dlTSM:SetScript("OnClick", function() Hooks.ShowURL("TradeSkillMaster", "https://www.tradeskillmaster.com/") end)
    dlAuc:Hide(); dlTSM:Hide()
    frame.dlAuc, frame.dlTSM = dlAuc, dlTSM
    Hooks.LayoutSources = function()
        if not frame or not frame.btnTSM then return end
        NormalizeSource()
        local t, a = HasTSM(), HasAuc()
        local none = (not t) and (not a)
        frame.btnTSM:SetShown(t); frame.btnAuc:SetShown(a)
        frame.dlAuc:SetShown(none); frame.dlTSM:SetShown(none)
        frame.btnTSM:ClearAllPoints(); frame.btnTSM:SetPoint("TOPLEFT", 16, -96)
        frame.btnAuc:ClearAllPoints()
        if t then frame.btnAuc:SetPoint("LEFT", frame.btnTSM, "RIGHT", ROUND and 4 or -1, 0)
        else frame.btnAuc:SetPoint("TOPLEFT", 16, -96) end
        local last = none and frame.dlTSM or (a and frame.btnAuc or frame.btnTSM)
        frame.lastSrcBtn = last
        frame.chkProc:ClearAllPoints(); frame.chkProc:SetPoint("LEFT", last, "RIGHT", 20, 0)
        frame.btnTSM:SetActive(DB.source == "TSM")
        frame.btnAuc:SetActive(DB.source ~= "TSM")
    end

    local chk = Checkbox(frame, "Proc Cordon bleu (x1.50)")
    chk:SetPoint("LEFT", btnAuc, "RIGHT", 20, 0)
    chk:SetScript("OnClick", function() DB.cordon = not DB.cordon; Refresh() end)
    frame.chkProc = chk

    local chkU = Checkbox(frame, "Recettes non apprises")
    chkU:SetPoint("TOPRIGHT", -16, -58)
    chkU:SetScript("OnClick", function() DB.showUnlearned = not DB.showUnlearned; Refresh() end)
    frame.chkUnl = chkU

    local chkS = Checkbox(frame, "Liste de courses")
    chkS:SetPoint("TOPRIGHT", chkU, "TOPLEFT", -18, 0)
    chkS:SetScript("OnClick", function() DB.showShop = not (DB.showShop ~= false); Hooks.ShopApply(); Refresh() end)
    frame.chkShop = chkS

    local lbl = Label(frame, 11, C.text, "LEFT")
    lbl:SetPoint("LEFT", chk, "RIGHT", 16, 0)
    lbl:SetText("Crafts")
    frame.lblCrafts = lbl
    local eb = CreateFrame("EditBox", nil, frame, "BackdropTemplate")
    eb:SetSize(56, 24)
    eb:SetPoint("LEFT", lbl, "RIGHT", 8, 0)
    eb:SetAutoFocus(false); eb:SetNumeric(true); eb:SetMaxLetters(5)
    SetFontSafe(eb, 12, "", "num"); eb:SetJustifyH("CENTER")
    eb:SetTextColor(unpack(C.text))
    Skin(eb, C.panel, C.border); HoverEdit(eb)
    eb:SetText(tostring(DB.crafts))
    eb:SetScript("OnTextChanged", function(self, user)
        if not user then return end
        local n = tonumber(self:GetText()) or 1
        if n < 1 then n = 1 end
        DB.crafts = n
        Refresh()
    end)
    eb:SetScript("OnEnterPressed", eb.ClearFocus)
    eb:SetScript("OnEscapePressed", eb.ClearFocus)
    eb:SetScript("OnEditFocusGained", function(self) self:SetBackdropBorderColor(unpack(C.accent)); self:HighlightText() end)
    eb:SetScript("OnEditFocusLost", function(self)
        self:SetBackdropBorderColor(unpack(C.border))
        self:SetText(tostring(DB.crafts))
    end)
    frame.crafts = eb

    local lbl2 = Label(frame, 11, C.text, "LEFT")
    lbl2:SetPoint("LEFT", eb, "RIGHT", 16, 0)
    lbl2:SetText("Vendus/jour min")
    local eb2 = CreateFrame("EditBox", nil, frame, "BackdropTemplate")
    eb2:SetSize(60, 24)
    eb2:SetPoint("LEFT", lbl2, "RIGHT", 8, 0)
    eb2:SetAutoFocus(false); eb2:SetNumeric(true); eb2:SetMaxLetters(6)
    SetFontSafe(eb2, 12, "", "num"); eb2:SetJustifyH("CENTER")
    eb2:SetTextColor(unpack(C.text))
    Skin(eb2, C.panel, C.border); HoverEdit(eb2)
    eb2:SetText(tostring(DB.minSold))
    eb2:SetScript("OnTextChanged", function(self, user)
        if not user then return end
        DB.minSold = tonumber(self:GetText()) or 0
        Refresh()
    end)
    eb2:SetScript("OnEnterPressed", eb2.ClearFocus)
    eb2:SetScript("OnEscapePressed", eb2.ClearFocus)
    eb2:SetScript("OnEditFocusGained", function(self) self:SetBackdropBorderColor(unpack(C.accent)); self:HighlightText() end)
    eb2:SetScript("OnEditFocusLost", function(self)
        self:SetBackdropBorderColor(unpack(C.border))
        self:SetText(tostring(DB.minSold))
    end)
    eb2:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Taux de vente minimum", 1, 1, 1)
        GameTooltip:AddLine("Cache les objets vendus moins de X fois par jour (moyenne région TSM). 0 = pas de filtre.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    eb2:HookScript("OnLeave", function() GameTooltip:Hide() end)
    frame.minSold = eb2

    local btnRef = FlatButton(frame, 80, 24, "Actualiser")
    btnRef:SetPoint("TOPRIGHT", -16, -96)
    frame.stamp = Label(frame, 10, C.muted, "RIGHT")
    frame.stamp:SetPoint("TOPRIGHT", -16, -128)
    local baseApply = btnRef.aApply
    btnRef.aApply = function(self, t)
        baseApply(self, t)
        if self.flash then
            self:SetBackdropBorderColor(0.19, 0.82, 0.35, 1)
            self.text:SetTextColor(0.19, 0.82, 0.35, 1)
        end
    end
    btnRef:SetScript("OnClick", function(self)
        state.stagger = true
        Refresh()
        frame.stamp:SetText("Actualisé à " .. date("%H:%M:%S"))
        frame.stamp:SetTextColor(0.19, 0.82, 0.35, 1)
        self.text:SetText("Actualisé")
        self.flash = true
        self.aApply(self, self.aCur or 0)
        self.tok = (self.tok or 0) + 1
        local tok = self.tok
        C_Timer.After(1.8, function()
            if self.tok ~= tok then return end
            self.flash = false
            self.text:SetText("Actualiser")
            self.aApply(self, self.aCur or 0)
            frame.stamp:SetTextColor(unpack(C.muted))
        end)
    end)

    local profBtn = FlatButton(frame, 72, 24, "Métier")
    profBtn:SetPoint("RIGHT", btnRef, "LEFT", -8, 0)
    frame.profBtn = profBtn
    local pmenu = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    pmenu:SetFrameStrata("DIALOG"); pmenu:SetSize(176, 40)
    Skin(pmenu, Hooks.fx and C.card or C.panel, C.border, "s")
    pmenu:Hide()
    pmenu.items = {}
    pmenu.empty = Label(pmenu, 10, C.muted, "LEFT")
    pmenu.empty:SetPoint("TOPLEFT", 10, -12); pmenu.empty:SetWidth(156); pmenu.empty:SetWordWrap(true)
    pmenu.empty:SetText("Aucun métier trouvé. Ouvre-en un une fois dans le jeu : il sera retenu.")
    profBtn:SetScript("OnClick", function()
        if pmenu:IsShown() then pmenu:Hide(); return end
        local list = ListProfessions()
        for _, it in ipairs(pmenu.items) do it:Hide() end
        pmenu.empty:SetShown(#list == 0)
        if #list == 0 then pmenu.empty:SetText("Aucun métier trouvé. Ouvre-en un une fois dans le jeu : il sera retenu.") end
        for i, p in ipairs(list) do
            local it = pmenu.items[i]
            if not it then
                it = FlatButton(pmenu, 160, 22, p.name, "InsecureActionButtonTemplate")
                it:RegisterForClicks("LeftButtonUp")
                it:SetAttribute("useOnKeyDown", false)
                it:SetScript("PreClick", Hooks.ProfPreClick)   -- ne jamais remplacer OnClick : c'est lui qui lance le sort
                it:SetScript("PostClick", function(self) pmenu:Hide(); Hooks.ProfPostClick(self) end)
                pmenu.items[i] = it
            end
            it.text:SetText(p.name)
            it:ClearAllPoints(); it:SetPoint("TOPLEFT", 8, -8 - (i - 1) * 26)
            it.prof = p
            it:Show()
        end
        pmenu:SetHeight(#list == 0 and 60 or (16 + #list * 26))
        pmenu:ClearAllPoints(); pmenu:SetPoint("TOPRIGHT", profBtn, "BOTTOMRIGHT", 0, -4)
        pmenu:Show()
    end)
    local scanBtn = FlatButton(frame, 96, 24, "Scanner")
    scanBtn:SetPoint("RIGHT", profBtn, "LEFT", -8, 0)
    scanBtn:SetScript("OnClick", function() if Hooks.ScanComponents then Hooks.ScanComponents() end end)
    scanBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Scanner les objets et leurs composants", 1, 1, 1)
        GameTooltip:AddLine("Lance dans Auctionator la recherche des objets fabriqués par les recettes affichées et de tous leurs composants, pour mettre leurs prix à jour, puis relit les prix.", 0.75, 0.75, 0.75, true)
        GameTooltip:Show()
    end)
    scanBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    scanBtn:Hide()
    frame.scanBtn = scanBtn
    frame.info = Label(frame, 10, C.muted, "LEFT")
    frame.info:SetPoint("TOPLEFT", 16, -128)
    frame.info:SetPoint("RIGHT", frame.stamp, "LEFT", -12, 0)
    frame.info:SetWordWrap(false)
    local infoHit = CreateFrame("Frame", nil, frame)
    infoHit:SetPoint("TOPLEFT", frame.info, "TOPLEFT", 0, 2)
    infoHit:SetPoint("BOTTOMRIGHT", frame.info, "BOTTOMRIGHT", 0, -2)
    infoHit:EnableMouse(true)
    infoHit:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        GameTooltip:AddLine("Détail du calcul", AR())
        local N = math.max(1, DB.crafts or 1)
        GameTooltip:AddDoubleLine("Crafts", tostring(N), 0.7, 0.7, 0.7, 1, 1, 1)
        GameTooltip:AddDoubleLine("Commission HV", string.format("%d %%", (DB.ahCut or 5)), 0.7, 0.7, 0.7, 1, 1, 1)
        if DB.minSold > 0 then
            GameTooltip:AddDoubleLine("Filtre ventes/jour", "min. " .. DB.minSold, 0.7, 0.7, 0.7, 1, 1, 1)
        end
        local parts = state.infoParts or {}
        if #parts > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Postes de travail", AR())
            for _, st in ipairs(parts) do
                GameTooltip:AddDoubleLine(st.name,
                    st.price and (Money(st.price) .. " (" .. st.src .. ")") or "prix introuvable",
                    1, 1, 1, 0.9, 0.9, 0.9)
            end
            GameTooltip:AddLine("Le prix de chaque poste est ajouté une seule fois au coût, quel que soit le nombre de crafts.", 0.6, 0.7, 0.85, true)
        end
        GameTooltip:Show()
    end)
    infoHit:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- En-têtes
    local head = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    head:SetPoint("TOPLEFT", 16, -148)
    head:SetPoint("TOPRIGHT", ROUND and -32 or -26, -148)
    head:SetHeight(22)
    Skin(head, { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, "flat")
    local headLine = head:CreateTexture(nil, "ARTWORK")
    headLine:SetColorTexture(unpack(C.border)); Tint(headLine, "border")
    headLine:SetPoint("BOTTOMLEFT"); headLine:SetPoint("BOTTOMRIGHT"); headLine:SetHeight(1)
    if ROUND then headLine:Hide() end
    frame.head, frame.headFS = head, {}
    for _, key in ipairs(COLS) do
        local fs = Label(head, 10, C.chalk, key == "name" and "LEFT" or "RIGHT")
        SetFontSafe(fs, 10, "", "title")
        fs:SetText(HEAD_TITLES[key])
        local hit = CreateFrame("Button", nil, head)
        hit:SetPoint("TOPLEFT", fs, "TOPLEFT", -4, 4)
        hit:SetPoint("BOTTOMRIGHT", fs, "BOTTOMRIGHT", 4, -4)
        hit.aCur, hit.aTarget = 0, 0
        hit.aApply = function(self, t)
            local base = self.sorted and C.accent or C.chalk
            fs:SetTextColor(Mix(base, { 1, 1, 1, 1 }, t * 0.6))
        end
        hit:SetScript("OnClick", function() SortBy(key) end)
        hit:SetScript("OnEnter", function(self)
            AnimTo(self, 1)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine("Cliquer pour trier (re-clic : sens inverse)", 0.8, 0.8, 0.8)
            GameTooltip:Show()
        end)
        hit:SetScript("OnLeave", function(self) AnimTo(self, 0); GameTooltip:Hide() end)
        fs.hit = hit
        PlaceCol(fs, head, key)
        frame.headFS[key] = fs
    end
    -- Poignées : glisser entre deux colonnes pour la redimensionner (clic droit : valeur par défaut)
    frame.handles = {}
    for _, key in ipairs(COLS) do
        if key ~= "name" then
            local h = CreateFrame("Button", nil, head)
            h:SetSize(8, 22)
            h:SetFrameLevel(head:GetFrameLevel() + 6)
            h:RegisterForClicks("LeftButtonDown", "LeftButtonUp", "RightButtonUp")
            h.line = h:CreateTexture(nil, "OVERLAY")
            h.line:SetColorTexture(AR())
            h.line:SetPoint("CENTER"); h.line:SetSize(2, 14); h.line:SetAlpha(0)
            OnAccent(function() h.line:SetColorTexture(AR()) end)
            h.key = key
            h.base = h:CreateTexture(nil, "ARTWORK")
            h.base:SetPoint("CENTER"); h.base:SetSize(1, 10); NoSnap(h.base)
            h.aCur, h.aTarget = 0, 0
            h.aApply = function(self, t)
                self.line:SetSize(2, 12)
                self.line:SetAlpha(t)
                self.base:SetColorTexture(C.chalk[1], C.chalk[2], C.chalk[3], 1)
                self.base:SetAlpha(0.55 * (1 - t))
                local ln = frame and frame.colLines and frame.colLines[self.key]
                if ln then
                    local r, g, b = Mix(C.chalk, C.accent, t)
                    ln:SetColorTexture(r, g, b, 0.14 + 0.46 * t)
                end
            end
            h.aApply(h, 0)
            OnAccent(function() h.aApply(h, h.aCur or 0) end)
            h:SetScript("OnEnter", function(self)
                AnimTo(self, 1)
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:AddLine("Redimensionner les colonnes", 1, 1, 1)
                GameTooltip:AddLine("Glisser le trait · clic droit : largeur par défaut", 0.7, 0.7, 0.7)
                GameTooltip:Show()
            end)
            h:SetScript("OnLeave", function(self) if not self.drag then AnimTo(self, 0) end; GameTooltip:Hide() end)
            h:SetScript("OnMouseDown", function(self, btn)
                if btn ~= "LeftButton" then return end
                local L = ColLayout()
                local c = L[key]
                if not c then return end
                -- colonne à gauche du trait (nil = la colonne Recette, qui s'adapte seule)
                local xkey
                for _, k in ipairs(COLS) do
                    if k == key then break end
                    if k ~= "name" and L[k] then xkey = k end
                end
                self.drag, self.sx, self.wk, self.xkey = true, GetCursorPosition(), c.w, xkey
                self.wx = xkey and L[xkey].w or 0
                self:SetScript("OnUpdate", function(s)
                    local x = GetCursorPosition()
                    local dx = (x - s.sx) / frame:GetEffectiveScale()   -- > 0 : le trait va vers la droite
                    local lo, hi = s.wk - 240, s.wk - 48
                    if s.xkey then
                        lo = math.max(lo, 48 - s.wx); hi = math.min(hi, 240 - s.wx)
                    else
                        local others = 0
                        for k, cc in pairs(ColLayout()) do
                            if k ~= "name" and k ~= key then others = others + cc.w + COL_GAP end
                        end
                        local maxW = math.max(48, math.min(240, frame.head:GetWidth() - NAME_X - 150 - others - COL_GAP))
                        lo = math.max(lo, s.wk - maxW)
                    end
                    dx = math.max(lo, math.min(hi, dx))
                    DB.colW[key] = math.floor(s.wk - dx)
                    if s.xkey then DB.colW[s.xkey] = math.floor(s.wx + dx) end
                    RelayoutCols()
                end)
            end)
            h:SetScript("OnMouseUp", function(self, btn)
                if btn == "RightButton" then
                    local xk
                    local L = ColLayout()
                    DB.colW[key] = nil
                    for _, k in ipairs(COLS) do
                        if k == key then break end
                        if k ~= "name" and L[k] then xk = k end
                    end
                    if xk then DB.colW[xk] = nil end
                    RelayoutCols()
                    return
                end
                self.drag = false
                self:SetScript("OnUpdate", nil)
                AnimTo(self, self:IsMouseOver() and 1 or 0)
            end)
            frame.handles[key] = h
        end
    end

    -- Liste défilante
    local card
    if ROUND then   -- liste groupée : une carte arrondie derrière les lignes
        card = CreateFrame("Frame", nil, frame, "BackdropTemplate")
        card:SetPoint("TOPLEFT", 16, -172)
        card:SetPoint("BOTTOMRIGHT", -32, 38)
        if not Hooks.fx then Skin(card, C.bg, C.bg, "s") end   -- invisible : les cartes sont par ligne
    end
    local sf = CreateFrame("ScrollFrame", nil, frame)
    sf:SetPoint("TOPLEFT", 16, ROUND and -178 or -172)
    sf:SetPoint("BOTTOMRIGHT", ROUND and -32 or -26, ROUND and 44 or 14)
    frame.hint = Label(frame, 10, C.muted, "LEFT")
    frame.hint:SetPoint("BOTTOMLEFT", 18, 16)
    frame.hint:SetText("Clic : ouvrir la recette   ·   Maj + clic : lien de l'objet   ·   Clic droit : liste de courses")
    local content = CreateFrame("Frame", nil, sf)
    content:SetSize((DB.width or 810) - 42, 1)
    sf:SetScript("OnSizeChanged", function(_, w)
        Hooks.LayoutScan()
        content:SetWidth(math.max(1, w))
        if frame.bar then UpdateScrollbar() end
    end)
    sf:SetScrollChild(content)
    frame.scroll, frame.content = sf, content

    local bar = CreateFrame("Slider", nil, frame, "BackdropTemplate")
    bar:SetOrientation("VERTICAL")
    bar:SetPoint("TOPRIGHT", ROUND and -18 or -14, ROUND and -172 or -172)
    bar:SetPoint("BOTTOMRIGHT", ROUND and -18 or -14, ROUND and 16 or 14)
    bar:SetWidth(ROUND and 8 or 4)
    Skin(bar, { 1, 1, 1, 0.04 }, { 0, 0, 0, 0 }, "flat")
    bar:SetThumbTexture(FLAT)
    local thumb = bar:GetThumbTexture()
    if Hooks.fx then bar:SetWidth(5); bar:SetPoint("BOTTOMRIGHT", -18, 38) end
    thumb:SetSize(Hooks.fx and 5 or ROUND and 8 or 4, 40); thumb:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.55)
    bar:SetMinMaxValues(0, 0); bar:SetValueStep(1); bar:SetValue(0)
    bar:SetScript("OnValueChanged", function(_, v) sf:SetVerticalScroll(v) end)
    frame.bar = bar
    bar.hv = { aCur = 0, aTarget = 0, aApply = function(_, t)
        thumb:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], (Hooks.fx and 0.8 or 0.55) + (Hooks.fx and 0.2 or 0.4) * t)
    end }
    if Hooks.fx then bar.hv.aApply(bar.hv, 0) end
    bar:HookScript("OnEnter", function() AnimTo(bar.hv, 1) end)
    bar:HookScript("OnLeave", function() AnimTo(bar.hv, 0) end)
    -- Traits fins entre les colonnes, avec une marge de 8 px en haut et en bas
    local lineHost = card or sf
    local lines = CreateFrame("Frame", nil, frame)
    lines:SetAllPoints(lineHost)
    lines:SetFrameLevel(sf:GetFrameLevel() + 3)
    frame.colLines, frame.linesFrame, frame.lineHost = {}, lines, lineHost
    for _, key in ipairs(COLS) do
        if key ~= "name" then
            local t = lines:CreateTexture(nil, "OVERLAY")
            t:SetColorTexture(C.chalk[1], C.chalk[2], C.chalk[3], 0.14)
            t:SetWidth(1); NoSnap(t)
            frame.colLines[key] = t
        end
    end
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta)
        if DB.tab == "journal" and frame.jSF then
            local o = frame.jSF
            local max = math.max(0, frame.jContent:GetHeight() - o:GetHeight())
            o:SetVerticalScroll(math.max(0, math.min(max, o:GetVerticalScroll() - delta * 44)))
            return
        end
        if DB.tab == "de" and frame.dv then
            local o = frame.dv.sf
            local max = math.max(0, frame.dv.content:GetHeight() - o:GetHeight())
            o:SetVerticalScroll(math.max(0, math.min(max, o:GetVerticalScroll() - delta * 76)))
            return
        end
        if DB.tab == "options" and frame.optSF then
            local o = frame.optSF
            local max = math.max(0, frame.optContent:GetHeight() - o:GetHeight())
            o:SetVerticalScroll(math.max(0, math.min(max, o:GetVerticalScroll() - delta * 48)))
            return
        end
        local lo, hi = bar:GetMinMaxValues()
        bar:SetValue(math.max(lo, math.min(hi, bar:GetValue() - delta * ROW_H * 2)))
    end)

    frame.empty = Label(frame, 12, C.muted, "CENTER")
    frame.empty:SetPoint("CENTER", 0, -30)
    frame.empty:SetText("Choisis un métier avec le bouton « Métier », puis clique sur Actualiser.")

    -- Poignée de redimensionnement (coin bas droit)
    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", ROUND and -4 or -2, ROUND and 4 or 2)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        DB.width, DB.height = math.floor(frame:GetWidth()), math.floor(frame:GetHeight())
        Refresh()
    end)

    local rbBar = CreateFrame("Frame", nil, frame)
    rbBar:SetPoint("TOPLEFT", 14, -1); rbBar:SetPoint("TOPRIGHT", -14, -1); rbBar:SetHeight(3)
    local rbSegs = {}
    for i = 1, 7 do
        rbSegs[i] = rbBar:CreateTexture(nil, "OVERLAY")
        rbSegs[i]:SetColorTexture(HSV((i - 1) / 7, 0.75, 1))
        rbSegs[i]:SetHeight(3)
    end
    local function LayoutRB(w)
        local sw = (w or 700) / 7
        for i, t in ipairs(rbSegs) do t:ClearAllPoints(); t:SetPoint("LEFT", (i - 1) * sw, 0); t:SetWidth(sw) end
    end
    LayoutRB((DB.width or 810) - 28)
    rbBar:SetScript("OnSizeChanged", function(_, w) LayoutRB(w) end)
    frame.rbBar = rbBar
    local oldSwRefresh = frame.swatchRefresh
    frame.swatchRefresh = function() oldSwRefresh(); rbBar:SetShown(DB.rainbow and true or false) end
    frame.swatchRefresh()
    if DB.rainbow then RainbowRun(true) end
    OnAccent(function()
        mark:SetColorTexture(AR())
        caps:SetTextColor(unpack(C.accent))
        if Hooks.fx or not ROUND then title:SetText("Etchebest |cff" .. AccentHex() .. "CookMaster|r") end
        sl.fill:SetColorTexture(AR())
        if not ROUND then sth:SetColorTexture(AR()) end
        thumb:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], (Hooks.fx and 0.8 or 0.55) + (Hooks.fx and 0.2 or 0.4) * (bar.hv.aCur or 0))
    end)
    frame.listWidgets = { frame.hint, frame.dlAuc, frame.dlTSM, frame.profBtn, lines, card or btnTSM, btnTSM, btnAuc, chk, lbl, eb, lbl2, eb2, btnRef, frame.stamp, frame.info, infoHit, head, sf, bar, frame.empty }
    if Hooks.fx then
        local w = frame.listWidgets
        w[#w + 1] = Hooks.FxPanel(frame, 12, -146, -28, 38)
        local foot = frame:CreateTexture(nil, "BACKGROUND", nil, -3)
        foot:SetTexture(FLAT); PaintTex(foot, 1, 1, 1, 0.08); NoSnap(foot)
        foot:SetPoint("BOTTOMLEFT", 1, 34); foot:SetPoint("BOTTOMRIGHT", -1, 34); foot:SetHeight(1)
        w[#w + 1] = foot
    end
    BuildOptions()
    BuildJournal()
    Hooks.BuildDez()
    ApplyAppearance()
    SetTab(DB.tab)

    frame.aCur, frame.aTarget = 1, 1
    frame.aApply = function(self, t)
        self:SetAlpha(t)
        self:SetScale(math.max(60, math.min(160, tonumber(DB.scale) or 100)) / 100 * (0.95 + 0.05 * t))
    end
    frame:SetScript("OnShow", function(self)
        if DB.animations ~= false then self.aApply(self, 0); self.aCur = 0; AnimTo(self, 1) end
        state.stagger = true
        Refresh()
    end)
    frame:Hide()
end

---------------------------------------------------------------------
-- Icône à côté de la fenêtre du métier
---------------------------------------------------------------------
local function ToggleMain()
    if frame then frame:SetShown(not frame:IsShown()) end
end

local LAUNCHER_PARENTS = { "TradeSkillFrame", "ProfessionsFrame", "CraftFrame" }

-- Onglet discret collé à une fenêtre du jeu (remplace les gros boutons d'avant)
local DOCK_ICON = "Interface\\Icons\\INV_Misc_Food_15"
local function CookIcon()
    return MEDIA .. "spatule.tga"   -- spatule de cuisine
end
Hooks.CookIcon = CookIcon

local function MakeDockTab(name, parent)
    local b = CreateFrame("Button", name, parent, "BackdropTemplate")
    b:SetSize(98, 18)
    Skin(b, C.bg, C.border, "pill")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(12, 12)
    b.icon:SetPoint("LEFT", 6, 0)
    b.icon:SetTexture(CookIcon())
    b.icon:SetTexCoord(0, 1, 0, 1)
    b.text = Label(b, 10, C.chalk, "LEFT")
    b.text:SetPoint("LEFT", b.icon, "RIGHT", 5, 0)
    b.text:SetText("CookMaster")
    b:SetAlpha(0.7)
    b.aCur, b.aTarget = 0, 0
    b.aApply = function(self, t)
        self:SetBackdropBorderColor(unpack(C.border))
        self.text:SetTextColor(Mix(C.chalk, C.accent, t))
        self:SetAlpha(0.7 + 0.3 * t)
        self.icon:SetSize(12 + 2 * t, 12 + 2 * t)
    end
    b:SetScript("OnClick", ToggleMain)
    b:SetScript("OnEnter", function(self)
        AnimTo(self, 1)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Etchebest CookMaster", AR())
        GameTooltip:AddLine("Ouvrir / fermer l'addon et la liste de courses", 1, 1, 1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self) AnimTo(self, 0); GameTooltip:Hide() end)
    return b
end

-- mode "in" : dans la barre du haut, à gauche (à droite du portrait) ; "above" : posé sur le bord supérieur
local function PlaceDockTab(b, parent, mode)
    b:SetParent(parent)
    b:ClearAllPoints()
    if mode == "in" then b:SetPoint("TOPLEFT", parent, "TOPLEFT", 10, -6)
    else b:SetPoint("BOTTOMLEFT", parent, "TOPLEFT", 12, -1) end
    b:SetFrameLevel(parent:GetFrameLevel() + 20)
    b:Show()
end

local function AttachLauncher()
    local parent
    for _, n in ipairs(LAUNCHER_PARENTS) do
        local f = _G[n]
        if f and f.IsShown and f:IsShown() then parent = f; break end
    end
    if not parent then return end
    local b = state.launcher
    if not b then
        b = MakeDockTab("EtchebestCookMasterLauncher", parent)
        state.launcher = b
    end
    PlaceDockTab(b, parent, DB.dockTrade)
end

---------------------------------------------------------------------
-- Liste de courses (style journal d'artisan, à côté de l'hôtel des ventes)
---------------------------------------------------------------------
local shop = { lines = {} }
local AttachAHLauncher
local ROW_H, HEAD_H = 38, 26
local SHOP_W = 300
local ShopRefresh

Hooks.AHOpen = function()
    local f = _G.AuctionHouseFrame or _G.AuctionFrame
    return f and f:IsShown() and true or false
end
local function AHFrame()
    for _, n in ipairs({ "AuctionHouseFrame", "AuctionFrame" }) do
        local f = _G[n]
        if f and f:IsShown() then return f end
    end
end

-- Modèle : par recette, les ingrédients avec ce qui est déjà possédé (sacs + banque)
local function ShopModel()
    local left, secs = {}, {}
    local done, count, total = 0, 0, 0
    for _, ent in ipairs(DB.shopping) do
        local sec = { ent = ent, lines = {} }
        for _, rg in ipairs(ent.reagents or {}) do
            local id = rg.itemID
            if left[id] == nil then left[id] = (DB.shopOwned == false) and 0 or Owned(id) end
            local need = rg.qty * ent.crafts
            local have = math.min(left[id], need)
            left[id] = left[id] - have
            local remaining = need - have
            local unit, src = GetReagentPrice(id)
            local cost = unit and unit * remaining or nil
            count = count + 1
            if remaining == 0 then done = done + 1 end
            if cost then total = total + cost end
            sec.lines[#sec.lines + 1] = {
                itemID = id, need = need, have = have, remaining = remaining,
                unit = unit, src = src, cost = cost,
            }
        end
        secs[#secs + 1] = sec
    end
    return secs, done, count, total
end

-- Recherche dans Auctionator avec la quantité
local function SearchAuctionator(itemID, qty)
    if not AHFrame() then Chat("ouvre l'hôtel des ventes d'abord."); return end
    local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
    if not name then
        if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
        Chat("nom de l'objet pas encore chargé, réessaie dans une seconde.")
        return
    end
    local A = Auctionator and Auctionator.API and Auctionator.API.v1
    if not A then Chat("Auctionator introuvable."); return end

    if A.MultiSearchAdvanced then
        local ok, err = pcall(A.MultiSearchAdvanced, ADDON, {
            { searchString = name, isExact = true, quantity = qty },
        })
        if ok then return end
        Chat("recherche avancée refusée : " .. tostring(err))
    end
    if A.MultiSearchExact then
        local ok = pcall(A.MultiSearchExact, ADDON, { name })
        if ok then
            Chat(string.format("recherche de %s (quantité à acheter : %d, non transmise à Auctionator).", name, qty))
            return
        end
    end
    Chat("impossible de lancer la recherche Auctionator.")
end

-- Clic gauche sur une recette quand l'HV est ouvert : composants (x crafts) + objet fini
-- targets : fonction qui renvoie les noms à chercher et le nombre de noms pas encore chargés
Hooks.ScanComponents = function(targets, retried)
    if not AHFrame() then Chat("ouvre l'hôtel des ventes d'abord."); return end
    local A = Auctionator and Auctionator.API and Auctionator.API.v1
    if not A or not A.MultiSearchExact then Chat("Auctionator introuvable : scan impossible."); return end
    local names, pending = (targets or Hooks.ScanTargets)()
    if targets and pending > 0 and not retried then   -- on laisse une seconde au jeu pour charger les noms
        C_Timer.After(1, function() Hooks.ScanComponents(targets, true) end)
        return
    end
    if #names == 0 then
        Chat(pending > 0 and "noms d'objets pas encore chargés, réessaie dans une seconde."
            or "rien à scanner dans la liste.")
        return
    end
    local ok, err = pcall(A.MultiSearchExact, ADDON, names)
    if not ok then Chat("scan refusé par Auctionator : " .. tostring(err)); return end
    Chat(string.format("scan lancé : %d objet%s envoyé%s à Auctionator (résultats dans son onglet Shopping)%s.",
        #names, #names > 1 and "s" or "", #names > 1 and "s" or "",
        pending > 0 and string.format(", %d ignoré%s (nom non chargé)", pending, pending > 1 and "s" or "") or ""))
    if DB.source == "TSM" then
        Chat("source de prix actuelle : TSM, qui met ses prix à jour avec son propre scan. Passe sur Auctionator pour voir ce scan.")
    end
    -- relecture des prix pendant que les recherches aboutissent
    for _, d in ipairs({ 4, 10, 20, 35 }) do
        C_Timer.After(d, function() if frame and frame:IsShown() then Refresh() end end)
    end
end

_G.EtchebestRecipeSearch = function(e, retried)
    if not AHFrame() then return false end
    local A = Auctionator and Auctionator.API and Auctionator.API.v1
    if not A or not e then return false end

    local N = math.max(1, DB.crafts or 1)
    local terms, names, missing = {}, {}, false
    local function add(id, qty)
        local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
        if not name then
            if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
            missing = true
            return
        end
        terms[#terms + 1] = { searchString = name, isExact = true, quantity = qty }
        names[#names + 1] = name
    end
    for _, rg in ipairs(e.reagents or {}) do add(rg.itemID, rg.qty * N) end
    if e.itemID then add(e.itemID, nil) end

    if missing and not retried then
        -- noms pas encore en cache : on laisse 0,6 s au jeu puis on relance
        C_Timer.After(0.6, function() _G.EtchebestRecipeSearch(e, true) end)
        return true
    end
    if #terms == 0 then Chat("noms d'objets introuvables, réessaie."); return true end

    if A.MultiSearchAdvanced then
        local ok, err = pcall(A.MultiSearchAdvanced, ADDON, terms)
        if ok then return true end
        Chat("recherche avancée refusée : " .. tostring(err))
    end
    if A.MultiSearchExact then
        local ok = pcall(A.MultiSearchExact, ADDON, names)
        if ok then
            Chat("recherche des composants et de l'objet fini (quantités non transmises à Auctionator).")
            return true
        end
    end
    Chat("impossible de lancer la recherche Auctionator.")
    return true
end

local function GetShopLine(i)
    local l = shop.lines[i]
    if l then return l end
    l = CreateFrame("Button", nil, shop.content)
    l.bg = l:CreateTexture(nil, "BACKGROUND"); l.bg:SetAllPoints()
    l.hl = l:CreateTexture(nil, "BACKGROUND", nil, 1); l.hl:SetAllPoints(); l.hl:SetColorTexture(unpack(C.hover)); l.hl:SetAlpha(0)
    OnAccent(function() l.hl:SetColorTexture(unpack(C.hover)) end)
    l.aCur, l.aTarget = 0, 0
    l.aApply = function(self, t) self.hl:SetAlpha(t) end

    l.icon = l:CreateTexture(nil, "ARTWORK")
    l.icon:SetSize(28, 28); l.icon:SetPoint("LEFT", 4, 0)
    l.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    l.name = Label(l, 11, C.text, "LEFT")
    l.name:SetPoint("TOPLEFT", 38, -5); l.name:SetPoint("RIGHT", l, "RIGHT", -80, 0)
    l.name:SetWordWrap(false)
    l.sub = Label(l, 9, C.muted, "LEFT")
    l.sub:SetPoint("TOPLEFT", 38, -21); l.sub:SetPoint("RIGHT", l, "RIGHT", -4, 0)
    l.sub:SetWordWrap(false)
    l.cost = Label(l, 10, C.text, "RIGHT")
    l.cost:SetPoint("TOPRIGHT", -6, -6)

    l.head = Label(l, 12, C.accent, "LEFT")
    OnAccent(function() l.head:SetTextColor(unpack(C.accent)) end)
    l.head:SetPoint("LEFT", 8, 0); l.head:SetPoint("RIGHT", l, "RIGHT", -28, 0)
    l.head:SetWordWrap(false)
    l.del = CreateFrame("Button", nil, l)
    l.del:SetSize(18, 18); l.del:SetPoint("RIGHT", -6, 0)
    l.del.t = Label(l.del, 15, { 0.9, 0.25, 0.2, 1 }, "CENTER")
    l.del.t:SetPoint("CENTER"); l.del.t:SetText("×")
    l.del:SetScript("OnClick", function(self)
        local idx = self:GetParent().sectionIndex
        if idx then table.remove(DB.shopping, idx); ShopRefresh() end
    end)
    l.del.aCur, l.del.aTarget = 0, 0
    l.del.aApply = function(self, t) self.t:SetTextColor(Mix({ 0.9, 0.25, 0.2, 1 }, { 1, 0.6, 0.55, 1 }, t)) end
    l.del:SetScript("OnEnter", function(self)
        AnimTo(self, 1)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Retirer cette recette de la liste", 1, 1, 1)
        GameTooltip:Show()
    end)
    l.del:SetScript("OnLeave", function(self) AnimTo(self, 0); GameTooltip:Hide() end)

    l:SetScript("OnClick", function(self)
        if self.kind ~= "line" then return end
        if IsShiftKeyDown() then
            local link = select(2, C_Item.GetItemInfo(self.itemID))
            if link then
                local ins = (ChatFrameUtil and ChatFrameUtil.InsertLink) or ChatEdit_InsertLink
                if ins then ins(link) end
            end
        else
            SearchAuctionator(self.itemID, self.buyQty)
        end
    end)
    l:SetScript("OnEnter", function(self)
        if self.kind ~= "line" then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(ItemName(self.itemID), 1, 1, 1)
        GameTooltip:AddDoubleLine("Nécessaire", tostring(self.need), 0.7, 0.7, 0.7, 1, 1, 1)
        GameTooltip:AddDoubleLine("Déjà possédé (sacs + banque)", tostring(self.have), 0.7, 0.7, 0.7, 1, 1, 1)
        GameTooltip:AddDoubleLine("Reste à acheter", tostring(self.remaining), 0.7, 0.7, 0.7, 0.4, 1, 0.4)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Clic : chercher " .. self.buyQty .. " dans Auctionator", 0.6, 0.6, 0.66)
        GameTooltip:AddLine("Maj+clic : lier l'objet", 0.6, 0.6, 0.66)
        GameTooltip:Show()
    end)
    l:SetScript("OnLeave", function() GameTooltip:Hide() end)
    l:HookScript("OnEnter", function(self) if self.kind == "line" then AnimTo(self, 1) end end)
    l:HookScript("OnLeave", function(self) AnimTo(self, 0) end)
    shop.lines[i] = l
    return l
end

ShopRefresh = function()
    if not shop.frame then return end
    local secs, done, count, total = ShopModel()
    shop.empty:SetShown(#secs == 0)
    if count > 0 then
        shop.progress:SetText(string.format("%d sur %d composants achetés - reste ~%s", done, count, Money(total)))
    else
        shop.progress:SetText("")
    end

    local ratio = (count > 0) and (done / count) or 0
    local fillW = (SHOP_W - 24) * ratio
    if fillW >= 1 then shop.barFill:SetWidth(fillW); shop.barFill:Show() else shop.barFill:Hide() end

    local y, n = 0, 0
    local function Place(l, h)
        l:ClearAllPoints()
        l:SetPoint("TOPLEFT", shop.content, "TOPLEFT", 0, -y)
        l:SetPoint("TOPRIGHT", shop.content, "TOPRIGHT", 0, -y)
        l:SetHeight(h)
        l:Show()
        y = y + h
    end
    for si, sec in ipairs(secs) do
        n = n + 1
        local h = GetShopLine(n)
        h.kind, h.sectionIndex = "head", si
        h.bg:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.07)
        h.icon:Hide(); h.name:Hide(); h.sub:Hide(); h.cost:Hide()
        h.head:Show(); h.del:Show()
        h.head:SetText(string.format("%s : %d× %s", sec.ent.prof or "Métier", sec.ent.crafts, sec.ent.name))
        Place(h, HEAD_H)
        for _, ln in ipairs(sec.lines) do
            n = n + 1
            local l = GetShopLine(n)
            l.kind, l.sectionIndex = "line", nil
            l.itemID, l.need, l.have, l.remaining = ln.itemID, ln.need, ln.have, ln.remaining
            l.buyQty = ln.remaining > 0 and ln.remaining or ln.need
            l.bg:SetColorTexture(0, 0, 0, 0)
            l.head:Hide(); l.del:Hide()
            l.icon:Show(); l.name:Show(); l.sub:Show(); l.cost:Show()
            l.icon:SetTexture(C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(ln.itemID) or nil)
            l.name:SetText("|cff" .. AccentHex() .. ln.need .. "×|r " .. ItemName(ln.itemID))
            local sub = ln.unit and ((ln.src or "HV") .. " ~" .. Money(ln.unit) .. "/u") or "prix introuvable"
            if ln.have > 0 then sub = sub .. "  ·  " .. ln.have .. " possédé" .. (ln.have > 1 and "s" or "") end
            l.sub:SetText(sub)
            if ln.remaining == 0 then
                l.cost:SetText("|TInterface\\RAIDFRAME\\ReadyCheck-Ready:14:14|t")
                l.name:SetAlpha(0.55)
            else
                l.name:SetAlpha(1)
                l.cost:SetText(ln.cost and ("|cfff87171-" .. Money(ln.cost) .. "|r") or "|cff7a7a85?|r")
            end
            Place(l, ROW_H)
        end
    end
    for i = n + 1, #shop.lines do shop.lines[i]:Hide() end
    shop.content:SetHeight(math.max(1, y))
end

local function ShopRefreshSoon()
    if shop.pending then return end
    shop.pending = true
    C_Timer.After(0.3, function() shop.pending = false; ShopRefresh() end)
end

local function CreateShop()
    local f = CreateFrame("Frame", "EtchebestCookMasterShop", UIParent, "BackdropTemplate")
    f:SetSize(SHOP_W, 340)
    Skin(f, C.bg, C.border, "l")
    Hooks.FxDress(f, 54, 240, 200)
    f:SetFrameStrata("HIGH")
    f:SetMovable(true); f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        DB.shopPos = { x = self:GetLeft(), y = self:GetTop() }
    end)
    f:SetClampedToScreen(true)

    local band = f:CreateTexture(nil, "BACKGROUND")
    band:SetColorTexture(unpack(C.slate)); Tint(band, "slate")
    band:SetPoint("TOPLEFT", 1, -1); band:SetPoint("TOPRIGHT", -1, -1); band:SetHeight(34)
    local mark = f:CreateTexture(nil, "OVERLAY")
    mark:SetColorTexture(AR())
    mark:SetPoint("TOPLEFT", 1, -1); mark:SetSize(40, 3)

    local title = Label(f, 13, C.text, "LEFT")
    SetFontSafe(title, 13, "", "title")
    title:SetPoint("TOPLEFT", 12, -12)
    title:SetText("Etchebest |cff" .. AccentHex() .. "CookMaster|r")
    local sub = Label(f, 11, C.muted, "LEFT")
    sub:SetPoint("TOPLEFT", 12, -44)
    sub:SetText("Liste de courses :")
    if ROUND then   -- même en-tête que la fenêtre principale
        band:Hide(); mark:Hide()
        SetFontSafe(title, 17, "", true)
        title:ClearAllPoints(); title:SetPoint("TOPLEFT", 16, -11)
        title:SetText(Hooks.fx and ("Etchebest |cff" .. AccentHex() .. "CookMaster|r") or "Etchebest CookMaster")
        sub:ClearAllPoints(); sub:SetPoint("TOPLEFT", 16, -34)
        sub:SetText("la liste de courses")
    end

    local closeX = FlatButton(f, 20, 18, "×")
    closeX:SetPoint("TOPRIGHT", -8, -9)
    if ROUND then closeX:SetSize(24, 24); closeX:ClearAllPoints(); closeX:SetPoint("TOPRIGHT", -12, -11) end
    SetFontSafe(closeX.text, 16)
    closeX.aApply = function(self, t)   -- même croix rouge que la fenêtre principale
        self:SetBackdropBorderColor(Mix({ 0.62, 0.20, 0.20, 1 }, { 0.95, 0.32, 0.32, 1 }, t))
        self:SetBackdropColor(Mix(C.panel, { 0.45, 0.12, 0.12, 1 }, t * 0.8))
        self.text:SetTextColor(Mix({ 0.95, 0.35, 0.35, 1 }, { 1, 0.65, 0.65, 1 }, t))
    end
    closeX.aApply(closeX, 0)
    Hooks.FxClose(closeX)
    closeX:SetScript("OnClick", function() DB.showShop = false; Hooks.ShopApply(); if frame and frame.chkShop then frame.chkShop:SetChecked(false) end end)
    closeX:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Fermer la liste de courses", 1, 1, 1)
        GameTooltip:AddLine("Pour la rouvrir : case « Liste de courses » de l'en-tête.", 0.75, 0.75, 0.75, true)
        GameTooltip:Show()
    end)
    closeX:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then DB.showShop = false; Hooks.ShopApply(); if frame and frame.chkShop then frame.chkShop:SetChecked(false) end end
    end)
    local clear = FlatButton(f, 46, 18, "Vider")
    clear:SetPoint("RIGHT", closeX, "LEFT", -6, 0)
    if ROUND then clear:SetHeight(24) end
    SetFontSafe(clear.text, 10)
    clear:SetScript("OnClick", function() wipe(DB.shopping); ShopRefresh() end)

    shop.progress = Label(f, 10, C.text, "LEFT")
    shop.progress:SetPoint("TOPLEFT", 12, -62)
    shop.progress:SetPoint("RIGHT", f, "RIGHT", -10, 0)
    shop.progress:SetWordWrap(false)

    local barBg = f:CreateTexture(nil, "ARTWORK")
    barBg:SetColorTexture(1, 1, 1, 0.07)
    barBg:SetPoint("TOPLEFT", 12, -78); barBg:SetPoint("TOPRIGHT", -12, -78); barBg:SetHeight(3)
    shop.barFill = f:CreateTexture(nil, "OVERLAY")
    shop.barFill:SetColorTexture(AR())
    OnAccent(function()
        mark:SetColorTexture(AR()); shop.barFill:SetColorTexture(AR())
        if Hooks.fx or not ROUND then title:SetText("Etchebest |cff" .. AccentHex() .. "CookMaster|r") end
    end)
    shop.barFill:SetPoint("TOPLEFT", 12, -78); shop.barFill:SetHeight(3)
    shop.barFill:Hide()

    local sf = CreateFrame("ScrollFrame", nil, f)
    sf:SetPoint("TOPLEFT", 8, -88)
    sf:SetPoint("BOTTOMRIGHT", -8, 10)
    local content = CreateFrame("Frame", nil, sf)
    content:SetSize(SHOP_W - 16, 1)
    sf:SetScrollChild(content)
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(self, d)
        local max = math.max(0, content:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - d * ROW_H * 2)))
    end)
    shop.content = content

    shop.empty = Label(f, 11, C.muted, "CENTER")
    shop.empty:SetPoint("CENTER", 0, 0)
    shop.empty:SetWidth(SHOP_W - 50)
    shop.empty:SetText("Clic droit sur une recette dans Etchebest CookMaster pour l'ajouter (avec le nombre de crafts choisi).")

    shop.frame = f
    f:Hide()
end

-- Position : mémorisée après un déplacement, sinon à droite de l'HV (appliquée seulement à l'ouverture)
local function ShopPlace()
    local f = shop.frame
    f:ClearAllPoints()
    if DB.shopPos then
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", DB.shopPos.x, DB.shopPos.y)
    else
        local ah = AHFrame()
        if ah then f:SetPoint("TOPLEFT", ah, "TOPRIGHT", 6, 0)
        elseif frame then f:SetPoint("TOPLEFT", frame, "TOPRIGHT", 6, 0)
        else f:SetPoint("CENTER", 300, 0) end
    end
end

-- La liste n'est visible que lorsque la fenêtre principale de l'addon est ouverte
local function ShopShow()
    if not shop.frame then return end
    if not shop.frame:IsShown() then
        ShopPlace()
        shop.frame:Show()
    end
    ShopRefresh()
end

Hooks.ShopRefresh = function() ShopRefresh() end
-- Affiche ou masque la liste selon l'option et l'état de la fenêtre principale
Hooks.ShopApply = function()
    if not shop.frame then return end
    if frame and frame:IsShown() and DB.showShop ~= false then ShopShow() else shop.frame:Hide() end
end
Hooks.ShopResetPos = function()
    DB.shopPos = nil
    if shop.frame and shop.frame:IsShown() then ShopPlace() end
end

-- Ajout d'une recette (clic droit dans la liste principale)
_G.EtchebestShopAdd = function(e)
    if not e or not e.reagents or #e.reagents == 0 then return end
    local N = math.max(1, DB.crafts or 1)
    local reagents = {}
    for _, rg in ipairs(e.reagents) do
        reagents[#reagents + 1] = { itemID = rg.itemID, qty = rg.qty }
        if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(rg.itemID) end
    end
    local updated = false
    for _, ent in ipairs(DB.shopping) do
        if ent.recipeID == e.recipeID then
            ent.crafts, ent.reagents, updated = N, reagents, true
            break
        end
    end
    if updated then
        Chat(string.format("%s : %d crafts (liste mise à jour).", e.name, N))
    else
        DB.shopping[#DB.shopping + 1] = { recipeID = e.recipeID, name = e.name, crafts = N, reagents = reagents, prof = state.profName }
        Chat(string.format("%d× %s ajouté à la liste de courses.", N, e.name))
    end
    DB.showShop = true
    if frame and frame.chkShop then frame.chkShop:SetChecked(true) end
    if frame and not frame:IsShown() then frame:Show() end  -- ouvre l'addon, ce qui affiche la liste
    ShopShow()
end

---------------------------------------------------------------------
-- Icône sur la fenêtre de l'hôtel des ventes
---------------------------------------------------------------------
AttachAHLauncher = function()
    local ah = AHFrame()
    if not ah then return end
    local b = state.ahLauncher
    if not b then
        b = MakeDockTab("EtchebestCookMasterAHLauncher", ah)
        state.ahLauncher = b
    end
    PlaceDockTab(b, ah, DB.dockAH)
end

---------------------------------------------------------------------
-- Événements et commandes
---------------------------------------------------------------------
-- Apprend les prix d'achat quand tu ouvres un marchand (prix en or uniquement)
local function ScanMerchant()
    if not DB or not GetMerchantNumItems then return end
    for i = 1, GetMerchantNumItems() do
        local price, qty, extended
        if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
            local info = C_MerchantFrame.GetItemInfo(i)
            if info then price, qty, extended = info.price, info.stackCount, info.hasExtendedCost end
        elseif GetMerchantItemInfo then
            local _, _, pr, q, _, _, _, ext = GetMerchantItemInfo(i)
            price, qty, extended = pr, q, ext
        end
        local link = GetMerchantItemLink and GetMerchantItemLink(i)
        local id = link and tonumber(link:match("item:(%d+)"))
        if id and price and price > 0 and not extended then
            DB.vendorSeen[id] = price / math.max(1, qty or 1)
        end
    end
end

---------------------------------------------------------------------
-- Bouton de la minimap
---------------------------------------------------------------------
local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end

local function MinimapPlace()
    local b = state.mini
    if not (b and Minimap) then return end
    local a = DB.minimapAngle or 3.93
    local r = (Minimap:GetWidth() / 2) + 5
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

local function CreateMinimapButton()
    if state.mini or not Minimap then return end
    local b = CreateFrame("Button", "EtchebestCookMasterMinimapButton", Minimap)
    b:SetSize(32, 32)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20); bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background"); bg:SetPoint("TOPLEFT", 7, -5)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(17, 17); icon:SetPoint("TOPLEFT", 7, -6)
    icon:SetTexture(CookIcon()); icon:SetTexCoord(0, 1, 0, 1)
    local ring = b:CreateTexture(nil, "OVERLAY")
    ring:SetSize(53, 53); ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder"); ring:SetPoint("TOPLEFT")
    state.miniIcon, state.miniBG, state.miniRing = icon, bg, ring
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    b:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            if frame then frame:Show(); SetTab("options") end
        else
            ToggleMain()
        end
    end)
    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local sc = Minimap:GetEffectiveScale()
            DB.minimapAngle = atan2(cy / sc - my, cx / sc - mx)
            MinimapPlace()
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    b.aCur, b.aTarget = 0, 0
    b.aApply = function(self, t)
        local z = (DB.rainbow and 28 or 17) * (1 + 0.14 * t)
        icon:SetSize(z, z)
    end
    b:SetScript("OnEnter", function(self)
        AnimTo(self, 1)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Etchebest CookMaster", AR())
        GameTooltip:AddLine("Clic gauche : ouvrir / fermer", 1, 1, 1)
        GameTooltip:AddLine("Clic droit : options", 1, 1, 1)
        GameTooltip:AddLine("Glisser : déplacer le bouton", 0.6, 0.6, 0.65)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self) AnimTo(self, 0); GameTooltip:Hide() end)
    state.mini = b
    MinimapPlace()
    b:SetShown(not DB.minimapHide)
end

Hooks.MinimapApply = function()
    CreateMinimapButton()
    if state.mini then state.mini:SetShown(not DB.minimapHide) end
end
Hooks.DockApply = function()
    if state.launcher and state.launcher:GetParent() then PlaceDockTab(state.launcher, state.launcher:GetParent(), DB.dockTrade) end
    if state.ahLauncher and state.ahLauncher:GetParent() then PlaceDockTab(state.ahLauncher, state.ahLauncher:GetParent(), DB.dockAH) end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("TRADE_SKILL_SHOW")
ev:RegisterEvent("TRADE_SKILL_CLOSE")
ev:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
ev:RegisterEvent("MERCHANT_SHOW")
ev:RegisterEvent("AUCTION_HOUSE_SHOW")
ev:RegisterEvent("AUCTION_HOUSE_CLOSED")
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
ev:RegisterEvent("BAG_UPDATE_DELAYED")
ev:RegisterEvent("MERCHANT_UPDATE")
pcall(ev.RegisterEvent, ev, "SKILL_LINES_CHANGED")
if ev.RegisterUnitEvent then ev:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
else ev:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED") end
ev:SetScript("OnEvent", function(_, event, arg1, arg2, arg3)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON then
            EtchebestCookMasterDB = EtchebestCookMasterDB or {}
            -- reprise des réglages des anciennes versions (Etchebest CookMaster, CookProfit)
            if next(EtchebestCookMasterDB) == nil then
                local old = (EtchebestProfitDB and next(EtchebestProfitDB) ~= nil and EtchebestProfitDB)
                    or (CookProfitDB and next(CookProfitDB) ~= nil and CookProfitDB)
                if old then for k, v in pairs(old) do EtchebestCookMasterDB[k] = v end end
            end
            DB = EtchebestCookMasterDB
            if DB.tsmBuy == nil and type(DB.tsmSource) == "string" then
                DB.tsmBuy, DB.tsmSell = DB.tsmSource, DB.tsmSource   -- reprise de l'ancien réglage
            end
            for k, v in pairs(DEFAULTS) do
                if DB[k] == nil then DB[k] = (type(v) == "table") and {} or v end
            end
            DB.crafts = math.max(1, tonumber(DB.crafts) or 1)
            DB.skinV3 = true
            DB.debug = false   -- l'option n'existe plus : /ecm log suffit
            if not DB.skinV4 then DB.skinV4 = true; DB.theme = "apple"; DB.accent = nil end
            if not DB.dockV2 then DB.dockV2 = true; DB.dockTrade = "in"; DB.dockAH = "in" end
            if not DB.srcV1 then DB.srcV1 = true; DB.source = "Auctionator" end
            NormalizeSource()
            if not DB.polestarV1 then   -- thème Polestar par défaut (une seule fois)
                DB.polestarV1 = true; DB.rainbow = false
                DB.theme = "polestar"; DB.accent = nil; DB.accentPreset = nil
            end
            if not DB.fojjiV1 then   -- thème Fojji partout (une seule fois)
                DB.fojjiV1 = true; DB.rainbow = false
                DB.theme = "fojji"; DB.accent = nil; DB.accentPreset = nil
            end
            ApplyTheme(DB.theme)
            if ROUND then Hooks.SetRowH(38, 44) end
            if type(DB.accent) == "table" and DB.accent[1] then
                SetTint(DB.accent[1], DB.accent[2], DB.accent[3], DB.accentPreset)
            end
            CreateUI()
            CreateShop()
            ApplyAppearance()
            InstallBuyHooks()
            CreateMinimapButton()
            Hooks.UpdateUnicorn()
            frame:HookScript("OnShow", function() Hooks.ShopApply() end)
            frame:HookScript("OnHide", function()
                if shop.frame then shop.frame:Hide() end
                if state.blizzHidden then
                    if C_TradeSkillUI and C_TradeSkillUI.CloseTradeSkill then pcall(C_TradeSkillUI.CloseTradeSkill) end
                    Hooks.RestoreBlizzProf()
                end
            end)
        end
    elseif event == "SKILL_LINES_CHANGED" then
        Hooks.LayoutTabs()
    elseif event == "AUCTION_HOUSE_SHOW" then
        C_Timer.After(0.2, AttachAHLauncher)
        C_Timer.After(0.4, Refresh)
    elseif event == "AUCTION_HOUSE_CLOSED" then
        C_Timer.After(0.3, Refresh)
    elseif event == "GET_ITEM_INFO_RECEIVED" or event == "BAG_UPDATE_DELAYED" then
        if event == "BAG_UPDATE_DELAYED" or state.dePending then Hooks.DezSoon() end
        if shop.frame and shop.frame:IsShown() then ShopRefreshSoon() end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if arg1 == "player" and arg3 then RecordCraft(arg3) end
    elseif event == "TRADE_SKILL_CLOSE" then
        Hooks.RestoreBlizzProf()
    elseif event == "TRADE_SKILL_SHOW" then
        if state.silentUntil and (GetTime and GetTime() or 0) < state.silentUntil then Hooks.HideBlizzProf()
        else Hooks.RestoreBlizzProf() end
        state.indexTried = false
        C_Timer.After(0.2, function()
            local ok, info = pcall(function() return C_TradeSkillUI.GetBaseProfessionInfo() end)
            Log("le jeu a ouvert : " .. tostring(ok and type(info) == "table" and info.professionName or "?"))
        end)
        C_Timer.After(0.2, AttachLauncher)
    elseif event == "TRADE_SKILL_LIST_UPDATE" then
        if time() - (state.lastIndex or 0) > 30 then IndexRecipes() end
        Refresh()
    elseif event == "MERCHANT_SHOW" or event == "MERCHANT_UPDATE" then
        ScanMerchant()
    end
end)

local function Say(msg) print("|cff" .. AccentHex() .. "Etchebest CookMaster|r: " .. msg) end

SLASH_ETCHEBESTCOOKMASTER1 = "/cookmaster"
SLASH_ETCHEBESTCOOKMASTER2 = "/ecm"
SLASH_ETCHEBESTCOOKMASTER3 = "/etchebest"
SLASH_ETCHEBESTCOOKMASTER4 = "/ep"
SLASH_ETCHEBESTCOOKMASTER5 = "/cp"
SlashCmdList.ETCHEBESTCOOKMASTER = function(msg)
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    cmd = cmd:lower()
    if cmd == "vendor" then
        local id = tonumber(rest:match("item:(%d+)"))
        local gold = tonumber(rest:match("([%d%.]+)%s*$"))
        if id and gold then
            DB.vendor[id] = gold > 0 and math.floor(gold * 10000) or nil
            Say("prix PNJ " .. (gold > 0 and "enregistré" or "supprimé") .. " pour l'objet " .. id)
            Refresh()
        else
            Say("usage : /ecm vendor [lien de l'objet] prix_en_or")
        end
    elseif cmd == "tsm" then
        if rest ~= "" then DB.tsmSource = rest; DB.tsmBuy = rest; DB.tsmSell = rest; Say("source TSM (achat et vente) = " .. rest); Refresh()
        else Say("usage : /ecm tsm DBMarket  (ou DBRegionMarketAvg, DBMinBuyout...)") end
    elseif cmd == "cordon" then
        local n = tonumber(rest)
        if n and n >= 0 and n <= 100 then
            DB.cordonChance = n / 100
            Say("Cordon bleu = " .. n .. " %"); Refresh()
        else Say("usage : /ecm cordon 50") end
    elseif cmd == "proc" then
        local m = rest:lower()
        if m == "auto" or m == "on" or m == "off" then
            DB.procMode = m; Say("proc Cordon bleu : " .. m .. (m == "auto" and " (cuisine seulement)" or "")); Refresh()
        else Say("usage : /ecm proc auto|on|off  (auto = seulement en cuisine)") end
    elseif cmd == "colonnes" or cmd == "cols" then
        DB.colW = {}
        if Hooks.RelayoutCols then Hooks.RelayoutCols() end
        Say("largeurs de colonnes réinitialisées.")
    elseif cmd == "couleur" or cmd == "color" then
        local v = rest:lower()
        local r, g, b
        if v == "defaut" or v == "default" then
            Hooks.SetAccent(nil)
            Say("couleur d'accent par défaut du thème.")
            return
        elseif v == "classe" or v == "class" then
            local _, cls = UnitClass("player")
            local c = cls and RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]
            if c then r, g, b = c.r, c.g, c.b end
        else
            local hex = v:match("^#?(%x%x%x%x%x%x)$")
            if hex then
                r, g, b = tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255
            end
        end
        if r then
            Hooks.SetAccent(r, g, b)
            Say("couleur d'accent appliquée.")
        else
            Say("usage : /ecm couleur #0cd29f  |  classe  |  defaut")
        end
    elseif cmd == "minimap" then
        DB.minimapHide = not DB.minimapHide
        Hooks.MinimapApply()
        Say(DB.minimapHide and "bouton de la minimap masqué." or "bouton de la minimap affiché.")
    elseif cmd == "journal" then
        if rest == "vider" then
            DB.journal = {}; J(); Say("journal vidé."); Refresh()
        elseif frame then
            frame:Show(); SetTab("journal")
        end
    elseif cmd == "achat" then
        -- /ecm achat [lien ou id] quantité prix_unitaire_en_or
        local id = tonumber(rest:match("item:(%d+)")) or tonumber(rest:match("^(%d+)"))
        local tail = rest:gsub("|c%x+|Hitem:[^|]*|h%[[^%]]*%]|h|r", ""):gsub("^%d+%s*", "")
        local qty, gold = tail:match("(%d+)%s+([%d%.,]+)")
        qty = tonumber(qty); gold = tonumber((tostring(gold or ""):gsub(",", ".")))
        if id and qty and gold and RecordBuy(id, qty, math.floor(gold * 10000 * qty), "Manuel", true) then
            Say(string.format("achat enregistré : %d× %s à %s l'unité.", qty, ItemName(id), Money(gold * 10000)))
            Refresh()
        else
            Say("usage : /ecm achat [lien de l'objet] quantité prix_unitaire_en_or   (ex. /ecm achat [Aile] 300 1.5)")
        end
    elseif cmd == "options" or cmd == "option" or cmd == "opt" then
        if frame then frame:Show(); SetTab("options") end
    elseif cmd == "poste" or cmd == "postes" then
        if rest == "" then
            local n = 0
            for _, st in pairs(state.stations or {}) do
                n = n + 1
                Say(string.format("%s : %s%s", st.name,
                    st.off and (st.group and "ignoré" or "outil, ignoré par défaut") or (st.price and (Money(st.price) .. " (" .. st.src .. ")") or "prix introuvable"),
                    st.used and "" or "  [aucune recette ne l'utilise]"))
            end
            if n == 0 then Say("aucun poste de travail détecté dans le métier ouvert (ouvre-le d'abord).") end
            Say("usage : /ecm poste <nom> on | off | auto | <prix en or>")
        else
            local name, val = rest:match("^(.-)%s+(%S+)$")
            local st
            if name then
                local n = name:lower()
                for k, v in pairs(state.stations or {}) do
                    if k == n or k:find(n, 1, true) then st = v; break end
                end
            end
            if not st then
                Say("poste introuvable. Ouvre le métier puis tape /ecm poste pour voir la liste.")
            else
                local o = DB.stations[st.key] or {}
                local v = val:lower()
                if v == "off" then o.off = true
                elseif v == "on" then o.off = false
                elseif v == "auto" then o.off = nil; o.price = nil
                elseif tonumber(val) then o.price = math.floor(tonumber(val) * 10000); o.off = false
                else Say("usage : /ecm poste <nom> on | off | auto | <prix en or>"); return end
                DB.stations[st.key] = (next(o) ~= nil) and o or nil
                Say(st.name .. " : réglage enregistré.")
                Refresh()
            end
        end
    elseif cmd == "four" then
        if rest == "auto" or rest == "" then
            DB.ovenPrice = nil; Say("prix du four : automatique")
        else
            local g = tonumber(rest)
            if g then DB.ovenPrice = math.floor(g * 10000); Say("prix du four fixé à " .. Money(DB.ovenPrice))
            else Say("usage : /ecm four 12  (en or)  ou  /ecm four auto") end
        end
        Refresh()
    elseif cmd == "crafts" then
        local n = tonumber(rest)
        if n and n >= 1 then Say("réglage retiré : un poste de travail est toujours compté en entier, une seule fois."); Refresh()
        else Say("cette commande n'a plus d'effet : un poste de travail est toujours compté en entier, une seule fois.") end
    elseif cmd == "liste" or cmd == "courses" then
        if rest == "vider" then
            wipe(DB.shopping); ShopRefresh(); Say("liste vidée")
        elseif rest == "reset" then
            DB.shopPos = nil
            if shop.frame:IsShown() then ShopPlace() end
            Say("position de la liste réinitialisée")
        else
            ToggleMain()   -- la liste s'affiche avec la fenêtre de l'addon
        end
    elseif cmd == "metier" or cmd == "metiers" then
        local l = Hooks.ListProfessions()
        Say(#l .. " métier(s) trouvé(s) :")
        for _, p in ipairs(l) do print("  - " .. p.name .. " (id " .. tostring(p.line) .. ")") end
        Say("pour un rapport complet à copier : /ecm log")
    elseif cmd == "dez" or cmd == "desenchantement" then
        if Hooks.IsEnchanter() then frame:Show(); SetTab("de") else Say("l'onglet Désenchantement est réservé aux enchanteurs.") end
    elseif cmd == "log" or cmd == "rapport" then
        Hooks.ShowDebug()
    elseif cmd == "debug" then
        local ids = (C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetAllRecipeIDs()) or {}
        local shown = 0
        for _, id in ipairs(ids) do
            if C_TradeSkillUI.GetRecipeRequirements then
                local ok, reqs = pcall(C_TradeSkillUI.GetRecipeRequirements, id)
                if ok and type(reqs) == "table" and #reqs > 0 then
                    local info = C_TradeSkillUI.GetRecipeInfo(id)
                    local names = {}
                    for _, r in ipairs(reqs) do names[#names + 1] = tostring(type(r) == "table" and r.name or r) end
                    Say((info and info.name or id) .. " -> " .. table.concat(names, ", "))
                    shown = shown + 1
                    if shown >= 10 then break end
                end
            end
        end
        if shown == 0 then Say("aucune recette avec prérequis détectée (ou API absente)") end
        local shownFrames = {}
        for _, n in ipairs(LAUNCHER_PARENTS) do
            local f = _G[n]
            if f then shownFrames[#shownFrames + 1] = n .. (f:IsShown() and " (ouverte)" or " (fermée)") end
        end
        local names = {}
        for _, st in pairs(state.stations or {}) do names[#names + 1] = st.name .. (st.off and " (ignoré)" or "") end
        Say("postes de travail détectés : " .. (#names > 0 and table.concat(names, ", ") or "aucun"))
        Say("métier détecté : " .. tostring(state.profName) .. (state.isCooking and "  (cuisine : proc + four actifs)" or "  (pas de proc)"))
        Say("hôtel des ventes : " .. ((_G.AuctionHouseFrame and "AuctionHouseFrame") or (_G.AuctionFrame and "AuctionFrame") or "aucune fenêtre trouvée"))
        Say("fenêtres connues : " .. (#shownFrames > 0 and table.concat(shownFrames, ", ") or "aucune"))
    else
        ToggleMain()
    end
end
