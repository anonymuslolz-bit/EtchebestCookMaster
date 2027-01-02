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
    ranks = true,             -- rangs S à E devant les recettes et les annonces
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
    deKey = false,         -- achat pour dez : touche « Acheter le suivant » (false = aucune)
    deAuto = false,        -- achat pour dez : relancer le scan tout seul tant que rien n'est rentable
    deMargin = 20,         -- achat pour dez : marge minimum, en %
    deMaxPrice = 5,        -- ... prix maximum par objet, en or
    deBudget = 20,         -- ... budget d'une session, en or
    slotGame = 3,          -- casino du dez : 1 lumière tournante, 2 bande qui défile, 3 rouleaux
    slotFree = false,      -- casino du dez : proposer aussi les objets non rentables
    slotVol = 5,           -- casino du dez : volume des sons, de 0 (muet) à 5
    deNexus = false,       -- ... compter la petite chance de cristal de nexus des objets bleus
    deScanN = {},          -- ... taille du dernier scan par qualités, pour la barre de progression
    deBuys = {},           -- ... achats confirmés (servira au bilan)
    sales = {},            -- toutes les ventes HV encaissées au courrier : { t, id, name, n, net }
    owned = {},            -- mes enchères en cours, par personnage : { t, l = { { id, n, u, aid, left } } }
    sellDur = 2,           -- onglet Vendre : durée des enchères, 1 = 12 h, 2 = 24 h, 3 = 48 h
    bagTip = true,         -- infobulle des objets de mes sacs : dez, HV ou PNJ
    hist = {},             -- ventes et achats HV repris de TSM : { t, vente ?, id, n, total }
    rec = {},              -- recettes apprises, par objet fabriqué : { nom, quantité, { compo, quantité, ... } }
    histT = {},            -- dernière date reprise, par royaume
    bilOff = {},           -- objets à ne pas compter dans le Bilan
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
    -- compos relues à l'instant par le scan d'achat du dez : plus fraîches que la base d'Auctionator
    local live = DB.source ~= "TSM" and Hooks.live and Hooks.live[itemID]
    if live and GetTime() - live.t < 1800 then return live.p end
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
    if Hooks.FontCheck then local bad, all = Hooks.FontCheck(); A("Police", string.format("%d textes, %d pas encore dans la bonne police", all, bad)) end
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
    A("Filtre vendus/jour", string.format("min. %s, ventes connues de TSM pour %s recettes sur %s, %s masquées (+ %s par les options)", tostring(DB.minSold), tostring(state.soldN), tostring(state.soldAsk), tostring(state.hidden), tostring(state.hiddenFilter)))
    local names = {}
    for _, p in ipairs(Hooks.ListProfessions and Hooks.ListProfessions() or {}) do names[#names + 1] = p.name .. "(" .. tostring(p.line) .. ")" end
    A("Métiers trouvés", #names > 0 and table.concat(names, ", ") or "aucun")
    local nr = 0
    for _ in pairs(DB.rec or {}) do nr = nr + 1 end
    local jc = DB.journal and DB.journal.crafts or {}
    A("Crafts notés", #jc .. ", recettes connues " .. nr)
    for i = #jc, math.max(1, #jc - 7), -1 do
        local c = jc[i]
        L[#L + 1] = string.format("  %s  %d x %s (%s objets), composants %d, dont estimé %d", date("%d/%m %H:%M", c.t), c.casts or 0, ItemName(c.out), tostring(c.units), math.floor(c.cost or 0), math.floor(c.est or 0))
    end
    A("Fenêtre métier ouverte", Hooks.TradeShown and tostring(Hooks.TradeShown()) or "?")
    A("Hôtel des ventes ouvert", (_G.AuctionHouseFrame and _G.AuctionHouseFrame:IsShown()) and true or false)
    if Hooks.DezScan then
        pcall(Hooks.DezScan)
        L[#L + 1] = ""
        L[#L + 1] = "--- Désenchantement (sacs, " .. #(state.deDiag or {}) .. " objets) ---"
        local sv = Hooks.Salvager
        local au = {}
        sv.Auras(function(n, id) au[#au + 1] = n .. " (" .. id .. ")" end)
        local a, x = sv.Stats(true); local b, y = sv.Stats(false)
        L[#L + 1] = string.format("Récupérateur : %d en sac, bonus %s, recharge %d s, posé par moi %s ; verts avec : %d dez (%+d %%), sans : %d dez (%+d %%)",
            sv.Count(), tostring(sv.on), sv.Wait(), sv.Left() and "encore " .. sv.Clock(sv.Left()) or "non", a, x, b, y)
        L[#L + 1] = "Améliorations actives : " .. (#au > 0 and table.concat(au, ", ") or "aucune")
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
            if info.learned and #rs > 0 and not (C_TradeSkillUI.IsTradeSkillLinked and C_TradeSkillUI.IsTradeSkillLinked()) then
                local m = {}
                for _, r in ipairs(rs) do m[#m + 1] = r.itemID; m[#m + 1] = r.qty end
                DB.rec[sch.outputItemID] = { info.name, state.recipes[id].yield, m }
            end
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
    while #j.buys > 2000 do table.remove(j.buys, 1) end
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
    Log(string.format("craft noté : %s, composants %d (estimé %d), %d au total", tostring(r.name), math.floor(cost), math.floor(est), p.crafts))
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

-- Recherche : minuscules, sans accents, pour que « epice » trouve « Épicé »
Hooks.Norm = function(t)
    if not Hooks.fold then
        Hooks.fold = { ["\197\147"] = "oe", ["\197\146"] = "oe", ["\195\134"] = "ae", ["\195\166"] = "ae" }
        for from, to in pairs({ ["àáâãäåÀÁÂÃÄÅ"] = "a", ["çÇ"] = "c", ["èéêëÈÉÊË"] = "e", ["ìíîïÌÍÎÏ"] = "i", ["ñÑ"] = "n", ["òóôõöÒÓÔÕÖ"] = "o", ["ùúûüÙÚÛÜ"] = "u" }) do
            for ch in from:gmatch("[\195][\128-\191]") do Hooks.fold[ch] = to end
        end
    end
    return (tostring(t or ""):gsub("\226\128\153", "'"):gsub("[\195\197][\128-\191]", Hooks.fold):lower())
end
-- Vrai si tous les mots tapés sont dans le nom de la recette, de l'objet fabriqué ou d'un même composant ; 2e valeur : ce composant
Hooks.Match = function(q, name, itemID, reagents)
    local function has(t)
        t = Hooks.Norm(t)
        for w in q:gmatch("%S+") do if not t:find(w, 1, true) then return false end end
        return true
    end
    local function item(id)
        local n = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
        if not n then
            state.searchWait = true
            if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
        end
        return n
    end
    if has(name) then return true end
    local out = itemID and item(itemID)
    if out and has(out) then return true end
    for _, rg in ipairs(reagents or {}) do
        local n = rg.itemID and item(rg.itemID)
        if n and has(n) then return true, n end
    end
    return false
end

local function Compute()
    local list = {}
    state.searchWait = false
    if not (C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs) then return list end
    local ids = C_TradeSkillUI.GetAllRecipeIDs() or {}

    state.profName, state.isCooking = DetectProfession(ids)
    -- une recherche ne survit pas à un changement de métier, et passe outre les filtres : on cherche dans tout le métier
    if state.search and state.searchProf and state.profName and state.searchProf ~= state.profName and Hooks.ClearSearch then Hooks.ClearSearch(true) end
    local query = state.search
    if query then state.searchProf = state.profName end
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

    -- Ventes par jour : si TSM n'en connaît aucune pour tout le métier (données régionales absentes), le filtre est ignoré
    -- au lieu de cacher toutes les recettes
    local solds, schs = {}, {}
    state.soldN, state.soldAsk = 0, 0
    for _, id in ipairs(ids) do
        local info = C_TradeSkillUI.GetRecipeInfo(id)
        if info and (info.learned or DB.showUnlearned) then
            local sch = C_TradeSkillUI.GetRecipeSchematic(id, false)
            schs[id] = sch
            if sch and sch.outputItemID then
                state.soldAsk = state.soldAsk + 1
                solds[id] = GetSoldPerDay(sch.outputItemID)
                if solds[id] then state.soldN = state.soldN + 1 end
            end
        end
    end
    local canSold = state.soldN > 0

    for _, id in ipairs(ids) do
        local info = C_TradeSkillUI.GetRecipeInfo(id)
        local stRecipe = info and info.name and stations[info.name:lower()]
        if info and (info.learned or DB.showUnlearned) then
            -- poste ou outil compté dans le coût des autres recettes : filtré comme le reste, seulement signalé à côté du nom
            local isStation = stRecipe and not stRecipe.off or false
            local sch = schs[id]
            local hasOut = sch and sch.outputItemID
            local sold = solds[id]
            local filtered = not query and hasOut and DB.minSold > 0 and canSold and (not sold or sold < DB.minSold)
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
                    itemID = sch.outputItemID, recipeID = id, isStation = isStation,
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
                if query then keep, e.via = Hooks.Match(query, e.name, e.itemID, reagents) end
                if not query and keep and DB.onlyCraftable then
                    for _, rg in ipairs(reagents) do
                        if Owned(rg.itemID) < rg.qty * N then keep = false; break end
                    end
                end
                if keep then list[#list + 1] = e elseif not query then hiddenFilter = hiddenFilter + 1 end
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
-- Une police peut ne pas être encore chargée par le jeu à la connexion : SetFont échoue et le texte garde la police de secours.
-- Tous les textes sont donc retenus, et ceux qui n'ont pas la bonne police sont repris un peu plus tard, puis à l'ouverture.
local FONTED = setmetatable({}, { __mode = "k" })
Hooks.FontCheck = function(fix)
    local want = FONT_BODY:lower():match("([^\\/]+)$")
    local bad, all = 0, 0
    for obj, a in pairs(FONTED) do
        all = all + 1
        local ok, file = pcall(obj.GetFont, obj)
        if ok and (type(file) ~= "string" or file:lower():match("([^\\/]+)$") ~= want) then
            if fix then Hooks.SetFont(obj, a[1], a[2], a[3]); ok, file = pcall(obj.GetFont, obj) end
            if type(file) ~= "string" or file:lower():match("([^\\/]+)$") ~= want then bad = bad + 1 end
        end
    end
    return bad, all
end
Hooks.FontRetry = function()
    if Hooks.fontWait then return end
    Hooks.fontWait = true
    for _, d in ipairs({ 1, 3, 8, 20 }) do C_Timer.After(d, function() Hooks.FontCheck(true); if d == 20 then Hooks.fontWait = nil end end) end
end
local function SetFontSafe(obj, size, flags, role)
    FONTED[obj] = { size, flags, role }
    if role == true then role = "title" end
    local spec = ROLES[role or "body"] or ROLES.body
    size = (size or 11) + 1   -- toute la police de l'addon est agrandie de 1
    local sz = math.max(9, math.floor((size - 1) * spec[2] + 0.5) + 1)
    local ok = obj:SetFont(spec[1], sz, flags or "")
    if not ok then Hooks.FontRetry() end
    if not ok then ok = obj:SetFont(FONT_INTER, sz, flags or "") end
    if not ok then ok = obj:SetFont(FONT_FALLBACK, size or 11, flags or "") end
    if not ok then obj:SetFont(FONT_FALLBACK2, size or 11, flags or "") end
end

Hooks.SetFont = SetFontSafe

-- Infobulle propre à l'addon, avec sa police : celle du jeu sert aussi aux autres addons, on n'y touche pas
do
    local tip = CreateFrame("GameTooltip", "EtchebestCookMasterTip", UIParent, "GameTooltipTemplate")
    _G.EtchebestCookMasterTip = tip
    local show, own = tip.Show, tip.SetOwner
    -- Trait fin entre deux parties : posé sur une ligne vide, replacé à chaque affichage
    tip.sepAt, tip.sepT = {}, {}
    tip.Sep = function(self) self:AddLine(" "); self.sepAt[#self.sepAt + 1] = tonumber(self:NumLines()) or 0 end
    tip.SetOwner = function(self, ...)
        for _, t in ipairs(self.sepT) do t:Hide() end
        wipe(self.sepAt)
        return own(self, ...)
    end
    tip.Show = function(self)
        for i = 1, tonumber(self:NumLines()) or 0 do
            for _, side in ipairs({ "TextLeft", "TextRight" }) do
                local fs = _G["EtchebestCookMasterTip" .. side .. i]
                if fs then SetFontSafe(fs, i == 1 and 13 or 11) end
            end
        end
        for k, i in ipairs(self.sepAt) do
            local fs, t = _G["EtchebestCookMasterTipTextLeft" .. i], self.sepT[k]
            if fs then
                if not t then t = self:CreateTexture(nil, "ARTWORK"); t:SetColorTexture(1, 1, 1, 0.22); t:SetHeight(1); self.sepT[k] = t end
                t:ClearAllPoints(); t:SetPoint("LEFT", fs, "LEFT", 0, 0); t:SetPoint("RIGHT", self, "RIGHT", -10, 0)
                t:Show()
            end
        end
        show(self)   -- après la police : la taille du cadre en dépend
    end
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

-- Animations à durée fixe : fn(q, k) à chaque image, q adouci et k linéaire, de 0 à 1. Une clé = une seule animation à la fois
do
    local run, drv = {}, CreateFrame("Frame")
    local function Close(a) if a.done then pcall(a.done) end end
    local function Step(_, dt)
        dt = math.min(dt or 0.016, 0.05)
        local keys = {}
        for k in pairs(run) do keys[#keys + 1] = k end
        for _, key in ipairs(keys) do
            local a = run[key]
            if a then
                a.t = a.t + dt
                if a.t >= 0 then
                    local k = math.min(1, a.t / a.d)
                    local ok, err = pcall(a.fn, 1 - (1 - k) ^ 3, k)
                    if not ok then Log("animation " .. key .. " : " .. tostring(err)) end
                    if (k >= 1 or not ok) and run[key] == a then run[key] = nil; Close(a) end
                end
            end
        end
        if not next(run) then drv:SetScript("OnUpdate", nil) end
    end
    Hooks.Anim = function(key, dur, fn, done, delay)
        local old = run[key]
        run[key] = nil
        if old then Close(old) end
        local a = { t = -(delay or 0), d = dur, fn = fn, done = done }
        if not DB or DB.animations == false then pcall(fn, 1, 1); Close(a); return end
        run[key] = a
        if not delay then pcall(fn, 0, 0) end
        drv:SetScript("OnUpdate", Step)
    end
    Hooks.AnimOn = function(key) return run[key] ~= nil end
    -- termine tout de suite les animations dont la clé commence par pre
    Hooks.AnimEnd = function(pre)
        for key, a in pairs(run) do
            if key:sub(1, #pre) == pre then run[key] = nil; pcall(a.fn, 1, 1); Close(a) end
        end
    end
end
Hooks.Num = function(v) return type(v) == "number" and v == v and v or nil end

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
        local r, g, bl = Mix(b.tcol or C.text, { 1, 1, 1, 1 }, b.tcol and t * 0.35 or t)   -- tcol : couleur propre (rareté)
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
-- Couleur de rareté de l'objet fabriqué ou d'un composant ; blanc tant que le jeu n'a pas chargé sa fiche
Hooks.rareWait = {}
Hooks.RareHex = function(id)
    local q
    if id and C_Item then
        if C_Item.GetItemQualityByID then q = C_Item.GetItemQualityByID(id) end
        if not q and C_Item.GetItemInfo then q = select(3, C_Item.GetItemInfo(id)) end
        if not q and C_Item.RequestLoadItemDataByID and Hooks.rareWait[id] == nil then Hooks.rareWait[id] = true; C_Item.RequestLoadItemDataByID(id) end   -- demandé une seule fois
    end
    return ({ [0] = "ff9d9d9d", [2] = "ff1eff00", [3] = "ff4aa3ff", [4] = "ffc77dff", [5] = "ffff8f38" })[q] or "fff0f0f5"
end

---------------------------------------------------------------------
-- Colonnes et lignes
---------------------------------------------------------------------
local NAME_X = 30
local ROW_H = 22
local ICON_X, ICON_S = 6, 16
Hooks.SetRowH = function(h, nameX) ROW_H = h; NAME_X = nameX; ICON_X, ICON_S = 13, 21; Hooks.rankW = 0 end
-- Décale l'icône et le nom pour laisser la place au rang ; renvoie true si ça a changé
Hooks.RankCols = function()
    local w, old = DB.ranks ~= false and 30 or 0, Hooks.rankW or 0
    Hooks.rankX = ICON_X + w - old - 22
    if w == old then return false end
    NAME_X, ICON_X, Hooks.rankW = NAME_X + w - old, ICON_X + w - old, w
    return true
end
-- r = distance au bord droit, w = largeur. Sans proc (tous les métiers sauf la cuisine),
-- les deux colonnes "proc" disparaissent et les autres s'élargissent.
local COLS = { "name", "cost", "sell", "sellProc", "profit", "profitProc", "roi" }
local LAYOUTS = {
    full = {
        name = { r = 530 }, cost = { r = 440, w = 73 }, sell = { r = 352, w = 73 },
        sellProc = { r = 256, w = 73 }, profit = { r = 160, w = 73 },
        profitProc = { r = 56, w = 73 }, roi = { r = 8, w = 44 },
    },
    simple = {
        name = { r = 356 }, cost = { r = 256, w = 73 }, sell = { r = 160, w = 73 },
        profit = { r = 56, w = 73 }, roi = { r = 8, w = 44 },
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
    local res, r = {}, 13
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

-- L'objet tel que le jeu le décrit, recopié dans notre infobulle (les autres addons n'y ajoutent rien). Renvoie faux si sa fiche manque
Hooks.ItemLines = function(T, id)
    local n = 0
    local function Ok(v) return v ~= nil and not (issecretvalue and issecretvalue(v)) end
    pcall(function()
        local d = id and C_TooltipInfo and C_TooltipInfo.GetItemByID and C_TooltipInfo.GetItemByID(id)
        local sell = Enum.TooltipDataLineType and Enum.TooltipDataLineType.SellPrice
        for _, l in ipairs(d and d.lines or {}) do
            local a, b, c, k = l.leftText, l.rightText, l.leftColor, l.rightColor
            if Ok(l.type) and sell and l.type == sell then
                if Ok(l.price) and l.price > 0 then T:AddDoubleLine("Prix de vente (PNJ)", Money(l.price), 1, 1, 1, 1, 1, 1); n = n + 1 end
            elseif Ok(a) and type(a) == "string" and a:find("%S") then
                local r, g, bl = 1, 1, 1
                if c and Ok(c.r) then r, g, bl = c.r, c.g, c.b end
                if Ok(b) and type(b) == "string" and b ~= "" then
                    local r2, g2, b2 = 1, 1, 1
                    if k and Ok(k.r) then r2, g2, b2 = k.r, k.g, k.b end
                    T:AddDoubleLine(a, b, r, g, bl, r2, g2, b2)
                else T:AddLine(a, r, g, bl, Ok(l.wrapText) and l.wrapText or false) end
                n = n + 1
            end
        end
    end)
    return n > 0
end
-- Pour un enchanteur : ce que rapporte le désenchantement de l'objet fabriqué
Hooks.CraftDez = function(T, e)
    if not (e.itemID and Hooks.IsEnchanter() and Hooks.DezVal) then return end
    local v, need, rank = Hooks.DezVal(e.itemID)
    if v == nil then return end   -- pas désenchantable
    T:Sep()
    T:AddLine("Si tu le désenchantes", AR())
    if not v then T:AddLine("Prix des compos inconnu : lance un scan.", 1, 0.5, 0.3); return end
    for _, l in ipairs(v.lots) do
        if l[2] > 0 then
            local _, _, _, _, ic = C_Item.GetItemInfoInstant(l[1])
            T:AddDoubleLine((ic and "|T" .. ic .. ":14:14:0:0:64:64:5:59:5:59|t " or "") .. "|c" .. Hooks.RareHex(l[1]) .. ItemName(l[1]) .. "|r", string.format("%d %% de chance", l[3] + 0.5), 1, 1, 1, 0.7, 0.7, 0.7)
        end
    end
    local per = v.de * (e.baseQty or 1)
    T:AddDoubleLine("Valeur du dez (par craft)", Money(per), 0.7, 0.7, 0.7, 1, 1, 1)
    if not e.missing and e.unitCost then
        local g = per - e.unitCost
        T:AddDoubleLine("Profit en le dezant", (g >= 0 and "+" or "") .. Money(g), 0.7, 0.7, 0.7, g >= 0 and 0.29 or 1, g >= 0 and 0.87 or 0.45, g >= 0 and 0.5 or 0.45)
        if e.profit then
            local N = math.max(1, DB.crafts or 1)
            local sell = e.profit / N
            T:AddDoubleLine("Le mieux", g > sell and "désenchanter" or "vendre à l'HV", 0.7, 0.7, 0.7, AR())
        end
    end
    if need and rank and rank < need then T:AddLine("Enchantement " .. need .. " requis, tu as " .. rank .. ".", 1, 0.5, 0.3) end
end

local function ShowTooltip(row)
    local e = row.entry
    if not e then return end
    local N = math.max(1, DB.crafts or 1)
    EtchebestCookMasterTip:SetOwner(row, "ANCHOR_RIGHT")
    Hooks.tipRow = row
    local hex = Hooks.RareHex(e.itemID)   -- demande la fiche si elle manque : l'infobulle se complète toute seule ensuite
    if Hooks.ItemLines(EtchebestCookMasterTip, e.itemID) then EtchebestCookMasterTip:Sep()
    else EtchebestCookMasterTip:AddLine("|c" .. hex .. e.name .. "|r") end
    if N > 1 then EtchebestCookMasterTip:AddDoubleLine("Crafts calculés", tostring(N), 0.7, 0.7, 0.7, 1, 1, 1) end
    if e.reagents and #e.reagents > 0 then
        EtchebestCookMasterTip:AddLine("Composants (par craft)", AR())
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
            EtchebestCookMasterTip:AddDoubleLine(rg.qty .. "× |c" .. Hooks.RareHex(rg.itemID) .. ItemName(rg.itemID) .. "|r", right, 1, 1, 1, cr, cg, cb)
            if rg.ah and rg.vendor then
                EtchebestCookMasterTip:AddLine(string.format("    Marchand %s · HV %s  -  moins cher : %s",
                    Money(rg.vendor * rg.qty), Money(rg.ah * rg.qty), rg.src), 0.55, 0.55, 0.6)
            end
        end
        if N > 1 then
            EtchebestCookMasterTip:AddDoubleLine("Composants × " .. N .. " crafts", Money(sum * N), 0.7, 0.7, 0.7, 1, 1, 1)
        end
        for _, st in ipairs(e.stations or {}) do
            local lbl = st.name .. " (poste, compté 1 fois)"
            EtchebestCookMasterTip:AddDoubleLine(lbl, st.charge and Money(st.charge) or "prix introuvable",
                0.6, 0.7, 0.85, 0.9, 0.9, 0.9)
        end
        EtchebestCookMasterTip:Sep()
    end
    if N > 1 then EtchebestCookMasterTip:AddDoubleLine("Coût total (" .. N .. " crafts)", Money(e.cost), 0.7, 0.7, 0.7, 1, 1, 1) end
    EtchebestCookMasterTip:AddDoubleLine(N > 1 and "Coût moyen par craft" or "Coût par craft", Money(e.unitCost), 0.7, 0.7, 0.7, 1, 1, 1)
    if e.baseQty ~= 1 then EtchebestCookMasterTip:AddDoubleLine("Objets par craft", string.format("%.2f", e.baseQty), 0.7, 0.7, 0.7, 1, 1, 1) end
    if state.isCooking then
        EtchebestCookMasterTip:AddDoubleLine("Avec proc", string.format("%.2f", e.baseQty * (1 + DB.cordonChance)),
            0.7, 0.7, 0.7, 0.4, 1, 0.4)
    end
    local per = N > 1 and " (" .. N .. " crafts)" or ""
    if e.sell then EtchebestCookMasterTip:AddDoubleLine("Vente" .. per, Money(e.sell), 0.7, 0.7, 0.7, 1, 1, 1) end
    if e.profit then
        local function P(l, v) EtchebestCookMasterTip:AddDoubleLine(l .. per, (v >= 0 and "+" or "") .. Money(v), 0.7, 0.7, 0.7, v >= 0 and 0.29 or 1, v >= 0 and 0.87 or 0.45, v >= 0 and 0.5 or 0.45) end
        P("Profit", e.profit)
        local rank = not e.missing and Hooks.Rank(e.roi)
        if rank then EtchebestCookMasterTip:AddDoubleLine("Rang", "|cff" .. Hooks.RANKS[rank] .. rank .. "|r", 0.7, 0.7, 0.7) end
        if state.isCooking and DB.cordon and e.profitProc then P("Profit avec proc", e.profitProc) end
    end
    if e.sold then
        EtchebestCookMasterTip:AddDoubleLine("Vendus / jour (région)", string.format("%.1f", e.sold), 0.7, 0.7, 0.7, 1, 1, 1)
    end
    if e.learned and diffColors[e.diff or -1] then   -- l'ancienne couleur du nom : chances de monter le métier
        EtchebestCookMasterTip:AddDoubleLine("Monter le métier", "|c" .. diffColors[e.diff] .. ({ [0] = "toujours", [1] = "souvent", [2] = "rarement", [3] = "plus jamais" })[e.diff] .. "|r", 0.7, 0.7, 0.7)
    end
    if e.stations and #e.stations > 0 then
        EtchebestCookMasterTip:AddLine("Poste de travail requis : son prix est ajouté une seule fois au coût, quel que soit le nombre de crafts.", 0.6, 0.7, 0.85, true)
    end
    Hooks.CraftDez(EtchebestCookMasterTip, e)
    local adv = e.itemID and Advice(e.itemID)
    if adv then
        EtchebestCookMasterTip:Sep()
        EtchebestCookMasterTip:AddLine("Journal (coût réel)", AR())
        EtchebestCookMasterTip:AddDoubleLine("Coût réel par unité", Money(adv.unit), 0.7, 0.7, 0.7, 1, 1, 1)
        EtchebestCookMasterTip:AddDoubleLine("Seuil de rentabilité", Money(adv.be), 0.7, 0.7, 0.7, 1, 1, 1)
        EtchebestCookMasterTip:AddDoubleLine("Prix conseillé (+" .. (DB.logMargin or 10) .. " %)", Money(adv.rec), 0.7, 0.7, 0.7, AR())
    end
    if e.missing then
        EtchebestCookMasterTip:AddLine("Un ou plusieurs prix sont introuvables.", 1, 0.5, 0.3)
    end
    EtchebestCookMasterTip:Sep()
    EtchebestCookMasterTip:AddLine("Clic : ouvrir la recette (ou chercher composants + objet si l'HV est ouvert)  ·  Maj+clic : lier  ·  Clic droit : ajouter à la liste de courses", 0.5, 0.5, 0.56, true)
    EtchebestCookMasterTip:Show()
end
Hooks.TipAgain = function()   -- la fiche de l'objet vient d'arriver pendant que l'infobulle est ouverte
    local r = Hooks.tipRow
    if r and r.entry and EtchebestCookMasterTip:IsShown() and EtchebestCookMasterTip:GetOwner() == r then ShowTooltip(r) end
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
        local fs = Label(r, 13, C.text, key == "name" and "LEFT" or "RIGHT")
        if key ~= "name" then SetFontSafe(fs, 13, "", "num") end
        fs:SetWordWrap(false)
        PlaceCol(fs, r, key)
        r.f[key] = fs
    end
    r:SetScript("OnEnter", function(self) AnimTo(self, 1); ShowTooltip(self) end)
    r:SetScript("OnLeave", function(self) AnimTo(self, 0); EtchebestCookMasterTip:Hide() end)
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
    if DB.animations == false then Refresh(); return end
    -- chaque ligne glisse de son ancienne place à la nouvelle
    local old, n = {}, 0
    for i, e in ipairs(state.list or {}) do old[e.recipeID or e] = i; n = n + 1 end
    Hooks.AnimEnd("rec")
    Refresh()
    local top = math.floor((Hooks.Num(frame.scroll:GetVerticalScroll()) or 0) / ROW_H)
    local see = math.ceil((Hooks.Num(frame.scroll:GetHeight()) or 400) / ROW_H) + 1
    for i = top + 1, math.min(top + see, #state.list) do
        local r, j = rows[i], old[state.list[i].recipeID or state.list[i]]
        if r and j and j ~= i then
            local d = math.max(-see, math.min(see, i - j)) * ROW_H
            Hooks.Anim("rec" .. i, 0.5, function(q)
                local y = -(i - 1) * ROW_H + d * (1 - q)
                r:SetPoint("TOPLEFT", frame.content, "TOPLEFT", 0, y); r:SetPoint("TOPRIGHT", frame.content, "TOPRIGHT", 0, y)
            end)
        end
    end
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
        Hooks.Bil.Refresh()
        return
    elseif DB.tab == "sell" then
        Hooks.Sell.Refresh()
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
    frame.empty:SetText(state.search and "Aucune recette trouvée dans ce métier." 
        or (state.hidden or 0) + (state.hiddenFilter or 0) > 0 and string.format("%d recette%s masquée%s par tes filtres.\n\n%s", state.hidden + state.hiddenFilter,
            state.hidden + state.hiddenFilter > 1 and "s" or "", state.hidden + state.hiddenFilter > 1 and "s" or "",
            state.hidden > 0 and "Baisse « Vendus/jour min » en haut (0 = tout afficher)." or "Regarde les filtres dans l'onglet Options.")
        or "Choisis un métier avec le bouton « Métier », puis clique sur Actualiser.")
    if state.searchWait and state.search and (state.searchTry or 0) < 3 then   -- noms d'objets en cours de chargement
        state.searchTry = (state.searchTry or 0) + 1
        C_Timer.After(0.8, function() if state.search then Refresh() end end)
    end

    -- Adaptation au métier : case proc et colonnes proc réservées à la cuisine
    local cooking = state.isCooking and true or false
    frame.chkProc:SetShown(cooking)
    frame.lblCrafts:ClearAllPoints()
    if cooking then frame.lblCrafts:SetPoint("LEFT", frame.chkProc, "RIGHT", 16, 0)
    else frame.lblCrafts:SetPoint("LEFT", frame.lastSrcBtn or frame.btnAuc, "RIGHT", 20, 0) end
    frame.sub:SetText(state.profName and ("· " .. state.profName) or "la rentabilité à la carte")
    local fullLayout = state.useProc and true or false
    local moved = Hooks.RankCols()
    if not frame.rankHead then frame.rankHead = Label(frame.head, 10, C.chalk, "CENTER"); SetFontSafe(frame.rankHead, 10, "", "title"); frame.rankHead:SetText("RANG") end
    frame.rankHead:SetShown(DB.ranks ~= false)
    frame.rankHead:ClearAllPoints(); frame.rankHead:SetPoint("CENTER", frame.head, "LEFT", Hooks.rankX, 0)
    if moved then for _, row in ipairs(rows) do row.aApply(row, row.aCur or 0) end end
    if state.layoutCooking ~= fullLayout or moved then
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
        Hooks.RankTag(r, not e.missing and Hooks.Rank(e.roi) or nil, 16, Hooks.rankX)
        local f = r.f
        f.name:SetText("|c" .. Hooks.RareHex(e.itemID) .. e.name .. "|r" ..
            StationTag(e) ..
            (e.learned and "" or "  |cff7a7a85[non apprise]|r") .. (e.isStation and "  |cff8b919c· poste de travail|r" or "") .. (e.via and ("  |cff8b919c· " .. e.via .. "|r") or ""))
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
    if state.search then
        info = string.format("%d recette%s trouvée%s · filtres ignorés pendant la recherche", #list, #list > 1 and "s" or "", #list > 1 and "s" or "")
    elseif DB.minSold > 0 then
        if TSM_API and (state.soldN or 0) == 0 and (state.soldAsk or 0) > 0 then
            info = info .. " · |cffffb35cfiltre ventes/jour ignoré : TSM n'a pas ces données|r"
        elseif TSM_API then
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

-- Rangs : ROI d'une recette ou marge d'une annonce, en %
Hooks.RANKS = { S = "d9a3ff", A = "ffd36b", B = "7cc8ff", C = "7fe0c4", D = "8796ad", E = "ff7d86" }
Hooks.Rank = function(p)
    if DB.ranks == false or not p or p ~= p then return end
    p = math.floor(p + 0.5)   -- comme le pourcentage affiché
    return p >= 120 and "S" or p >= 100 and "A" or p >= 70 and "B" or p >= 50 and "C" or p >= 0 and "D" or "E"
end
-- size : taille de la lettre, x : son centre depuis la gauche ; une lueur derrière S et A
Hooks.RankTag = function(r, rank, size, x)
    if not r.rk then
        if not rank then return end
        r.rkH = r:CreateTexture(nil, "ARTWORK", nil, -2); r.rkH:SetTexture(MEDIA .. "sl_halo.tga"); r.rkH:SetSize(size * 2.1, size * 2.1)
        r.rk = Label(r, size, C.text, "CENTER")
        r.rkH:SetPoint("CENTER", r.rk)
    end
    r.rk:SetShown(rank and true or false)
    r.rkH:SetShown((rank == "S" or rank == "A") and true or false)
    if not rank then return end
    r.rk:ClearAllPoints(); r.rk:SetPoint("CENTER", r, "LEFT", x, 0)
    r.rk:SetText("|cff" .. Hooks.RANKS[rank] .. rank .. "|r")
    if rank == "S" then PaintTex(r.rkH, 0.69, 0.30, 1, 0.5) elseif rank == "A" then PaintTex(r.rkH, 1, 0.62, 0.18, 0.4) end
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
            PaintTex(self.line, a[1], a[2], a[3], frame and frame.tabLine and 0 or k)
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
            tb:ClearAllPoints(); tb:SetPoint("TOPLEFT", x, Hooks.fx and -61 or -58); tb.px = x
            x = x + tb:GetWidth() + (ROUND and 2 or 6)
        end
    end
    if frame.seg then frame.seg:SetWidth(x - 14) end
    Hooks.SlideTab(DB.tab)
end

local function SetTab(key, animate)
    if key ~= "options" and key ~= "journal" and key ~= "sell" and not (key == "de" and Hooks.IsEnchanter()) then key = "list" end
    local from, to = 0, 0
    for i, k in ipairs(frame.tabOrder) do if k == DB.tab then from = i end if k == key then to = i end end
    DB.tab = key
    for k, t in pairs(frame.tabs) do t:SetActive(k == key) end
    Hooks.SlideTab(key, animate)
    if animate then state.stagger = true end
    for _, w in ipairs(frame.listWidgets) do w:SetShown(key == "list") end
    frame.optSF:SetShown(key == "options")
    Hooks.Bil.Show(key == "journal")
    frame.sv:SetShown(key == "sell")
    if key == "options" and not state.stations then Compute() end
    Refresh()
    if animate then
        if key == "options" then FadeIn(frame.optSF) elseif key == "journal" then FadeIn(frame.bv) elseif key == "de" then FadeIn(frame.dv) elseif key == "sell" then FadeIn(frame.sv) end
        if from ~= to then
            local dir = to > from and 1 or -1
            if key == "options" then Hooks.SlideIn("slide", frame.optSF, { 21, -104, -34, 13 }, dir)
            elseif key == "journal" then Hooks.SlideIn("slide", frame.bv, { 21, -104, -21, 13 }, dir); Hooks.Bil.Go()
            elseif key == "sell" then Hooks.SlideIn("slide", frame.sv, { 21, -104, -21, 13 }, dir)
            elseif key == "de" then Hooks.SlideIn("slide", frame.dv, { 21, -104, -21, 13 }, dir)
            else Hooks.SlideIn("slide", frame.scroll, { 21, -205, -39, 52 }, dir) end
        end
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
    "useStations", "minSold", "deQ2", "deQ3", "deQ4", "deOnly", "deMinSold", "deKey", "deAuto", "deMargin", "deMaxPrice", "deBudget", "deNexus", "bilGroup", "sellDur", "bagTip", "slotVol", "slotFree", "slotGame", "minProfit", "minRoi", "hideLoss", "hideMissing", "onlyCraftable",
    "showUnlearned", "sortBy", "sortDesc", "logMargin", "logBuy", "logAll", "logCrafts", "animations", "ranks", "theme", "minimapHide", "dockTrade", "dockAH", "shopOwned", "shopBank", "showShop", "scale", "opacity",
}

local function ResetOptions()
    for _, k in ipairs(OPTION_KEYS) do
        if DEFAULTS[k] ~= nil then DB[k] = DEFAULTS[k] end
    end
    DB.accent = nil
    DB.colW = {}
    DB.rainbow = false
    DB.deSel = {}
end

local function HexToRGB(hex)
    local h = tostring(hex or ""):lower():match("^#?(%x%x%x%x%x%x)$")
    if not h then return nil end
    return tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255
end

local function BuildOptions()
    local sf = CreateFrame("ScrollFrame", nil, frame)
    sf:SetPoint("TOPLEFT", 21, -104)
    sf:SetPoint("BOTTOMRIGHT", -34, 13)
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

    -- Choix d'une touche : clic, puis la touche voulue (Échap annule, clic droit efface)
    local function KeyRow(label, desc, get, set)
        local h = RowLabel(label, desc, y, 190)
        local b = FlatButton(content, 160, 24, "")
        b:SetPoint("TOPRIGHT", content, "TOPRIGHT", -12, -y)
        b.text:SetWidth(150); b.text:SetWordWrap(false)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        local AS = Hooks.DezBuyState()
        local function Paint()
            b:SetActive(b.wait and true or false)
            b.text:SetText(b.wait and "Appuie sur une touche..." or get() and AS.KeyText(get()) or "Choisir une touche")
        end
        local function Stop()
            if not b.wait then return end
            b.wait, AS.capture = nil, nil
            pcall(b.EnableKeyboard, b, false)
            Paint()
        end
        local function Take(k)
            k = (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "") .. (IsShiftKeyDown() and "SHIFT-" or "") .. k
            set(k); Stop()
            local other = GetBindingAction and GetBindingAction(k)
            Chat("touche « " .. AS.KeyText(k) .. " » : achète le suivant pendant une session d'achat" .. (other and other ~= "" and ". Son action habituelle (" .. (_G["BINDING_NAME_" .. other] or other) .. ") est remplacée seulement à ce moment-là." or "."))
        end
        b:SetScript("OnClick", function(_, btn)
            if btn == "RightButton" then Stop(); set(false); Paint(); return end
            if b.wait then Stop(); return end
            if InCombatLockdown() then Chat("impossible de choisir une touche en combat."); return end
            b.wait, AS.capture = true, true
            b:EnableKeyboard(true)
            if b.SetPropagateKeyboardInput then b:SetPropagateKeyboardInput(false) end
            Paint()
        end)
        b:SetScript("OnKeyDown", function(_, k)
            if not b.wait then return end
            if k == "ESCAPE" then Stop(); return end
            if k:find("^[LR]?SHIFT$") or k:find("^[LR]?CTRL$") or k:find("^[LR]?ALT$") or k:find("^[LR]?META$") or k == "UNKNOWN" or k == "PRINTSCREEN" then return end
            Take(k)
        end)
        b:HookScript("OnMouseDown", function(_, btn)   -- boutons du milieu et latéraux de la souris, en visant le bouton
            if not b.wait or btn == "LeftButton" or btn == "RightButton" then return end
            Take(btn == "MiddleButton" and "BUTTON3" or btn:upper())
        end)
        b:HookScript("OnHide", Stop)
        b:HookScript("OnEnter", function(self)
            local T = EtchebestCookMasterTip
            T:SetOwner(self, "ANCHOR_LEFT"); T:AddLine("Touche « Acheter le suivant »", 1, 1, 1)
            T:AddLine("Clic, puis appuie sur la touche voulue (Ctrl, Alt et Maj acceptés). Pour un bouton de souris, garde le curseur ici. Échap annule, clic droit efface.", 0.8, 0.8, 0.8, true)
            T:AddLine("Un appui = un seul achat. Ailleurs que sur la page « Acheter » en session, la touche garde son rôle normal.", 1, 0.7, 0.36, true)
            T:Show()
        end)
        b:HookScript("OnLeave", function() EtchebestCookMasterTip:Hide() end)
        OnRefresh(Paint)
        frame.keyBtn = b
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
    Toggle("Compter le cristal de nexus au dez", "Objets bleus : 0,5 à 1 % de chance seulement, ça gonfle la valeur moyenne",
        function() return DB.deNexus end, function(v) DB.deNexus = v end)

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
    Section("DÉsenchantement")
    KeyRow("Touche « Acheter le suivant »", "Page Acheter, pendant une session : un appui = un seul achat",
        function() return DB.deKey or nil end, function(k) DB.deKey = k or false; Hooks.DezBuyState().Bind() end)

    Toggle("Conseil sur les objets de mes sacs", "Dans l'infobulle : désenchanter, vendre à l'HV ou au PNJ, avec le meilleur choix en vert",
        function() return DB.bagTip ~= false end, function(v) DB.bagTip = v end)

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
    Toggle("Animations", "Survol, achats, scan, tri, onglets et bilan",
        function() return DB.animations ~= false end, function(v) DB.animations = v end)
    Toggle("Rangs de S à E", "ROI d'une recette ou marge d'une annonce : S dès 120 %, A 100 %, B 70 %, C 50 %, D 0 %, E = perte",
        function() return DB.ranks ~= false end, function(v) DB.ranks = v end)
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
    { key = "market", title = "HV ACTUEL",   r = 13,  w = 76 },
    { key = "rec",    title = "CONSEILLÉ",   r = 102, w = 76 },
    { key = "be",     title = "SEUIL",       r = 191, w = 76 },
    { key = "unit",   title = "COÛT/UNITÉ",  r = 280, w = 76 },
    { key = "total",  title = "COÛT TOTAL",  r = 369, w = 76 },
    { key = "units",  title = "UNITÉS",      r = 458, w = 55 },
}
local J_NAME_R = 526

local function BuildJournal()
    local jv = CreateFrame("Frame", nil, frame)
    jv:SetPoint("TOPLEFT", 21, -104)
    jv:SetPoint("BOTTOMRIGHT", -21, 21)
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
        EtchebestCookMasterTip:SetOwner(self, "ANCHOR_BOTTOM")
        EtchebestCookMasterTip:AddLine("Achat non détecté ?", 1, 1, 1)
        EtchebestCookMasterTip:AddLine("Enregistre ce qu'il te manque pour ta liste de courses, valorisé au prix HV actuel.", 0.8, 0.8, 0.8, true)
        EtchebestCookMasterTip:Show()
    end)
    b1:HookScript("OnLeave", function() EtchebestCookMasterTip:Hide() end)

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

    local bclr = FlatButton(jv, 130, 24, "Effacer les crafts")
    bclr:SetPoint("TOPRIGHT", -13, 0)
    bclr:SetScript("OnClick", function()
        if not IsShiftKeyDown() then Chat("maintiens Maj en cliquant pour effacer les crafts et les achats de composants."); return end
        DB.journal = {}; J(); Chat("crafts et achats de composants effacés."); Refresh()
    end)

    local hint = Label(jv, 10, C.muted, "LEFT")
    hint:SetPoint("TOPLEFT", 0, -37)
    hint:SetPoint("RIGHT", jv, "RIGHT", -12, 0)
    hint:SetWordWrap(false)
    hint:SetText("Achats HV et crafts détectés automatiquement · prix conseillé = seuil de rentabilité (commission incluse) + marge · Maj + clic droit sur un produit : le retirer")

    local jhead = CreateFrame("Frame", nil, jv)
    jhead:SetPoint("TOPLEFT", 0, -67)
    jhead:SetPoint("TOPRIGHT", -13, -67)
    jhead:SetHeight(20)
    local hline = jhead:CreateTexture(nil, "ARTWORK")
    hline:SetColorTexture(unpack(C.border)); Tint(hline, "border")
    hline:SetPoint("BOTTOMLEFT"); hline:SetPoint("BOTTOMRIGHT"); hline:SetHeight(1)
    if Hooks.fx then hline:Hide(); Hooks.FxPanel(jv, 0, -62, -13, -8) end
    local hname = Label(jhead, 10, C.chalk, "LEFT")
    hname:SetPoint("LEFT", 13, 0); hname:SetText("PRODUIT FABRIQUÉ")
    for _, c in ipairs(JC) do
        local fs = Label(jhead, 10, C.chalk, "RIGHT")
        fs:SetPoint("RIGHT", jhead, "RIGHT", -c.r, 0)
        fs:SetWidth(c.w)
        fs:SetText(c.title)
    end

    local sf = CreateFrame("ScrollFrame", nil, jv)
    sf:SetPoint("TOPLEFT", 0, -93)
    sf:SetPoint("BOTTOMRIGHT", -13, 0)
    local content = CreateFrame("Frame", nil, sf)
    content:SetSize(700, 10)
    sf:SetScrollChild(content)
    sf:SetScript("OnSizeChanged", function(_, w) content:SetWidth(math.max(1, w)) end)
    frame.jSF, frame.jContent = sf, content

    local JROW = 26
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
        r.name = Label(r, 13, C.text, "LEFT")
        r.name:SetWordWrap(false)
        r.f = {}
        for _, c in ipairs(JC) do
            local fs = Label(r, 13, C.text, "RIGHT")
            SetFontSafe(fs, 13, "", "num")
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
        r:SetScript("OnLeave", function(self) AnimTo(self, 0); EtchebestCookMasterTip:Hide() end)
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
        r.name:SetPoint("LEFT", r, "LEFT", 13, 0)
        if kind == "prod" then
            r.name:SetPoint("RIGHT", r, "RIGHT", -J_NAME_R, 0)
            for _, fs in pairs(r.f) do fs:Show() end
        else
            r.name:SetPoint("RIGHT", r, "RIGHT", -8, 0)
            for _, fs in pairs(r.f) do fs:Hide() end
        end
    end

    local function ProdTip(self, id, p, a)
        EtchebestCookMasterTip:SetOwner(self, "ANCHOR_RIGHT")
        EtchebestCookMasterTip:AddLine(ItemName(id), 1, 1, 1)
        EtchebestCookMasterTip:AddDoubleLine("Crafts enregistrés", tostring(p.crafts), 0.7, 0.7, 0.7, 1, 1, 1)
        EtchebestCookMasterTip:AddDoubleLine("Unités produites (estim.)", string.format("%.1f", p.units), 0.7, 0.7, 0.7, 1, 1, 1)
        EtchebestCookMasterTip:AddDoubleLine("Coût total des composants", Money(p.cost), 0.7, 0.7, 0.7, 1, 1, 1)
        if (p.est or 0) > 0 then
            EtchebestCookMasterTip:AddDoubleLine("dont valorisé au prix actuel", Money(p.est), 0.7, 0.7, 0.7, 1, 0.8, 0.3)
            EtchebestCookMasterTip:AddLine("Cette part n'avait pas été achetée via le journal : elle est estimée au prix du marché.", 0.8, 0.6, 0.3, true)
        end
        EtchebestCookMasterTip:AddLine(" ")
        EtchebestCookMasterTip:AddDoubleLine("Coût réel par unité", Money(a.unit), 0.7, 0.7, 0.7, 1, 1, 1)
        EtchebestCookMasterTip:AddDoubleLine("Seuil de rentabilité", Money(a.be), 0.7, 0.7, 0.7, 1, 1, 1)
        EtchebestCookMasterTip:AddDoubleLine("Conseillé (+" .. (DB.logMargin or 10) .. " %)", Money(a.rec), 0.7, 0.7, 0.7, AR())
        EtchebestCookMasterTip:AddLine("Le seuil tient compte de la commission de l'HV (" .. (DB.ahCut or 5) .. " %). En dessous, tu perds de l'argent.", 0.6, 0.7, 0.85, true)
        EtchebestCookMasterTip:Show()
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
        for _, c in ipairs(j.crafts) do hist[#hist + 1] = { t = c.t2 or c.t, kind = "craft", d = c } end
        table.sort(hist, function(a, b) return a.t > b.t end)

        local lines = {}
        lines[#lines + 1] = { kind = "title", text = "PRODUITS (coût réel et prix conseillé)", rgb = { 1.00, 0.78, 0.30 }, hex = "ffc84d" }
        if #prods == 0 then
            lines[#lines + 1] = { kind = "note", text = "Aucun craft enregistré. Achète tes composants à l'HV puis fabrique : le journal calcule le coût réel tout seul." }
        end
        for _, pr in ipairs(prods) do lines[#lines + 1] = { kind = "prod", id = pr.id, p = pr.p } end
        lines[#lines + 1] = { kind = "title", text = "DERNIERS CRAFTS", rgb = { 0.45, 0.78, 1.00 }, hex = "73c8ff" }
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
    else b:SetSize(96, 20); b:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -21, -137) end
    if b:IsShown() and not fits then st:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -129, -142)
    else st:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -21, -142) end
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
-- Reflet qui traverse un cadre de gauche à droite
Hooks.Shine = function(host, key, w, h, delay, dur, a)
    local t = host.shine
    if not t then
        t = host:CreateTexture(nil, "OVERLAY"); host.shine = t
        t:SetTexture(MEDIA .. "sl_halo.tga"); t:SetTexCoord(0, 1, 0.49, 0.51)
    end
    t:SetSize(150, h); PaintTex(t, 1, 1, 1, a or 0.26); t:Hide()
    Hooks.Anim(key, dur or 0.9, function(_, k)
        t:Show(); t:ClearAllPoints(); t:SetPoint("LEFT", host, "LEFT", -150 + (w + 150) * k, 0)
    end, function() t:Hide() end, delay or 0)
end
-- Contour d'accent qui bat deux fois puis s'éteint
Hooks.Pulse = function(host, key, delay)
    local e = host.edges
    if not e then
        e = {}; host.edges = e
        for i, v in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
            local t = host:CreateTexture(nil, "OVERLAY"); t:SetTexture(FLAT); t:SetPoint(v[1]); t:SetPoint(v[2])
            if i < 3 then t:SetHeight(2) else t:SetWidth(2) end
            e[i] = t
        end
    end
    local function Set(a) for _, t in ipairs(e) do PaintTex(t, C.accent[1], C.accent[2], C.accent[3], a) end end
    Set(0)
    Hooks.Anim(key, 2.2, function(_, k) Set((1 - k) * (0.5 + 0.5 * math.cos(k * 4 * math.pi + math.pi))) end, function() Set(0) end, delay or 0)
end
-- Page qui arrive du côté de l'onglet choisi ; pts : ses deux ancrages de repos
Hooks.SlideIn = function(key, w, pts, dir)
    Hooks.AnimEnd(key)
    Hooks.Anim(key, 0.34, function(q)
        local dx = dir * 18 * (1 - q)
        w:SetPoint("TOPLEFT", pts[1] + dx, pts[2]); w:SetPoint("BOTTOMRIGHT", pts[3] + dx, pts[4])
    end)
end
-- Trait orange unique sous les onglets : il glisse de l'un à l'autre
Hooks.SlideTab = function(key, animate)
    local ln, tb = frame.tabLine, frame.tabs[key]
    if not ln or not tb or not tb.px then return end
    local x0, w0, x1, w1 = ln.x or tb.px, ln.w or tb:GetWidth(), tb.px, tb:GetWidth()
    Hooks.Anim("tabline", animate and 0.34 or 0.001, function(q)
        ln.x, ln.w = x0 + (x1 - x0) * q, w0 + (w1 - w0) * q
        ln:ClearAllPoints(); ln:SetPoint("TOPLEFT", ln.x, -89); ln:SetWidth(math.max(1, ln.w))
    end)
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
        SetFontSafe(eb, 11)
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
        SetFontSafe(f.eb, 11)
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
            -- cristal de nexus (1 % au mieux) : trop rare, on ne compte que l'éclat, sauf option (quantité 0 = affiché, pas compté)
            if r[4] and not DB.deNexus then return { { r[3], 1, (1 - r[4]) * 100 }, { 20725, 0, r[4] * 100 } } end
            if r[4] then return { { r[3], 1 - r[4], (1 - r[4]) * 100 }, { 20725, r[4], r[4] * 100 } } end
            return { { r[3], 1, 100 } }
        elseif q == 4 then
            local r = Find(EPIC, lvl)
            return r and { { r[3], r[4], 100 } }
        end
    end

    -----------------------------------------------------------------
    -- Récupérateur arcanique : objet de camp qui améliore le dez des verts pendant 15 minutes
    -----------------------------------------------------------------
    local SV = { ITEM = 279985, SPELL = 1307223, AURA = 1283701, LAST = 900 }
    Hooks.Salvager = SV
    local function Plain(v) return v ~= nil and not (issecretvalue and issecretvalue(v)) end
    function SV.Name()
        local n = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(SV.SPELL)
        return n or C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(SV.ITEM) or "Récupérateur arcanique"
    end
    function SV.Auras(fn)   -- fn(nom, id) sur chaque amélioration du joueur ; s'arrête si fn renvoie vrai
        if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return end
        for i = 1, 60 do
            local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
            if not ok or not a then return end
            if Plain(a.name) and Plain(a.spellId) and fn(a.name, a.spellId) then return true end
        end
    end
    function SV.Scan()
        -- l'amélioration ne porte pas le nom de l'objet : « Désenchantement amplifié »
        local n1 = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(SV.AURA) or "Désenchantement amplifié"
        SV.on = SV.Auras(function(name, id) return id == SV.AURA or name == n1 end) or false
        return SV.on
    end
    function SV.Count() return C_Item and C_Item.GetItemCount and C_Item.GetItemCount(SV.ITEM) or 0 end
    function SV.Wait()   -- secondes avant de pouvoir le poser (tous les objets de camp partagent la recharge)
        local get = C_Container and C_Container.GetItemCooldown or C_Item and C_Item.GetItemCooldown or GetItemCooldown
        if not get then return 0 end
        local ok, a, d = pcall(get, SV.ITEM)
        if not ok or not Plain(a) or not Plain(d) or type(a) ~= "number" or type(d) ~= "number" or d <= 2 then return 0 end
        return math.max(0, a + d - GetTime())
    end
    function SV.Left()   -- secondes restantes, seulement si c'est moi qui l'ai posé
        local l = DB.salvT and SV.LAST - (time() - DB.salvT) or 0
        return l > 0 and l <= SV.LAST and l or nil
    end
    function SV.Clock(l) return string.format("%d:%02d", math.floor(l / 60), math.floor(l % 60)) end
    -- Rythme réel : secondes entre deux débuts de dez à la suite, moyenne glissante (les pauses ne comptent pas)
    function SV.Beat()
        local now = GetTime()
        local gap = SV.beat and now - SV.beat or 0
        if gap >= 1.5 then
            SV.beat = now
            if gap <= 12 then DB.dezPace = (DB.dezPace or 5) * 0.7 + gap * 0.3 end
        elseif not SV.beat then SV.beat = now end
    end
    function SV.Room(sec) return math.floor(sec / math.max(1.5, DB.dezPace or 5)) end   -- nombre de dez possibles en sec secondes
    function SV.Greens()   -- verts des sacs qui peuvent profiter du bonus
        local n = 0
        for _, e in ipairs(state.deAll or {}) do if e.q == 2 and e.verdict ~= "set" and e.verdict ~= "rank" then n = n + 1 end end
        return n
    end
    -- Texte et couleur de l'état ; 3e valeur : prêt à poser. nil s'il n'y a rien à dire
    function SV.Status()
        local left = SV.Left()
        if SV.on then return "BONUS actif" .. (left and "  ·  encore " .. SV.Clock(left) .. "  ·  environ " .. SV.Room(left) .. " dez" or ""), { 0.55, 0.72, 1 } end
        if left then return "Posé  ·  " .. SV.Clock(left) .. "  ·  bonus non reçu, rapproche-toi", { 1, 0.7, 0.36 } end
        if SV.Count() <= 0 then return end
        local w = SV.Wait()
        if w > 0 then return "Prêt dans " .. (w >= 60 and math.ceil(w / 60) .. " min" or math.ceil(w) .. " s"), { 0.56, 0.575, 0.61 } end
        if IsOutdoors and not IsOutdoors() then return "Disponible (dehors, près d'un feu)", { 0.29, 0.87, 0.5 } end
        return "Disponible (près d'un feu)", { 0.29, 0.87, 0.5 }, true
    end
    -- Moyenne des quantités reçues par rapport à la normale, avec ou sans le Récupérateur
    function SV.Stats(with)
        local n, sum = 0, 0
        for _, b in ipairs(DB.deBuys) do if b.xr and (b.bon and true or false) == with then n = n + 1; sum = sum + b.xr end end
        return n, n > 0 and (sum / n - 1) * 100 or 0
    end
    -- Avant la 7.23, l'amélioration n'était pas reconnue : les dez faits pendant les 15 minutes de la dernière pose sont reclassés « avec »
    function SV.Mend()
        if DB.salvMend then return end
        DB.salvMend = true
        local t, n = DB.salvT, 0
        for _, b in ipairs(t and DB.deBuys or {}) do
            if b.xr and not b.bon and b.dt and b.dt >= t and b.dt <= t + SV.LAST then b.bon = true; n = n + 1 end
        end
        if n > 0 then Log("Récupérateur arcanique : " .. n .. " dez reclassés avec le bonus") end
    end
    function SV.Poll()   -- prévient dans le chat quand la recharge se termine
        local ready = SV.Count() > 0 and SV.Wait() == 0 and not SV.Left()
        if ready and SV.was == false and Hooks.IsEnchanter() then Chat(SV.Name() .. " est de nouveau disponible : pose-le près d'un feu de camp avant de dez tes verts.") end
        SV.was = ready and true or false
        if SV.Left() or SV.on then SV.Scan() end
        Hooks.DezSoon()
        C_Timer.After(15, SV.Poll)
    end
    local sve = CreateFrame("Frame")
    for _, n in ipairs({ "UNIT_AURA", "UNIT_SPELLCAST_SUCCEEDED" }) do
        if sve.RegisterUnitEvent then pcall(sve.RegisterUnitEvent, sve, n, "player") else pcall(sve.RegisterEvent, sve, n) end
    end
    pcall(sve.RegisterEvent, sve, "PLAYER_ENTERING_WORLD")
    sve:SetScript("OnEvent", function(_, event, unit, _, spell)
        if event == "PLAYER_ENTERING_WORLD" then
            C_Timer.After(3, function() SV.Mend(); SV.Scan(); if not SV.poll then SV.poll = true; SV.Poll() end end)
        elseif unit ~= "player" then return
        elseif event == "UNIT_AURA" then
            if SV.soon then return end
            SV.soon = true
            C_Timer.After(0.3, function()
                SV.soon = false
                local was = SV.on
                if SV.Scan() ~= (was or false) then Log("Récupérateur arcanique : bonus " .. (SV.on and "actif" or "terminé")); Hooks.DezSoon() end
            end)
        elseif Plain(spell) and spell == SV.SPELL then
            DB.salvT = time()
            Log("Récupérateur arcanique posé")
            Hooks.DezSoon()
        end
    end)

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
                            if SV.on and q == 2 and lots then for k = 1, 2 do lots[k][2] = lots[k][2] + 0.5 * lots[k][3] / 100 end end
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
        { "gain", "GAIN SI DEZ", 158, 76 }, { "vendor", "PNJ", 247, 76 }, { "rate", "VENTES/J", 336, 50 }, { "ah", "HV NET", 399, 76 }, { "de", "DÉSENCH.", 488, 76 },
    }
    local NAME_R, ROWH = 577, 34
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
    -- Valeur au dez d'un objet fabriqué : nil = pas désenchantable, false = prix des compos inconnu ; puis niveau d'enchantement demandé et niveau actuel
    Hooks.DezVal = function(id)
        local _, link, q, lvl = C_Item.GetItemInfo(id)
        local _, _, _, _, _, class = C_Item.GetItemInfoInstant(id)
        if not (q and lvl) or q < 2 or q > 4 or (class ~= 2 and class ~= 4) or NODE[id] then return end
        local no, need = TipCheck(nil, nil, link)
        if no or not Outcomes(class == 2, q, lvl) then return end
        AS.vals = {}   -- prix des compos du moment
        return DeValue(class == 2, q, lvl) or false, need, (EnchantRank())
    end
    -- Prix le plus haut accepté pour respecter la marge et le maximum par objet
    local function PriceLimit(de)
        return math.min(de / (1 + (DB.deMargin or 20) / 100), (DB.deMaxPrice or 5) * 10000)
    end
    local function KeyID(k) return (k.itemID or 0) .. ":" .. (k.itemLevel or 0) .. ":" .. (k.itemSuffix or 0) end
    local tick, aev = CreateFrame("Frame"), CreateFrame("Frame")
    -- Qualités cochées ; et parmi elles, celles que le scan en mémoire ne contient pas encore
    AS.have = {}
    local QN = { [2] = { "vert", "Uncommon" }, [3] = { "bleu", "Rare" }, [4] = { "violet", "Epic" } }
    -- Attente du scan automatique : 5 s pour les bleus, 15 s dès que les verts sont cochés (bien plus d'annonces à lire)
    -- Qualité à chercher ? Si des compos sont choisies, ce sont elles qui décident ; sinon, les cases Vert / Bleu / Violet
    function AS.Q(q)
        local pl = AS.Plan()
        if pl then return pl.q[q] or false end
        return DB["deQ" .. q] and true or false
    end
    function AS.QClick(key)
        if dv.view == "buy" and AS.Any() then
            Chat("tes compos choisissent déjà la couleur. Pour revenir aux couleurs : « Compos », puis « Tout afficher ».")
        else DB[key] = not DB[key] end
        AS.Changed()
    end
    function AS.Gap() return AS.Q(3) and not AS.Q(2) and 5 or 15 end
    function AS.MaxAuto() return 1200 / AS.Gap() end   -- environ 20 minutes d'attente cumulée
    function AS.On() local t = {}; for q = 2, 4 do if AS.Q(q) then t[#t + 1] = q end end return t end
    function AS.Missing() local t = {}; for q = 2, 4 do if AS.Q(q) and not AS.have[q] then t[#t + 1] = q end end return t end
    function AS.Names(t, sep) local o = {}; for _, q in ipairs(t) do o[#o + 1] = QN[q][1] .. "s" end return table.concat(o, sep or " et ") end
    -- Filtre par niveau d'objet : renvoie mini, maxi (nil, nil sans filtre) ; bornes acceptées dans les deux sens
    function AS.Lvl()
        local a, b = DB.deLvlMin, DB.deLvlMax
        if not a and not b then return end
        a, b = a or 0, b or 999
        return math.min(a, b), math.max(a, b)
    end
    -- Tableau « niveau → compos » : niveau mini, maxi, poussière, essence, autre essence, éclat.
    -- DB.deSel[ligne] = true (toute la tranche) ou { [compo] = true } (seulement ces compos, à ces niveaux)
    AS.ROWS = {
        { 1, 15, 10940, 10938 }, { 16, 20, 10940, 10939, nil, 10978 }, { 21, 25, 10940, 10939, 10998, 10978 }, { 26, 30, 11083, 10939, 11082, 11084 },
        { 31, 35, 11083, 11134, nil, 11138 }, { 36, 40, 11137, 11135, nil, 11139 }, { 41, 45, 11137, 11174, nil, 11177 }, { 46, 50, 11176, 11175, nil, 11178 },
        { 51, 55, 11176, 16202, nil, 14343 }, { 56, 999, 16204, 16203, nil, 14344 }, { 56, 999, nil, nil, nil, 20725 },   -- la dernière : violets seulement
    }
    function AS.Sel()
        if type(DB.deSel) ~= "table" then
            DB.deSel = {}
            for id in pairs(type(DB.deMats) == "table" and DB.deMats or {}) do   -- choix faits avec l'ancien menu
                for k, r in ipairs(AS.ROWS) do for c = 3, 6 do
                    if r[c] == id then DB.deSel[k] = DB.deSel[k] or {}; DB.deSel[k][id] = true end
                end end
            end
            DB.deMats = nil
        end
        return DB.deSel
    end
    function AS.Any() return next(AS.Sel()) ~= nil end
    function AS.Row(q, lvl)
        if q == 4 and lvl >= 56 then return 11 end
        for k = 1, 10 do if lvl <= AS.ROWS[k][2] then return k end end
    end
    function AS.RowText(k, short)
        if k == 11 then return "Violets" end
        local r = AS.ROWS[k]
        local a = k == 1 and 5 or r[1]
        return r[2] >= 999 and a .. (short and "+" or " et +") or a .. (short and "-" or " à ") .. r[2]
    end
    function AS.Main(lots)
        local id, best
        for _, l in ipairs(lots or {}) do if not best or l[3] > best then id, best = l[1], l[3] end end
        return id
    end
    -- D'où vient la compo id dans la tranche k : { { qualité, arme ou pas }, ... } ; rare = jamais la plus probable, environ une fois sur cinq
    function AS.From(k, id)
        AS.from = AS.from or {}
        local key = k .. ":" .. id
        if not AS.from[key] then
            local top, low = {}, {}
            local a, b = AS.ROWS[k][1], math.min(75, AS.ROWS[k][2])
            for q = 2, 4 do for w = 0, 1 do
                local m, l
                for lvl = a, b do
                    if AS.Row(q, lvl) == k then
                        local lots = Outcomes(w == 1, q, lvl)
                        if AS.Main(lots) == id then m = true end
                        for _, x in ipairs(lots or {}) do if x[1] == id and x[3] >= 10 then l = true end end
                    end
                end
                if m then top[#top + 1] = { q, w == 1 } end
                if l then low[#low + 1] = { q, w == 1 } end
            end end
            AS.from[key] = { set = #top > 0 and top or low, rare = #top == 0 }
        end
        return AS.from[key]
    end
    -- Cet objet fait-il partie des cases choisies ?
    function AS.Hit(q, lvl, lots)
        local k = AS.Row(q, lvl)
        local c = k and AS.Sel()[k]
        if not c then return false end
        if c == true then return true end
        if c[AS.Main(lots) or 0] then return true end
        for _, l in ipairs(lots) do if c[l[1]] and l[3] >= 10 and AS.From(k, l[1]).rare then return true end end
        return false
    end
    function AS.MatKey()
        local t = {}
        for k, c in pairs(AS.Sel()) do
            if c == true then t[#t + 1] = tostring(k) else for id in pairs(c) do t[#t + 1] = k .. ":" .. id end end
        end
        table.sort(t); return table.concat(t, ",")
    end
    -- Ce qu'il faut demander à l'HV pour les cases choisies (et les cases « Niveau ») : qualités, armes / armures, tranches de niveaux. nil = rien de choisi
    function AS.Plan()
        if not AS.Any() then return end
        local key = AS.MatKey() .. "|" .. tostring(DB.deLvlMin) .. "|" .. tostring(DB.deLvlMax)
        if AS.plan and AS.plan.key == key then return AS.plan end
        local pl = { key = key, q = {}, segs = {} }
        for lvl = 1, 75 do
            local on
            for q = 2, 4 do for w = 0, 1 do
                local lots = AS.InLvl(lvl) and Outcomes(w == 1, q, lvl)
                if lots and AS.Hit(q, lvl, lots) then
                    on, pl.q[q] = true, true
                    if w == 1 then pl.w = true else pl.a = true end
                end
            end end
            if on then
                local hi, last = lvl == 75 and 999 or lvl, pl.segs[#pl.segs]
                if last and lvl - last[2] <= 3 then last[2] = hi   -- tranches proches : une seule recherche
                else pl.segs[#pl.segs + 1] = { lvl, hi } end
            end
        end
        AS.plan = pl
        return pl
    end
    -- Tranches de niveaux à lire (nil = toutes)
    function AS.Segs()
        local pl = AS.Plan()
        if pl then return pl.segs end
        local a, b = AS.Lvl()
        return a and { { a, b } } or nil
    end
    -- Armes ou armures seulement, quand le choix ne vient que des unes ou des autres (nil = les deux)
    function AS.Kind()
        local pl = AS.Plan()
        return pl and (pl.w and not pl.a and "w" or pl.a and not pl.w and "a") or nil
    end
    function AS.What()   -- ce que contient le scan en mémoire, nil = tout
        local t
        for _, r in ipairs(AS.segs or {}) do t = (t and t .. " ; " or "") .. AS.RngText(r) end
        local k = AS.kind and (AS.kind == "w" and "armes" or "armures")
        return t and k and k .. ", " .. t or t or k
    end
    -- Le scan en mémoire couvre-t-il les niveaux demandés ? (AS.segs : tranches lues, nil = toutes)
    function AS.Covers()
        if AS.kind and AS.Kind() ~= AS.kind then return false end
        if not AS.segs then return true end
        local want = AS.Segs()
        if not want then return false end
        for _, r in ipairs(want) do
            local ok
            for _, h in ipairs(AS.segs) do if r[1] >= h[1] and r[2] <= h[2] then ok = true end end
            if not ok then return false end
        end
        return true
    end
    function AS.RngText(r) return r[1] <= 0 and "jusqu'au niveau " .. r[2] or r[2] >= 999 and "niveau " .. r[1] .. " et plus" or r[1] == r[2] and "niveau " .. r[1] or "niveaux " .. r[1] .. " à " .. r[2] end
    -- L'HV filtre sur le niveau demandé pour porter l'objet, en général 5 de moins que le niveau d'objet : 1 niveau de marge de chaque côté
    function AS.Req(r)
        if not r then return end
        local lo, hi = math.min(50, r[1] - 6), math.max(1, r[2] - 4)
        return lo > 0 and lo or nil, hi < 60 and hi or nil
    end
    function AS.InLvl(l) local a, b = AS.Lvl(); return not a or l >= a and l <= b end
    function AS.LvlText()
        local a, b = AS.Lvl()
        return not a and "" or a == b and "de niveau " .. a or b == 999 and "à partir du niveau " .. a or a == 0 and "jusqu'au niveau " .. b or "de niveau " .. a .. " à " .. b
    end
    function AS.LvlTip(owner)
        local T = EtchebestCookMasterTip
        T:SetOwner(owner, "ANCHOR_BOTTOMRIGHT"); T:AddLine("Chercher par niveau d'objet", 1, 1, 1)
        T:AddLine("N'affiche que les annonces entre ces deux niveaux, et le prochain scan ne lit que ces niveaux, donc il est plus rapide. Une case vide = pas de limite.", 0.8, 0.8, 0.8, true)
        T:AddLine("C'est le niveau de l'objet, pas celui demandé pour le porter : c'est lui qui décide des compos.", 1, 0.7, 0.36, true)
        T:AddLine(" ")
        T:AddDoubleLine("Niveau", "Poussière des verts", 0.56, 0.58, 0.61, 0.56, 0.58, 0.61)
        for _, r in ipairs(DUST) do
            local on = DB.deLvlMin or DB.deLvlMax
            local a, b = AS.Lvl()
            local hit = on and r[1] <= b and r[2] >= a
            T:AddDoubleLine(r[2] == 99 and r[1] .. " et plus" or r[1] .. " à " .. r[2], ItemName(r[3]), hit and 1 or 0.8, hit and 0.7 or 0.8, hit and 0.36 or 0.8, 1, 1, 1)
        end
        T:Show()
    end
    function AS.Busy() return AS.state == "mats" or AS.state == "browse" or AS.state == "filter" end   -- lecture de l'HV ; pendant la vérification, on peut déjà acheter
    local function Scanning() return AS.state == "mats" or AS.state == "browse" or AS.state == "filter" or AS.state == "search" end

    -- Applique les réglages au scan gardé en mémoire : lignes à afficher + objets encore à vérifier
    local function BuildRows()
        AS.vals = {}
        local rows, todo, rank, count = {}, {}, EnchantRank(), 0
        local all, cnt = not AS.Any(), {}
        local qOn = { [2] = AS.Q(2), [3] = AS.Q(3), [4] = AS.Q(4) }
        local function Keep(v, n, q, lvl)   -- compte l'annonce dans sa tranche, et dit si elle est à garder
            local k = AS.Row(q, lvl)
            if k then cnt[k] = (cnt[k] or 0) + n end
            return all or AS.Hit(q, lvl, v.lots)
        end
        for _, s in ipairs(AS.snap) do
            local v = (qOn[s.q] or not all) and not DB.deIgnore[s.id] and AS.InLvl(s.lvl) and DeValue(s.weapon, s.q, s.lvl)
            if v and s.min <= PriceLimit(v.de) then
                local lots = AS.lots[s.kid]
                if not lots then if Keep(v, 1, s.q, s.lvl) then s.est = v.de - s.min; todo[#todo + 1] = s end
                else
                    local same = {}
                    for _, l in ipairs(lots) do
                        local lv = l.lvl and l.lvl ~= s.lvl and DeValue(s.weapon, s.q, l.lvl) or v
                        if not AS.gone[l.auc] and not l.no and AS.InLvl(l.lvl or s.lvl) and l.price <= PriceLimit(lv.de) and not (l.need and rank and rank < l.need) and Keep(lv, 1, s.q, l.lvl or s.lvl) then
                            count = count + 1
                            local key = l.price .. ":" .. (l.lvl or 0) .. ":" .. l.name
                            local g = same[key]
                            if g then g.count = g.count + 1
                            else
                                g = { auc = l.auc, s = s, id = s.id, link = l.link, q = s.q, lvl = l.lvl or s.lvl, icon = s.icon,
                                    name = l.name, lots = lv.lots, guess = lv.guess, de = lv.de, ah = l.price, ahOK = true, vendor = l.vendor,
                                    gain = lv.de - l.price, rate = l.price > 0 and (lv.de - l.price) / l.price * 100 or 0, verdict = "buy", count = 1 }
                                same[key] = g; rows[#rows + 1] = g
                            end
                        end
                    end
                end
            end
        end
        table.sort(todo, function(a, b) return a.est > b.est end)
        AS.rows, AS.queue, AS.todo, AS.count, AS.cnt = rows, todo, #todo, count, cnt
    end
    -- Avancement du scan, de 0 à 1. L'HV ne dit pas combien d'objets il va envoyer : on se cale sur le scan précédent
    function AS.Key() return (AS.want and AS.want[2] and "2" or "") .. (AS.want and AS.want[3] and "3" or "") .. (AS.want and AS.want[4] and "4" or "") .. (AS.segs and ":" .. (AS.What() or "") or "") .. (AS.kind or "") end
    function AS.Frac()
        local n, st = AS.total or 0, AS.state
        if st == "mats" then return 0.01 end
        if st == "browse" then
            local est = DB.deScanN[AS.Key()]
            local k = est and est > 0 and math.min(0.98, n / est) or 1 - math.exp(-n / 12000)
            return 0.02 + 0.80 * k, est and est > 0 and k < 0.98
        end
        if st == "filter" then return 0.84 end
        if st == "search" then return 0.86 + 0.14 * math.min(1, (AS.idx or 0) / math.max(1, #(AS.keys or {}))) end
        return 1
    end
    -- « 42 % · encore 1 min 20 environ » (durée seulement quand le total est connu)
    function AS.Prog()
        local k, known = AS.Frac()
        local t = math.floor(k * 100) .. " %"
        local el = GetTime() - (AS.b0 or GetTime())
        if known and el > 5 and k > 0.06 then
            local left = el * (0.82 - k) / (k - 0.02)
            left = math.max(5, math.ceil(left / 5) * 5)
            t = t .. " · encore " .. (left >= 60 and string.format("%d min %02d", math.floor(left / 60), left % 60) or left .. " s") .. " environ"
        end
        return t
    end
    function AS.Bar()
        local b = dv and dv.prog
        if not b then return end
        local on = Scanning() and dv.view == "buy"
        b:SetShown(on and true or false)
        if not on then AS.shown = nil; return end
        local k = AS.Frac()
        AS.shown = AS.shown and k >= AS.shown and AS.shown + (k - AS.shown) * 0.12 or k   -- avance en douceur
        b.fill:SetWidth(math.max(1, AS.shown * math.max(1, b:GetWidth() or 1)))
    end
    local function ScanStop(state, msg)
        AS.state, AS.pending, AS.waiting = state or "idle", nil, nil
        AS.autoAt = GetTime() + (msg and 60 or AS.Gap())   -- scan automatique : pause plus longue après un souci ou une autre recherche
        AS.Bar()
        tick:SetScript("OnUpdate", nil)
        if msg then Chat(msg) end
        RefreshDez()
    end
    local function Ask(name, ...) AS.pending, AS.waiting, AS.deadline = { name = name, ... }, nil, GetTime() + 30 end

    -- Réglages dont dépend la liste : s'ils changent pendant une vérification, il faut la compléter ensuite
    local function Sig() return table.concat({ tostring(DB.deMargin), tostring(DB.deMaxPrice), tostring(DB.deQ2), tostring(DB.deQ3), tostring(DB.deQ4), tostring(DB.source), tostring(DB.deLvlMin), tostring(DB.deLvlMax), AS.MatKey() }, "|") end
    function AS.TimeLog()   -- durée de chaque étape du dernier scan
        if not (AS.t0 and AS.tB and AS.tF) then return end
        local b0 = AS.b0 or AS.t0
        Log(string.format("durée du scan : %.1f s (prix des compos %.1f s, %d pages en %.1f s%s, tri et fiches %.1f s, vérification %.1f s ; %d objets repris du scan d'avant)",
            GetTime() - AS.t0, math.max(0, b0 - AS.t0), AS.pages or 0, AS.tB - b0, AS.cut and ", arrêt au bon prix" or AS.top and (AS.pages or 0) > 1 and (AS.down or 0) > (AS.up or 0) * 0.05 and ", HV non triée par prix" or "",
            AS.tF - AS.tB, GetTime() - AS.tF, AS.reused or 0))
        AS.t0 = nil
    end
    local Verify
    local function NextKey()
        AS.idx = AS.idx + 1
        AS.cur = AS.keys[AS.idx]
        if not AS.cur then
            BuildRows()
            local fail = 0
            for _, q in ipairs(AS.queue) do if q.tries == 1 then fail = fail + 1 end end
            local changed = AS.sig ~= Sig()
            Log(string.format("vérification : %d objets, %d sans réponse, %d annonces rentables, %d restants (marge %s %%%s)", #AS.keys, fail, AS.count, AS.todo,
                tostring(DB.deMargin), changed and ", réglages changés entre-temps" or ""))
            AS.TimeLog()
            ScanStop("done")
            if changed then Verify() elseif fail > 0 then Verify(true) end
            return
        end
        AS.cur.tries = (AS.cur.tries or 0) + 1
        AS.state = "search"
        local sorts = Enum.AuctionHouseSortOrder and { { sortOrder = Enum.AuctionHouseSortOrder.Buyout, reverseSort = false } } or {}
        Ask("SendSearchQuery", AS.cur.key, sorts, true)
        if GetTime() - (AS.drawn or 0) > 0.7 then AS.drawn = GetTime(); RefreshDez() end   -- inutile de tout recalculer à chaque objet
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
            if AS.hov ~= n or not dv or dv.view ~= "buy" or not frame:IsShown() then return end
            for _, r in ipairs(drows) do
                if r:IsShown() and r.entry and r.entry.auc and (r:IsMouseOver() or r.act:IsMouseOver()) then Prep(r.entry); return end
            end
        end)
    end
    -- Vérifie les objets qui passent les réglages et dont on n'a pas encore le détail
    -- (retry : seulement ceux restés sans réponse au premier essai)
    Verify = function(retry)
        if Scanning() or AS.state == "prep" or state.deBuying or not state.deSess or #AS.snap == 0 or not Hooks.AHOpen() then return end
        AS.resumeAt = nil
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
    AS.Changed = Changed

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
                local name, _, q, ilvl, req = C_Item.GetItemInfo(id)
                if not q then
                    local ok, ki = pcall(C_AuctionHouse.GetItemKeyInfo, r.itemKey)
                    q = ok and ki and ki.quality or nil
                end
                if lvl <= 0 then lvl = ilvl or 0 end
                local w = class == 2
                if req and AS.want[q or 0] and ilvl and ilvl > 6 then   -- pour le journal : l'écart habituel de 5 niveaux est-il vrai ici ?
                    local d = ilvl - req
                    if d >= 4 and d <= 6 then D.gapOK = (D.gapOK or 0) + 1 else D.gapKO = (D.gapKO or 0) + 1; D.gapEx = D.gapEx or ("id " .. id .. " niveau " .. ilvl .. " porté au " .. req) end
                end
                if AS.want[q or 0] and lvl > 0 and min > 0 then
                    D[q] = (D[q] or 0) + 1
                    local v = DeValue(w, q, lvl)
                    local near = AS.near[q]
                    if v and v.de > 0 and min > v.de and (not near or min / v.de < near.k) then AS.near[q] = { k = min / v.de, min = min, de = v.de, id = id, lvl = lvl } end
                end
                -- inutile de charger la fiche si le prix dépasse déjà la valeur de toutes les qualités demandées
                local best = 0   -- valeur au dez la plus haute parmi les qualités demandées
                if lvl > 0 then for k in pairs(AS.want) do local v = DeValue(w, k, lvl); if v and v.de > best then best = v.de end end end
                if best > 0 and min > best then D.dear = D.dear + 1
                elseif not q or lvl <= 0 then
                    if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
                    AS.late[#AS.late + 1] = r
                elseif AS.want[q] then
                    local v = DeValue(w, q, lvl)
                    if not v then D.noval = D.noval + 1
                    elseif min > v.de then D.dear = D.dear + 1
                    else
                        local kid, old = KeyID(r.itemKey)
                        AS.snap[#AS.snap + 1] = { key = r.itemKey, kid = kid, id = id, q = q, lvl = lvl, weapon = w, min = min, icon = icon, qty = r.totalQuantity }
                        old = AS.prev and AS.prev[kid]
                        if old and r.totalQuantity and old.min == min and old.qty == r.totalQuantity then AS.lots[kid] = old.lots; AS.reused = AS.reused + 1 end
                    end
                else D.other = D.other + 1 end
            end
        end
        if AS.fi <= #AS.all then return end
        if #AS.late ~= AS.lateN then AS.lateN, AS.lateT = #AS.late, GetTime() end
        if #AS.late > 0 and GetTime() < AS.lateEnd and GetTime() - AS.lateT < 3 then   -- plus aucune fiche n'arrive depuis 3 s : inutile d'attendre
            AS.all, AS.late, AS.fi, AS.lateAt = AS.late, {}, 1, GetTime() + 0.5   -- fiches d'objets en cours de chargement
            return
        end
        local D = AS.diag
        D.late = #AS.late
        AS.tF, AS.prev = GetTime(), nil
        AS.all, AS.late, AS.time = {}, {}, AS.keep or GetTime()
        BuildRows()
        Log(string.format("scan HV : %d objets lus, %d plus chers que leur dez, %d sans valeur connue, %d autres, %d fiches non chargées, %d gardés, %d avec tes réglages (marge %s %%)",
            AS.total or 0, D.dear, D.noval, D.other, D.late, #AS.snap, #AS.queue, tostring(DB.deMargin)))
        Log(string.format("  écart niveau d'objet / niveau requis : %d objets à 5 (±1), %d autres%s", D.gapOK or 0, D.gapKO or 0, D.gapEx and " (ex. " .. D.gapEx .. ")" or ""))
        for q = 2, 4 do
            if AS.want[q] then
                AS.have[q] = true
                local x = AS.near[q]
                Log(string.format("  %ss : %d lus%s", QN[q][1], D[q] or 0, x and string.format(", le plus proche sans être rentable : id %d niveau %d, HV %d, dez %d", x.id, x.lvl, x.min, x.de) or ""))
            end
        end
        for i = 1, math.min(5, #AS.queue) do
            local s = AS.queue[i]
            Log(string.format("  id %d niveau %d qualité %d : HV %d, dez %d", s.id, s.lvl, s.q, s.min, s.min + s.est))
        end
        if not (state.deSess and #AS.queue > 0) then AS.TimeLog() end
        AS.state = "done"
        if D.late > 0 then Chat(D.late .. " objets n'ont pas pu être lus (fiches non chargées). Un second scan les trouvera sans doute.") end
        if state.deSess and #AS.queue > 0 then Verify() else ScanStop("done") end
    end
    local function ReadLots()
        local s, list = AS.cur, {}
        local total = C_AuctionHouse.GetNumItemSearchResults(s.key) or 0
        if total == 0 and AS.state == "search" and s.tries == 1 then return end   -- réponse vide : second essai avant de conclure
        local seen = {}
        for i = 1, total do
            local r = C_AuctionHouse.GetItemSearchResultInfo(s.key, i)
            local price = r and r.buyoutAmount
            if r and r.auctionID and price and price > 0 and (r.quantity or 1) == 1 and not r.containsOwnerItem and not r.containsAccountItem then
                local m = seen[r.itemLink or 0]
                if not m then m = { TipCheck(nil, nil, r.itemLink) }; seen[r.itemLink or 0] = m end
                local no, need = m[1], m[2]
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
        AS.lotT[s.kid] = GetTime()
    end
    Tick = function()
        AS.Bar()
        if AS.state == "filter" then
            if AS.lateAt and GetTime() < AS.lateAt then return end
            Filter()
            return
        end
        if not Scanning() and AS.state ~= "prep" then tick:SetScript("OnUpdate", nil); return end
        if GetTime() > AS.deadline then
            if AS.state == "prep" then Log("vérification sans réponse : " .. AS.cur.kid); ScanStop("done")
            elseif AS.state == "mats" then AS.matK = 5; Log("prix des compos : pas de réponse, prix connus gardés"); AS.Browse()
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
        AS.pending, AS.waiting, AS.deadline = nil, true, GetTime() + (AS.state == "browse" and 30 or AS.state == "mats" and 10 or AS.state == "prep" and 4 or 6)
        AS.own = true
        local ok, err = pcall(C_AuctionHouse[p.name], unpack(p))
        AS.own = false
        if not ok then Log("scan HV : " .. tostring(err)); ScanStop("idle", "scan refusé par le jeu (détail dans /ecm log).") end
    end
    AS.lotT = {}
    -- Prix au-delà duquel aucun objet de la tranche ne peut rapporter : la plus haute valeur au dez possible, sans compter la marge.
    -- Le tri par marge ou par prix max reste donc possible ensuite sans rescanner. nil = inconnu, on lit tout
    function AS.Top(seg)
        local top
        for lvl = math.max(1, seg and seg[1] or 1), math.min(75, seg and seg[2] or 75) do
            for q in pairs(AS.want) do for w = 0, 1 do
                if AS.kind ~= (w == 1 and "a" or "w") then
                    local v = DeValue(w == 1, q, lvl)
                    if v and v.de > (top or 0) then top = v.de end
                end
            end end
        end
        return top
    end
    -- Les pages arrivent du moins cher au plus cher : vrai quand toute la dernière page est trop chère.
    -- "sens" si l'HV trie à l'envers. Si elle ne trie pas du tout, on ne s'arrête jamais avant la fin
    function AS.TooDear(res)
        local a, n, over, prev, lo, hi = AS.seenN or 0, 0, true, AS.lastP, nil, nil
        for i = a + 1, #res do
            local m = res[i].minPrice or 0
            if m > 0 then
                n = n + 1
                if prev and m > prev then AS.up = AS.up + 1 elseif prev and m < prev then AS.down = AS.down + 1 end
                prev, lo, hi = m, math.min(lo or m, m), math.max(hi or m, m)
                if m <= (AS.top or 0) then over = false end
            end
        end
        AS.seenN, AS.lastP = #res, prev
        if AS.pages <= 3 then Log(string.format("  page %d : %d objets, de %d à %d, ordre : %d montées, %d baisses, seuil %s", AS.pages, #res - a, lo or 0, hi or 0, AS.up, AS.down, tostring(AS.top))) end
        if not AS.top then return end
        if a == 0 and not AS.flip and AS.down >= 20 and AS.up <= AS.down * 0.05 then return "sens" end
        return n >= 5 and over and AS.up >= 20 and AS.down <= AS.up * 0.05
    end
    -- add : complète le scan en mémoire avec les seules qualités qui manquent
    -- full : relit tout, sans rien reprendre du scan précédent (Maj + clic)
    local function ScanStart(add, full)
        if not Hooks.AHOpen() then Chat("ouvre l'hôtel des ventes d'abord."); return end
        if not (C_AuctionHouse and C_AuctionHouse.SendBrowseQuery and C_AuctionHouse.PlaceBid) then Chat("cet hôtel des ventes n'est pas pris en charge."); return end
        if state.deBuying or AS.state == "prep" then return end
        add = add and next(AS.have) and true or false
        local list = add and AS.Missing() or AS.On()
        if #list == 0 and AS.Any() then Chat("tes cases « Niveau » et les tranches choisies dans « Compos » ne vont pas ensemble."); return end
        if #list == 0 then Chat("coche au moins une qualité : vert, bleu ou violet."); return end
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
        AS.want = {}
        for _, q in ipairs(list) do AS.want[q] = true end
        AS.keep = add and AS.time or nil   -- l'âge affiché reste celui de la partie la plus ancienne
        AS.resumeAt = nil
        AS.t0, AS.tB, AS.tF, AS.tS, AS.pages, AS.cut, AS.reused, AS.flip = GetTime(), nil, nil, nil, 0, nil, 0, nil
        AS.prev = nil
        if not add then
            if not full then   -- annonces déjà vérifiées il y a moins de 5 minutes : reprises si l'objet n'a pas bougé
                AS.prev = {}
                for _, x in ipairs(AS.snap or {}) do
                    local t = AS.lotT[x.kid]
                    if AS.lots[x.kid] and t and GetTime() - t < 300 then AS.prev[x.kid] = { min = x.min, qty = x.qty, lots = AS.lots[x.kid] } end
                end
            end
            AS.snap, AS.lots, AS.near, AS.have = {}, {}, {}, {}
            AS.kind, AS.segs = AS.Kind(), AS.Segs()   -- seuls ces niveaux sont lus ; une qualité ajoutée ensuite garde les mêmes
        end
        AS.rows, AS.vals, AS.all, AS.late, AS.count = {}, {}, {}, {}, 0
        AS.fi, AS.idx, AS.cur, AS.total, AS.lateAt, AS.todo, AS.queue = 1, 0, nil, 0, nil, 0, {}
        if not add then AS.time = nil end
        AS.si, AS.got = 1, {}
        AS.diag = { dear = 0, noval = 0, other = 0, late = 0 }
        -- 1) les 24 composants, en une seule demande ; 2) toutes les armes et armures
        local keys = {}
        local readMats = full or not Hooks.live or (AS.matK or 0) >= 5 or GetTime() - (AS.matT or 0) > 1500
        AS.matK = readMats and 1 or AS.matK + 1   -- relus au 1er scan, puis tous les 5 scans
        if readMats and DB.source ~= "TSM" and C_AuctionHouse.SearchForItemKeys and C_AuctionHouse.MakeItemKey then
            AS.isMat = {}
            for _, id in ipairs(MATS) do keys[#keys + 1] = C_AuctionHouse.MakeItemKey(id); AS.isMat[id] = true end
        end
        tick:SetScript("OnUpdate", Tick)
        if #keys > 0 then
            AS.state = "mats"
            Ask("SearchForItemKeys", keys, {})
            RefreshDez()
        else AS.Browse() end
    end
    function AS.Browse()
        AS.state = "browse"
        if AS.si == 1 then AS.b0 = GetTime() end
        local f, F = {}, Enum.AuctionHouseFilter
        for q = 2, 4 do
            local id = AS.want[q] and F and F[QN[q][2] .. "Quality"]
            if id then f[#f + 1] = id end
        end
        local seg = AS.segs and AS.segs[AS.si]
        local lo, hi = AS.Req(seg)
        if lo or hi then Log("scan HV limité : " .. AS.RngText(seg) .. ", soit niveau requis " .. (lo or 0) .. " à " .. (hi or "max")) end
        local cls = {}
        if AS.kind ~= "a" then cls[1] = { classID = 2 } end
        if AS.kind ~= "w" then cls[#cls + 1] = { classID = 4 } end
        if AS.Any() and AS.si == 1 then Log("scan HV par compos " .. AS.MatKey() .. " : " .. AS.Names(AS.On()) .. ", " .. (AS.What() or "tout")) end
        local so = Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price
        AS.top, AS.seenN, AS.lastP, AS.up, AS.down = so and AS.Top(seg) or nil, 0, nil, 0, 0
        Ask("SendBrowseQuery", { searchString = "", sorts = so and { { sortOrder = so, reverseSort = DB.deSortRev and true or false } } or {}, minLevel = lo, maxLevel = hi, filters = f, itemClassFilters = cls })
        tick:SetScript("OnUpdate", Tick)
        RefreshDez()
    end

    -- « Acheter le suivant » : un clic ou un appui sur la touche = un seul achat, celui de la première ligne qui tient dans le budget
    function AS.Live()
        return state.deSess and Hooks.AHOpen() and dv and dv.view == "buy" and DB.tab == "de" and (frame:IsShown() or AS.mini) and true or false
    end
    function AS.Next()
        local S = state.deSess
        if not S or AS.Busy() then return end
        local gold = GetMoney()
        for _, e in ipairs(dv and dv.view == "buy" and dv.list or {}) do
            if e.auc and not AS.gone[e.auc] and S.spent + e.ah <= S.budget and gold >= e.ah then return e end
        end
    end
    function AS.Press()
        if not AS.Live() then return end
        AS.pressT = GetTime()
        local e = AS.Next()
        if e then Hooks.DezBuy(e)
        elseif not Scanning() and dv.list and #dv.list > 0 then Chat("plus rien ne tient dans le budget de la session ou dans ton or.") end
    end
    -- La touche n'est prise que pendant une session, sur la page « Acheter », hors combat ; sinon elle garde son rôle normal
    function AS.Bind()
        if InCombatLockdown() then return end   -- interdit par le jeu en combat : refait à la seconde suivante
        local want = DB.deKey and AS.Live() and not AS.capture and DB.deKey or nil
        if AS.bound == want then return end
        if not AS.kb then
            AS.kb = CreateFrame("Button", "EtchebestCookMasterBuyNext", UIParent)
            AS.kb:SetSize(1, 1); AS.kb:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -10, 10)
            AS.kb:RegisterForClicks("LeftButtonUp")
            AS.kb:SetScript("OnClick", AS.Press)
        end
        ClearOverrideBindings(AS.kb)
        if want then SetOverrideBindingClick(AS.kb, true, want, "EtchebestCookMasterBuyNext", "LeftButton") end
        AS.bound = want
    end
    function AS.KeyText(k) return k and (GetBindingText and GetBindingText(k) or k) or nil end
    function AS.NextText()
        local e, k = AS.Next(), AS.KeyText(DB.deKey)
        local b = state.deBuying
        dv.nextB.text:SetText(b and "Achat de " .. b.e.name .. "..." or e and "Acheter : |c" .. Hooks.QHex(e.q) .. e.name .. "|r  " .. Money(e.ah) .. (k and "  |cffadb5c2[" .. k .. "]|r" or "") or "Rien à acheter")
        dv.nextB:SetActive(e and not b and true or false)
        dv.nextB:SetAlpha((e or b) and 1 or 0.5)
    end
    -- Chaque seconde : touche à jour, et prochaine annonce revérifiée d'avance (2 minutes après le dernier achat ou la dernière trouvaille)
    function AS.Ready()
        AS.Bind()
        if not AS.Live() or AS.state ~= "done" or state.deBuying then return end
        local e = AS.Next()
        if not e then AS.nextAuc = nil; return end
        if AS.nextAuc ~= e.auc then AS.nextAuc, AS.nextT = e.auc, GetTime() end
        if GetTime() - math.max(AS.nextT or 0, AS.pressT or 0) > 120 then return end
        for _, r in ipairs(frame:IsShown() and drows or {}) do if r:IsShown() and r.entry and (r:IsMouseOver() or r.act:IsMouseOver()) then return end end   -- la ligne survolée passe d'abord
        Prep(e)
    end

    -- Scan automatique : 15 s (5 s pour les bleus seuls) après la fin d'un scan sans rien de rentable, on relance. L'achat reste toujours un clic.
    -- S'arrête dès qu'une annonce apparaît, reprend quand la liste est vide, et fait une pause après 80 scans pour rien (240 pour les bleus seuls)
    function AS.AutoWhy()   -- nil si l'automatique peut tourner, sinon la raison
        local S = state.deSess
        if not DB.deAuto then return "off" end
        if not S or not Hooks.AHOpen() or dv.view ~= "buy" or DB.tab ~= "de" or not (frame:IsShown() or AS.mini) then return "pause" end
        if #AS.On() == 0 then return "pause" end
        if S.spent >= S.budget then return "budget" end
        if (AS.autoN or 0) >= AS.MaxAuto() then return "max" end
    end
    function AS.Auto()
        C_Timer.After(1, AS.Auto)
        if dv then AS.Ready() end
        if AS.mini then AS.MiniPaint() end
        if dv and AS.resumeAt and GetTime() >= AS.resumeAt and AS.state == "done" and not state.deBuying then
            AS.resumeAt = nil
            if AS.Live() then Verify() end
        end
        if not dv or not DB.deAuto then AS.autoRun = nil; return end
        local why = AS.AutoWhy()
        if why == "pause" or AS.Busy() or AS.state == "search" and not (#AS.rows > 0 and AS.autoRun) or AS.state == "prep" or state.deBuying then return end
        if #AS.rows > 0 then
            if AS.autoRun then
                AS.autoRun, AS.autoN = nil, 0
                Chat("scan auto : " .. (AS.count or 0) .. " annonce" .. ((AS.count or 0) > 1 and "s rentables" or " rentable") .. " !")
                local v = DB.slotVol or 5   -- son de gros gain du Casino, à son volume
                if v > 0 and PlaySoundFile then pcall(PlaySoundFile, MEDIA .. "sl_big" .. (v < 5 and "_" .. v or "") .. ".ogg", "Master") end
                if FlashClientIcon then pcall(FlashClientIcon) end
                pcall(AS.Deal)
            end
            AS.autoAt = math.max(AS.autoAt or 0, GetTime() + 5)   -- liste vidée : on laisse 5 s avant de repartir
            return
        end
        if not why and next(AS.have) and AS.Covers() and #AS.Missing() == 0 and AS.todo > 0 and (AS.autoV or 0) < 5 then
            AS.autoRun, AS.autoV = true, (AS.autoV or 0) + 1   -- d'abord les objets du scan qui n'ont pas encore été vérifiés
            Verify()
            return
        end
        if not why and GetTime() >= (AS.autoAt or 0) then
            AS.autoRun, AS.autoN, AS.autoV = true, (AS.autoN or 0) + 1, 0
            ScanStart()
            return
        end
        if dv.empty:IsShown() then dv.empty:SetText(AS.emptyT .. AS.AutoText()) end
    end
    function AS.AutoText()
        local why = AS.AutoWhy()
        if why == "off" or why == "pause" or Scanning() then return "" end
        if why == "budget" then return "\n\nScan auto arrêté : budget de la session atteint." end
        if why == "max" then return "\n\nScan auto en pause après " .. AS.MaxAuto() .. " scans sans rien trouver. Clique sur « Rescanner » pour reprendre." end
        return string.format("\n\nScan auto : prochain scan dans %d s.", math.max(0, math.ceil((AS.autoAt or 0) - GetTime())))
    end
    C_Timer.After(1, AS.Auto)

    -- Menu « Compos » : une ligne par tranche de niveaux, avec ce qu'elle donne, le prix HV et le nombre d'annonces rentables
    function AS.MatTag(e)
        local m = AS.Main(e.lots)
        local _, _, _, _, icon = C_Item.GetItemInfoInstant(m or 0)
        return icon and "  |T" .. icon .. ":14:14:0:0:64:64:5:59:5:59|t" or ""
    end
    function AS.Short(v)
        if v >= 99950 then return math.floor(v / 10000 + 0.5) .. COIN_G end
        if v >= 9950 then return (string.format("%.1f", v / 10000):gsub("%.0$", ""):gsub("%.", ",")) .. COIN_G end
        if v >= 100 then return math.floor(v / 100 + 0.5) .. COIN_S end
        return math.floor(v + 0.5) .. COIN_C
    end
    function AS.MatPaint()
        local sel, n, tx = AS.Sel(), 0, ""
        for k = 1, 11 do
            if sel[k] then
                n = n + 1
                if sel[k] ~= true then
                    local id = next(sel[k])
                    local _, _, _, _, icon = C_Item.GetItemInfoInstant(id)
                    if not next(sel[k], id) and icon then tx = "|T" .. icon .. ":14:14:0:0:64:64:5:59:5:59|t " end
                end
                tx = tx .. "Niv. " .. AS.RowText(k, true)
                if k == 11 then tx = "Violets" end
            end
        end
        dv.mBtn.text:SetText(n == 0 and "Compos" or n == 1 and tx or "Compos (" .. n .. ")")
        dv.mBtn:SetActive(n > 0 or dv.mPop:IsShown())
        if AS.mf then AS.mf.mat.text:SetText(dv.mBtn.text:GetText()); AS.mf.mat:SetActive(n > 0 or dv.mPop:IsShown()) end
        if not dv.mPop:IsShown() then return end
        for k, l in ipairs(dv.mPop.rows) do
            local c = sel[k]
            l.mark:SetShown(c == true)
            local m = state.deSess and AS.cnt and AS.cnt[k] or 0
            l.n:SetText(m > 0 and m or "")
            for _, x in ipairs(l.cells) do
                local p = GetAHPrice(x.id, "sell")
                local _, _, _, _, icon = C_Item.GetItemInfoInstant(x.id)
                x.icon:SetTexture(icon or 134400)
                x.price:SetText(p and AS.Short(p) or "|cff8b919c?|r")
                local on = type(c) == "table" and c[x.id]
                x.mark:SetShown(on and true or false)
            end
        end
        dv.mPop.all:SetActive(n == 0)
    end
    -- k : tranche ; id : une seule compo de cette tranche (nil = toute la tranche) ; only : oublie le reste ; sans rien : tout afficher
    function AS.MatPick(k, id, only)
        local sel = AS.Sel()
        if not k then wipe(sel); Changed(); return end
        local c = sel[k]
        if only then wipe(sel); c = nil end
        if not id then sel[k] = c ~= true or nil
        else
            c = type(c) == "table" and c or {}
            c[id] = not c[id] or nil
            sel[k] = next(c) and c or nil
        end
        Changed()
    end
    function AS.MatTip(x)
        local T = EtchebestCookMasterTip
        T:SetOwner(x, "ANCHOR_RIGHT")
        if x.id then
            T:AddLine(ItemName(x.id), 1, 1, 1)
            local p = GetAHPrice(x.id, "sell")
            T:AddDoubleLine("Prix HV", p and Money(p) or "inconnu", 0.7, 0.7, 0.7, 1, 1, 1)
            local f = AS.From(x.k, x.id)
            for q = 2, 4 do
                local w, a
                for _, e in ipairs(f.set) do if e[1] == q then w, a = w or e[2], a or not e[2] end end
                if w or a then
                    local col = ({ [2] = { 0.12, 1, 0 }, [3] = { 0.29, 0.64, 1 }, [4] = { 0.78, 0.49, 1 } })[q]
                    T:AddLine((w and a and "Objets " .. ({ [2] = "verts", [3] = "bleus", [4] = "violets" })[q] or (w and "Armes " or "Armures ") .. ({ [2] = "vertes", [3] = "bleues", [4] = "violettes" })[q]), col[1], col[2], col[3])
                end
            end
            T:AddLine(f.rare and "Cette compo n'est jamais la plus probable : les objets cherchés n'en donnent qu'environ une fois sur cinq." or "Cherche les objets de cette tranche qui la donnent le plus souvent ; ils peuvent aussi en donner une autre.", 0.8, 0.8, 0.8, true)
        else
            T:AddLine(x.k == 11 and "Violets de niveau 56 et plus" or "Objets de niveau " .. AS.RowText(x.k), 1, 1, 1)
            T:AddLine("Cherche tous les objets rentables de cette tranche, quelle que soit leur couleur.", 0.8, 0.8, 0.8, true)
            T:AddLine("C'est le niveau de l'objet, pas celui demandé pour le porter.", 0.8, 0.8, 0.8, true)
        end
        T:AddLine("Clic : ajouter ou enlever. Clic droit : seulement " .. (x.id and "celle-ci." or "cette tranche."), 1, 0.7, 0.36, true)
        T:Show()
    end
    function AS.BuildMats(head, dv)
        local b = FlatButton(head, 110, 20, "Compos"); b:SetPoint("LEFT", dv.hn, "RIGHT", 10, 0); dv.mBtn = b
        local p = CreateFrame("Frame", nil, dv, "BackdropTemplate"); dv.mPop = p
        p:SetSize(486, 374); p:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 47, -3); p:SetFrameStrata("DIALOG"); p:EnableMouse(true); p:Hide()
        Skin(p, { 0.115, 0.125, 0.14, 1 }, { 0.33, 0.35, 0.39, 1 })
        local function Head(x, t, r)
            local l = Label(p, 10, C.accent, r and "RIGHT" or "LEFT"); l:SetPoint(r and "TOPRIGHT" or "TOPLEFT", x, -13); l:SetText(t)
            OnAccent(function() l:SetTextColor(unpack(C.accent)) end)
        end
        Head(21, "NIVEAU"); Head(103, "POUSSIÈRE"); Head(185, "ESSENCE"); Head(335, "ÉCLAT"); Head(-21, "ANNONCES", true)
        p.rows = {}
        local hide = function() EtchebestCookMasterTip:Hide() end
        for k, r in ipairs(AS.ROWS) do
            local function Mark(w, h, lv)   -- cadre orange, sous le texte, montré seulement quand c'est choisi
                local g = FlatButton(p, w, h, ""); g:EnableMouse(false); g:SetActive(true); g:SetFrameLevel(p:GetFrameLevel() + lv); g:Hide()
                return g
            end
            local l = CreateFrame("Button", nil, p); l:SetSize(464, 27); l:SetPoint("TOPLEFT", 11, -(31 + (k - 1) * 27)); l.k, l.cells = k, {}
            l:SetFrameLevel(p:GetFrameLevel() + 5)
            if k % 2 == 0 then local z = l:CreateTexture(nil, "BACKGROUND", nil, -2); z:SetAllPoints(); z:SetColorTexture(1, 1, 1, 0.045) end
            local lh = l:CreateTexture(nil, "HIGHLIGHT"); lh:SetAllPoints(); lh:SetColorTexture(1, 1, 1, 0.05)
            l.mark = Mark(464, 27, 1); l.mark:SetPoint("CENTER", l)
            l.t = Label(l, 13, k == 11 and { 0.78, 0.49, 1, 1 } or C.text, "LEFT"); l.t:SetPoint("LEFT", 10, 0); l.t:SetText(AS.RowText(k))
            l.n = Label(l, 12, { 1, 0.83, 0.42, 1 }, "RIGHT"); l.n:SetPoint("RIGHT", -10, 0)
            l:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            l:SetScript("OnClick", function(self, btn) AS.MatPick(self.k, nil, btn == "RightButton") end)
            l:HookScript("OnEnter", AS.MatTip); l:HookScript("OnLeave", hide)
            for c = 3, 6 do
                if r[c] then
                    local x = CreateFrame("Button", nil, l); x:SetSize(72, 22); x:SetPoint("LEFT", ({ [3] = 88, [4] = 170, [5] = 244, [6] = 320 })[c], 0)
                    x.k, x.id = k, r[c]
                    x.mark = Mark(72, 23, 2); x.mark:SetPoint("CENTER", x)
                    x.icon = x:CreateTexture(nil, "ARTWORK"); x.icon:SetSize(18, 18); x.icon:SetPoint("LEFT", 3, 0); x.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                    x.hv = x:CreateTexture(nil, "HIGHLIGHT"); x.hv:SetAllPoints(); x.hv:SetColorTexture(1, 1, 1, 0.10)
                    x.price = Label(x, 11, C.text, "LEFT"); x.price:SetPoint("LEFT", x.icon, "RIGHT", 5, 0)
                    x:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                    x:SetScript("OnClick", function(self, btn) AS.MatPick(self.k, self.id, btn == "RightButton") end)
                    x:SetScript("OnEnter", AS.MatTip); x:SetScript("OnLeave", hide)
                    l.cells[#l.cells + 1] = x
                end
            end
            p.rows[k] = l
        end
        local all = FlatButton(p, 110, 22, "Tout afficher"); all:SetPoint("BOTTOMRIGHT", -11, 11); all:SetScript("OnClick", function() AS.MatPick() end); p.all = all
        local cl = Label(p, 11, C.chalk, "LEFT"); cl:SetPoint("BOTTOMLEFT", 21, 16); cl:SetText("Clic sur la ligne : toute la tranche. Sur une icône : juste elle.")
        b:SetScript("OnClick", function() p:SetShown(not p:IsShown()); AS.MatPaint() end)
        b:HookScript("OnEnter", function(self)
            local T = EtchebestCookMasterTip
            T:SetOwner(self, "ANCHOR_TOP"); T:AddLine("Chercher par niveau et compo", 1, 1, 1)
            T:AddLine("Choisis une tranche de niveaux, ou une compo précise : le scan ne lit que ça, quelle que soit la couleur. Vert, Bleu et Violet ne comptent plus tant que quelque chose est choisi.", 0.8, 0.8, 0.8, true); T:Show()
        end)
        b:HookScript("OnLeave", hide)
        -- un clic ailleurs ferme le menu
        p:SetScript("OnEvent", function() if p:IsShown() and not p:IsMouseOver() and not b:IsMouseOver() and not (AS.mini and AS.mf.mat:IsMouseOver()) then p:Hide(); AS.MatPaint() end end)
        pcall(p.RegisterEvent, p, "GLOBAL_MOUSE_DOWN")
        dv.buyUI[#dv.buyUI + 1] = b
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
            while #l > 2000 do table.remove(l, 1) end
        elseif S then S.spent = S.spent - b.e.ah end
        Log("achat dez : " .. b.e.name .. " " .. b.e.ah .. " -> " .. (ok and "acheté" or "échec") .. (S and string.format(" (budget %d / %d)", S.spent, S.budget) or ""))
        if msg then Chat(msg) end
        pcall(AS.BuyFx, b.e, not ok and (ok == false and "Déjà vendu" or "Pas acheté") or nil)
        RefreshDez()
        HoverPrep()
        C_Timer.After(0.2, AS.Ready)
    end
    local function Buy(e)
        local S = state.deSess
        if not S or not e.auc or state.deBuying or GetTime() < (state.deBuyLock or 0) then return end
        if not Hooks.AHOpen() then Chat("l'hôtel des ventes est fermé."); return end
        if AS.Busy() then Chat("attends la fin du scan pour acheter."); return end
        if S.spent + e.ah > S.budget then
            Log("achat refusé : budget (" .. S.spent .. " + " .. e.ah .. " > " .. S.budget .. ")")
            Chat("il reste " .. Money(S.budget - S.spent) .. " dans le budget de la session, pas assez pour cet objet. « Terminer » permet d'en choisir un autre, sans rescanner.")
            return
        end
        if GetMoney() < e.ah then Chat("pas assez d'or."); return end
        if AS.state == "search" then   -- la vérification s'arrête le temps d'acheter, et reprend seule 4 s après le dernier appui
            AS.state, AS.pending, AS.waiting, AS.resumeAt = "done", nil, nil, GetTime() + 4
            tick:SetScript("OnUpdate", nil)
            AS.Bar()
        elseif AS.resumeAt then AS.resumeAt = GetTime() + 4 end
        if AS.state == "prep" then return end            -- vérification en cours, prête dans un instant
        if not Fresh(e) then Prep(e); return end
        if C_AuctionHouse.IsThrottledMessageSystemReady and not C_AuctionHouse.IsThrottledMessageSystemReady() then return end
        Hooks.AnimEnd("row"); Hooks.AnimEnd("buy")   -- achat suivant : tout est remis en place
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
    Hooks.DezBuy = Buy
    Hooks.QHex = QHex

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
            ScanStop(next(AS.have) and "done" or "idle")   -- le scan reste en mémoire
            AS.MiniOff()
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
            if AS.state == "mats" and AS.waiting then AS.matK = 5; AS.Browse()
            elseif AS.state == "browse" then ScanStop("idle", "le scan de l'HV a échoué, réessaie.") end
        elseif AS.state == "mats" and AS.waiting and (event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED") then
            local n, live = 0, {}
            for _, r in ipairs(C_AuctionHouse.GetBrowseResults() or {}) do
                local id = r.itemKey and r.itemKey.itemID
                if id and AS.isMat[id] and r.minPrice and r.minPrice > 0 then n = n + 1; live[id] = { p = r.minPrice, t = GetTime() } end
            end
            if n == 0 and not C_AuctionHouse.HasFullBrowseResults() then Ask("RequestMoreBrowseResults"); return end
            if n > 0 then Hooks.live = live; AS.matN = n; AS.matT = GetTime() else AS.matK = 5 end
            Log(string.format("prix des compos relus : %d sur %d", n, #MATS))
            AS.Browse()
        elseif AS.state == "browse" and AS.waiting and (event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED") then
            local res = C_AuctionHouse.GetBrowseResults() or {}
            AS.total = #AS.got + #res
            AS.pages = (AS.pages or 0) + 1
            local all = C_AuctionHouse.HasFullBrowseResults()
            local far = not all and AS.TooDear(res)
            if far == "sens" then   -- du plus cher au moins cher : on redemande dans l'autre sens, et on s'en souvient
                DB.deSortRev, AS.flip, AS.waiting = not DB.deSortRev, true, nil
                Log("l'HV trie à l'envers : sens corrigé pour les prochains scans")
                AS.Browse()
                return
            elseif far then all = true; AS.cut = (AS.cut or 0) + 1 end
            if all then
                for _, r in ipairs(res) do if r.itemKey then AS.got[#AS.got + 1] = r end end
                if AS.segs and AS.segs[AS.si + 1] then   -- tranche suivante
                    AS.si, AS.waiting = AS.si + 1, nil
                    AS.Browse()
                    return
                end
                DB.deScanN[AS.Key()] = AS.total
                AS.tB, AS.lateN, AS.lateT = GetTime(), nil, nil
                local seen = {}
                AS.all, AS.state, AS.waiting, AS.lateEnd, AS.lateAt = {}, "filter", nil, GetTime() + 25, nil
                for _, r in ipairs(AS.got) do
                    local id = KeyID(r.itemKey)
                    if not seen[id] then seen[id] = true; AS.all[#AS.all + 1] = r end
                end
                AS.got = {}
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
        SV.Beat()
        BL.cur = { bon = SV.on, bags = BL.Bags(), n = BL.Counts(), e = c and GetTime() - c.t < 2 and c.e or nil }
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
            while #l > 2000 do table.remove(l, 1) end
        end
        b.dt, b.got, b.val = time(), got, BL.Value(got)
        -- vert donnant poussière ou essence : quantité comparée à la normale, pour mesurer le Récupérateur
        if P.e and P.e.q == 2 and #got == 1 then
            local _, _, _, _, _, class = C_Item.GetItemInfoInstant(id)
            for k, l in ipairs(Outcomes(class == 2, 2, P.e.lvl) or {}) do
                if k < 3 and l[1] == got[1][1] then b.xr = got[1][2] / (l[2] / (l[3] / 100)); b.bon = P.bon or nil end
            end
        end
        local o = {}
        for _, g in ipairs(got) do o[#o + 1] = g[2] .. "x" .. g[1] end
        Log(string.format("bilan dez : %s, payé %s, reçu %s (%s), par %s", BL.Name(link), tostring(b.price), table.concat(o, " "), tostring(b.val), P.how or "?"))
        if BL.slot then
            local ok, err = pcall(BL.slot.Result, b, P)
            if not ok then Log("casino : " .. tostring(err)); BL.slot.state = "idle" end
        end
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
        else
            if P and not P.done then BL.cur = nil end
            if BL.slot and not (P and P.done) then BL.slot.Fail() end
        end   -- sort raté ou interrompu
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
    function BL.InPer(t, today, now)
        local p = dv.per
        if not p then return true end
        now = now or time()
        if p == 1 then return date("%d/%m/%Y", t) == (today or date("%d/%m/%Y")) end
        if p == "h" then return date("%d/%m/%Y", t) == date("%d/%m/%Y", now - 86400) end
        return now - t < p * 86400
    end
    -- Lignes affichées et totaux de la période choisie
    function BL.List()
        local out, T = {}, { n = 0, paid = 0, got = 0, loot = 0, lootV = 0, wait = 0, waitV = 0, unk = 0 }
        local today, now = date("%d/%m/%Y"), time()
        for i, b in ipairs(DB.deBuys) do
            local t = b.dt or b.t
            if BL.InPer(t, today, now) and (not dv.logQ or (b.q or select(3, C_Item.GetItemInfo(b.link or b.id)) or 2) == dv.logQ) then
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
                    if e.gain > 0 then T.win = (T.win or 0) + 1 end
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
        if T.n > 0 then o[1] = string.format("%s%s estimé en %d dez, %d gagnant%s, %s%s par dez", T.got > T.paid and "+" or "", Profit(T.got - T.paid), T.n, T.win or 0, (T.win or 0) > 1 and "s" or "", T.got >= T.paid and "+" or "", Profit(math.floor((T.got - T.paid) / T.n + 0.5))) end   -- bénéfice, payé et reçu sont dans le cadre au-dessus de la liste
        if T.wait > 0 then o[#o + 1] = string.format("%d à dez (payé %s)", T.wait, Money(T.waitV)) end
        if T.loot > 0 then o[#o + 1] = string.format("%d non acheté%s : %s", T.loot, T.loot > 1 and "s" or "", Money(T.lootV)) end
        if T.unk > 0 then o[#o + 1] = T.unk .. " sans valeur, non compté" .. (T.unk > 1 and "s" or "") end
        return #o > 0 and table.concat(o, "   ·   ") or "Tes achats et tes désenchantements s'enregistrent tout seuls."
    end
    function BL.Tip(r)
        local e, b = r.entry, r.entry.log
        EtchebestCookMasterTip:SetOwner(r, "ANCHOR_BOTTOMRIGHT")
        EtchebestCookMasterTip:AddLine("|c" .. QHex(e.q) .. e.name .. "|r")
        if b.price then EtchebestCookMasterTip:AddDoubleLine("Acheté le " .. date("%d/%m à %H:%M", b.t), Money(b.price), 0.7, 0.7, 0.7, 1, 1, 1)
        else EtchebestCookMasterTip:AddLine("Pas acheté avec l'addon : non compté dans le bénéfice.", 0.7, 0.7, 0.7, true) end
        if b.de then EtchebestCookMasterTip:AddDoubleLine("Prévu en moyenne", Money(b.de), 0.7, 0.7, 0.7, 1, 1, 1) end
        if b.dt then
            EtchebestCookMasterTip:AddLine("Désenchanté le " .. date("%d/%m à %H:%M", b.dt), AR())
            for _, g in ipairs(b.got or {}) do EtchebestCookMasterTip:AddLine(g[2] .. " × " .. ItemName(g[1]), 1, 1, 1) end
            if #(b.got or {}) == 0 then EtchebestCookMasterTip:AddLine("Le résultat n'a pas pu être lu.", 1, 0.7, 0.36, true)
            elseif b.val then EtchebestCookMasterTip:AddDoubleLine("Valeur à l'HV ce jour-là, commission déduite", Money(b.val), 0.7, 0.7, 0.7, 1, 1, 1)
            else EtchebestCookMasterTip:AddLine("Prix d'un composant inconnu : lance le scan des compos.", 1, 0.7, 0.36, true) end
            for _, g in ipairs(b.got or {}) do
                local m = BL.P[g[1]]
                if m then
                    EtchebestCookMasterTip:AddLine(" ")
                    EtchebestCookMasterTip:AddDoubleLine("Vente conseil, l'unité : " .. ItemName(g[1]), "|c" .. m.col .. Money(m.sell) .. "|r", 1, 1, 1, 1, 1, 1)
                    if not m.need then EtchebestCookMasterTip:AddLine("C'est le prix actuel à l'HV.", 0.7, 0.7, 0.7, true)
                    elseif m.need <= m.market then EtchebestCookMasterTip:AddLine("C'est le prix actuel à l'HV. Tu rentres dans tes frais à partir de " .. Money(m.need) .. ".", 0.7, 0.7, 0.7, true)
                    elseif m.sell == m.need then EtchebestCookMasterTip:AddLine("L'HV est à " .. Money(m.market) .. " : à ce prix tu perds un peu. Celui-ci rembourse tes achats, mais peut mettre plus de temps à partir.", 1, 0.7, 0.36, true)
                    else EtchebestCookMasterTip:AddLine("Vente à perte : il faudrait " .. Money(m.need) .. " pour rembourser tes achats, trop loin du prix de l'HV.", 1, 0.5, 0.45, true) end
                end
            end
        else EtchebestCookMasterTip:AddLine("Pas encore désenchanté. Si tu l'as vendu ou gardé, retire la ligne avec ×.", 1, 0.7, 0.36, true) end
        EtchebestCookMasterTip:Show()
    end
    Hooks.DezBilan = BL

    local function PreDez(b)
        local e, why = b.entry, nil
        b:SetAttribute("type", nil)
        b.fired = false
        -- « Casino libre » : tout ce qui peut se désenchanter, jamais un objet d'ensemble ni un violet
        local free = b.free and e and e.q < 4 and (e.verdict == "ah" or e.verdict == "vendor" or e.verdict == "missing" or e.verdict == "unknown")
        if not e or e.verdict ~= "de" and not free then return end
        local now = GetTime()
        if InCombatLockdown() then why = "impossible en combat."
        elseif now < (state.deLock or 0) or (UnitCastingInfo and UnitCastingInfo("player")) then return   -- double clic ou sort en cours
        elseif e.q >= 4 and not BL.Open(e.id, e.link) then why = "par sécurité, seuls les violets achetés avec « Acheter » se désenchantent d'ici."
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
        EtchebestCookMasterTip:SetOwner(r, "ANCHOR_BOTTOMRIGHT")
        EtchebestCookMasterTip:AddLine("|c" .. QHex(e.q) .. e.name .. "|r")
        EtchebestCookMasterTip:AddLine("Ce que le désenchantement peut donner", AR())
        if #e.lots == 0 then EtchebestCookMasterTip:AddLine("Résultat inconnu pour ce niveau d'objet (" .. tostring(e.lvl) .. ").", 1, 0.7, 0.36, true) end
        if e.guess then EtchebestCookMasterTip:AddLine("Estimation : pas de statistiques sûres pour ce type d'objet.", 1, 0.7, 0.36, true) end
        for _, l in ipairs(e.lots) do
            EtchebestCookMasterTip:AddDoubleLine(string.format("%s %%  %s", (string.format("%.1f", l[3]):gsub("%.0$", "")), ItemName(l[1])),
                l[2] == 0 and "trop rare, non compté" or l.price and (Money(l.price) .. "/u") or "prix introuvable", 1, 1, 1, 0.8, 0.8, 0.8)
        end
        if e.de then EtchebestCookMasterTip:AddDoubleLine("En moyenne, commission déduite", Money(e.de), 0.7, 0.7, 0.7, 1, 1, 1) end
        local paid = not e.auc and BL.Open(e.id, e.link)
        if paid then EtchebestCookMasterTip:AddDoubleLine("Tu l'as payé", Money(paid.price), 0.7, 0.7, 0.7, 1, 1, 1) end
        EtchebestCookMasterTip:AddLine(" ")
        if e.auc then
            EtchebestCookMasterTip:AddDoubleLine("Prix de l'annonce", Money(e.ah), 0.7, 0.7, 0.7, 1, 1, 1)
            EtchebestCookMasterTip:AddLine("Le dez peut donner moins que cette moyenne.", 1, 0.7, 0.36, true)
        elseif e.bound then EtchebestCookMasterTip:AddLine("Objet lié : invendable à l'hôtel des ventes.", 0.7, 0.7, 0.7, true)
        elseif not e.ah then EtchebestCookMasterTip:AddLine("Aucun prix connu à l'hôtel des ventes.", 0.7, 0.7, 0.7, true)
        elseif not state.deKnown then EtchebestCookMasterTip:AddLine("Ventes par jour inconnues (données TSM absentes) : l'HV est comptée quand même.", 0.7, 0.7, 0.7, true)
        elseif not e.ahOK then
            EtchebestCookMasterTip:AddLine(string.format("HV non comptée : %s. Minimum demandé : %s par jour.",
                e.rate and (e.rate < 0.05 and "presque aucune vente" or Num(e.rate) .. " vendu(s) par jour") or "aucune vente connue dans la région", Num(DB.deMinSold or 1)), 1, 0.5, 0.45, true)
        else EtchebestCookMasterTip:AddLine("Se vend correctement : " .. Num(e.rate) .. " par jour (moyenne régionale TSM).", 0.4, 0.9, 0.5, true) end
        if e.verdict == "set" then EtchebestCookMasterTip:AddLine("Fait partie d'un ensemble d'équipement : protégé, impossible à dez d'ici.", 1, 0.7, 0.36, true)
        elseif e.verdict == "ah" then EtchebestCookMasterTip:AddLine("Pas conseillé à dez : la vente à l'HV rapporte plus.", 1, 0.7, 0.36, true)
        elseif e.verdict == "vendor" then EtchebestCookMasterTip:AddLine("Pas conseillé à dez : le marchand paie plus.", 1, 0.7, 0.36, true)
        elseif e.verdict == "missing" then EtchebestCookMasterTip:AddLine("Il manque le prix d'un composant : lance « Scanner ».", 1, 0.7, 0.36, true) end
        if e.need then EtchebestCookMasterTip:AddLine("Enchantement " .. e.need .. " requis.", 1, 0.5, 0.45) end
        EtchebestCookMasterTip:Show()
    end

    local function DRow(i)
        local r = drows[i]
        if r then return r end
        r = CreateFrame("Button", nil, dv.content)
        r:SetHeight(ROWH)
        r.bg = r:CreateTexture(nil, "BACKGROUND"); r.bg:SetAllPoints()
        r.hl = r:CreateTexture(nil, "BACKGROUND", nil, 1); r.hl:SetAllPoints(); r.hl:SetColorTexture(1, 1, 1, 0.06); r.hl:SetAlpha(0)
        r.aCur, r.aTarget = 0, 0
        r.aApply = function(self, t) self.hl:SetAlpha(t) end
        r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(21, 21); r.icon:SetPoint("LEFT", 13, 0); r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = Label(r, 13, C.text, "LEFT"); r.name:SetWordWrap(false)
        r.name:SetPoint("LEFT", 47, 0); r.name:SetPoint("RIGHT", r, "RIGHT", -NAME_R, 0)
        r.f = {}
        for _, c in ipairs(COLD) do
            local fs = Label(r, 13, C.text, "RIGHT")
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
        r.got = Label(r, 13, C.text, "CENTER"); r.got:SetPoint("RIGHT", -30, 0); r.got:SetWidth(114); r.got:SetWordWrap(false)
        local x = CreateFrame("Button", nil, r)
        x:SetSize(20, 20); x:SetPoint("RIGHT", -6, 0)
        x.t = Label(x, 15, C.muted, "CENTER"); x.t:SetPoint("CENTER"); x.t:SetText("×")
        x.aCur, x.aTarget = 0, 0
        x.aApply = function(self, t) self.t:SetTextColor(Mix(C.muted, { 1, 0.55, 0.5, 1 }, t)) end
        x:SetScript("OnEnter", function(self)
            AnimTo(self, 1)
            EtchebestCookMasterTip:SetOwner(self, "ANCHOR_LEFT")
            if r.entry and r.entry.log then
                EtchebestCookMasterTip:AddLine("Retirer cette ligne du bilan", 1, 1, 1)
                EtchebestCookMasterTip:AddLine("Définitif : elle ne comptera plus dans les totaux.", 0.75, 0.75, 0.75, true); EtchebestCookMasterTip:Show(); return
            end
            EtchebestCookMasterTip:AddLine("Ignorer cet objet", 1, 1, 1)
            EtchebestCookMasterTip:AddLine("Tous les exemplaires seront cachés. Pour le remettre : bouton « Ignorés ».", 0.75, 0.75, 0.75, true); EtchebestCookMasterTip:Show()
        end)
        x:SetScript("OnLeave", function(self) AnimTo(self, 0); EtchebestCookMasterTip:Hide() end)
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
        r:SetScript("OnLeave", function(self) AnimTo(self, 0); EtchebestCookMasterTip:Hide() end)
        r:SetScript("OnClick", function(self)
            if not self.entry then return end
            if IsShiftKeyDown() then LinkItem(self.entry.id) elseif not self.entry.log then Search(self.entry) end
        end)
        drows[i] = r
        return r
    end

    local function Grey(t) return "|cff8b919c" .. t .. "|r" end

    -----------------------------------------------------------------
    -- Vue « Casino » : une machine à sous qui montre le vrai résultat du désenchantement
    -----------------------------------------------------------------
    -- L'addon n'invente rien : les rouleaux (ou la bande, ou la lumière) tournent pendant le sort, puis s'arrêtent sur ce que le jeu a donné.
    local SL = { state = "idle", hist = {}, sum = 0, n = 0, wins = 0, reels = {}, bulbs = {}, sb = {}, coins = {}, sp = { p = 0, seq = {}, t = {} }, tl = {}, pk = {}, H = 76, V = 16 }
    BL.slot = SL
    local TIERS = {
        lose = { "Perdu", { 0.97, 0.44, 0.44 }, 1, 0 }, even = { "Remboursé", { 0.93, 0.94, 0.95 }, 2, 0 }, small = { "Petit gain", { 0.93, 0.94, 0.95 }, 2, 0 },
        win = { "Gagné !", { 0.29, 0.87, 0.50 }, 3, 12 }, big = { "Gros gain !", { 1, 0.81, 0.29 }, 3, 22 }, jack = { "JACKPOT !", { 1, 0.81, 0.29 }, 3, 36 },
    }
    function SL.Play(name)
        local v = DB.slotVol or 5
        if v <= 0 or not (SL.f and SL.f:IsVisible()) then return end
        -- le jeu ne laisse pas régler le volume d'un son : chacun existe en 5 niveaux
        local ok, _, h = pcall(PlaySoundFile, MEDIA .. "sl_" .. name .. (v < 5 and "_" .. v or "") .. ".ogg", "SFX")
        return ok and h or nil
    end
    -- Ambiance néon : rose et bleu ; le bleu devient doré pendant le BONUS
    -----------------------------------------------------------------
    -- Effets du Casino : étincelles, ondes, éclairs, lasers, pièces. Rien ici ne retarde le sort ni le bouton
    -----------------------------------------------------------------
    -- Repère : le centre de la machine. Chaque effet emprunte une texture à la réserve et la rend à la fin.
    local X = { p = {}, free = {}, shake = 0, ca = 0, lz = 0, com = {}, smoke = {}, neon = {} }
    SL.X = X
    function X.On() return DB.animations ~= false and X.f and SL.f:IsVisible() end
    function X.Add(o)
        if #X.p >= 180 or not X.On() then return end
        local t = table.remove(X.free) or X.f:CreateTexture(nil, "OVERLAY")
        t:SetTexture(o.tex); t:SetBlendMode(o.solid and "BLEND" or "ADD"); t:SetDesaturated(o.gray or false)
        if t.SetRotation then t:SetRotation(0) end
        local c = o.tc
        if c then t:SetTexCoord(c[1], c[2], c[3], c[4]) else t:SetTexCoord(0, 1, 0, 1) end
        local k = o.c or { 1, 1, 1 }
        t:SetVertexColor(k[1], k[2], k[3], 1); t:Hide()
        o.t, o.age = t, -(o.wait or 0)
        X.p[#X.p + 1] = o
        return o
    end
    function X.Spark(x, y, n, c, v, a0, a1)   -- angles en radians, sens inverse des aiguilles
        for _ = 1, n do
            local a = (a0 or 0) + math.random() * ((a1 or 2 * math.pi) - (a0 or 0))
            local q = v * (0.25 + math.random())
            X.Add({ k = "s", tex = MEDIA .. "sl_streak.tga", x = x, y = y, vx = math.cos(a) * q, vy = math.sin(a) * q, d = 0.35 + math.random() * 0.5, c = math.random() < 0.3 and { 1, 1, 1 } or c })
        end
    end
    function X.Ring(x, y, r, c, d, wait) X.Add({ k = "r", tex = MEDIA .. "sl_ring.tga", x = x, y = y, r = r, c = c, d = d or 0.55, wait = wait }) end
    function X.Flash(x, y, r, c, d) X.Add({ k = "f", tex = MEDIA .. "sl_halo.tga", x = x, y = y, r = r, c = c, d = d or 0.4 }) end
    -- Une icône en neuf morceaux ; f(morceau) lui donne sa trajectoire
    function X.Shards(icon, x, y, size, f)
        for i = 0, 2 do
            for j = 0, 2 do
                local u, v, o = 0.08 + i * 0.28, 0.08 + j * 0.28, { k = "i", tex = icon, solid = true, w = size / 3 }
                o.tc, o.x, o.y = { u, u + 0.28, v, v + 0.28 }, x + (i - 1) * size / 3, y + (1 - j) * size / 3
                f(o, i, j); X.Add(o)
            end
        end
    end
    function X.Total()   -- centre de l'écran « Tes gains », dans le repère de la machine
        local N = Hooks.Num
        local a, b = SL.totG:GetCenter(); local c, d = SL.cab:GetCenter()
        local s, t = N(SL.totG:GetEffectiveScale()) or 1, N(SL.cab:GetEffectiveScale()) or 1
        if not (N(a) and N(b) and N(c) and N(d)) or t == 0 then return 420, 130 end
        return (a * s - c * t) / t, (b * s - d * t) / t
    end
    function X.Cx()   -- où tombe le résultat : la case allumée, sinon le milieu
        if SL.g ~= 1 then return 0 end
        for i, t in ipairs(SL.tl) do if t:IsShown() and SL.out and t.id == SL.out.k then return (i - ((SL.nT or 1) + 1) / 2) * 172 end end
        return 0
    end
    function X.Col(id)   -- couleur de la compo : poussière, essence, éclat, cristal
        if id == 20725 then return { 0.78, 0.49, 1 } end
        for i, m in ipairs(MATS) do if m == id then return i <= 5 and { 0.45, 0.80, 1 } or i <= 15 and { 0.35, 1, 0.66 } or { 1, 0.42, 0.84 } end end
        return { 0.45, 0.80, 1 }
    end
    function X.Per(q)   -- point du tour du cadre, q de 0 à 1, dans le sens des aiguilles depuis le coin en haut à gauche
        q = (q % 1) * 1620
        if q < 560 then return q - 280, 125 end
        if q < 810 then return 280, 125 - (q - 560) end
        if q < 1370 then return 280 - (q - 810), -125 end
        return -280, -125 + (q - 1370)
    end
    function X.Clear()
        for i = #X.p, 1, -1 do local t = X.p[i].t; t:Hide(); X.free[#X.free + 1] = t; X.p[i] = nil end
        local signed = X.sign
        X.big, X.link, X.sus, X.sign, X.flick, X.shake = nil, nil, nil, nil, nil, 0
        if not X.f then return end
        X.bigF:Hide(); X.shade:SetAlpha(0); SL.neon:SetAlpha(1); SL.neonG:SetAlpha(0.55)
        for _, t in ipairs(X.arc) do t:Hide() end
        for _, t in ipairs(X.neon) do t:Hide() end
        for _, h in ipairs(X.head) do h:Hide() end
        SL.cab:SetPoint("TOP", 0, -66)
        if signed then SL.bon = nil; SL.Frame() end
    end
    function X.Build()
        X.f = CreateFrame("Frame", nil, SL.m); X.f:SetPoint("TOPLEFT", SL.cab, "TOPLEFT"); X.f:SetPoint("BOTTOMRIGHT", SL.cab, "BOTTOMRIGHT"); X.f:SetFrameLevel(SL.top:GetFrameLevel() + 4)
        for i = 1, 20 do local t = X.f:CreateTexture(nil, "BACKGROUND"); t:SetTexture(MEDIA .. "sl_halo.tga"); t:SetBlendMode("ADD"); X.com[i] = t end
        -- néon de charge : deux traits qui partent du bas et se rejoignent en haut
        for i = 1, 6 do local t = X.f:CreateTexture(nil, "ARTWORK"); t:SetTexture(FLAT); t:SetBlendMode("ADD"); PaintTex(t, 1, 0.75, 0.90, 1); t:Hide(); X.neon[i] = t end
        X.head = {}
        for i = 1, 2 do local t = X.f:CreateTexture(nil, "ARTWORK", nil, 1); t:SetTexture(MEDIA .. "sl_halo.tga"); t:SetBlendMode("ADD"); t:SetSize(60, 60); PaintTex(t, 1, 0.5, 0.8, 1); t:Hide(); X.head[i] = t end
        X.arc = {}
        for i = 1, 14 do local t = X.f:CreateTexture(nil, "ARTWORK", nil, 2); t:SetTexture(MEDIA .. "sl_arc.tga"); t:SetBlendMode("ADD"); t:Hide(); X.arc[i] = t end
        -- grosse compo au centre
        local b = CreateFrame("Frame", nil, X.f); b:SetSize(1, 1); b:SetPoint("CENTER"); b:SetFrameLevel(X.f:GetFrameLevel()); b:Hide(); X.bigF = b
        b.ray = b:CreateTexture(nil, "BACKGROUND", nil, 1); b.ray:SetTexture(MEDIA .. "sl_ray.tga"); b.ray:SetBlendMode("ADD"); b.ray:SetPoint("CENTER")
        b.halo = b:CreateTexture(nil, "BACKGROUND", nil, 2); b.halo:SetTexture(MEDIA .. "sl_halo.tga"); b.halo:SetBlendMode("ADD"); b.halo:SetPoint("CENTER")
        b.edge = b:CreateTexture(nil, "BORDER"); b.edge:SetTexture(FLAT); b.edge:SetPoint("CENTER")
        b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetPoint("CENTER"); b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        -- voile sombre derrière la machine, pour le suspense
        local sh = CreateFrame("Frame", nil, SL.wallF); sh:SetAllPoints(); X.shade = sh
        local st = sh:CreateTexture(nil, "OVERLAY"); st:SetAllPoints(); st:SetColorTexture(0.02, 0.01, 0.04, 1); sh:SetAlpha(0)
        for i = 1, 5 do
            local t = SL.wallF:CreateTexture(nil, "ARTWORK"); t:SetTexture(MEDIA .. "sl_halo.tga"); t:SetBlendMode("ADD")
            t:SetSize(360, 260); X.smoke[i] = { t = t, x = math.random(), y = 0.1 + i * 0.16, v = 0.010 + math.random() * 0.016 }
            if i % 2 == 0 then PaintTex(t, 1, 0.31, 0.69, 0.07) else PaintTex(t, 0.16, 0.66, 1, 0.07) end
        end
    end
    -- L'objet éclate et ses morceaux filent dans la machine
    function X.Start(e)
        X.Clear()
        if not X.On() then return end
        X.Ring(0, 181, 60, { 1, 1, 1 }, 0.35); X.Spark(0, 181, 14, { 1, 0.56, 0.80 }, 330)
        X.Shards(e.icon, 0, 181, 42, function(o, i, j)
            local x = SL.g == 3 and ((i + j) % 3 - 1) * 172 or 0
            o.a, o.to, o.r, o.ph = { o.x, o.y }, { x, 0 }, 40 + math.random() * 60, math.random() * 6
            o.w, o.d, o.wait = 20, 0.6 + math.random() * 0.25, math.random() * 0.25
        end)
    end
    -- Le cadre se remplit pendant le sort : k de 0 à 1
    function X.Charge(k)
        if not X.On() then return end
        local L = k * 810
        for side = 0, 1 do
            local s, n = side == 0 and -1 or 1, side * 3
            local a, b, c = math.min(280, L), math.max(0, math.min(250, L - 280)), math.max(0, L - 530)
            local t = X.neon[n + 1]; t:ClearAllPoints(); t:SetPoint(s < 0 and "RIGHT" or "LEFT", X.f, "BOTTOM", 0, 0); t:SetSize(math.max(1, a), 4); t:SetShown(a > 0)
            t = X.neon[n + 2]; t:ClearAllPoints(); t:SetPoint("BOTTOM", X.f, s < 0 and "BOTTOMLEFT" or "BOTTOMRIGHT", 0, 0); t:SetSize(4, math.max(1, b)); t:SetShown(b > 0)
            t = X.neon[n + 3]; t:ClearAllPoints(); t:SetPoint(s < 0 and "LEFT" or "RIGHT", X.f, s < 0 and "TOPLEFT" or "TOPRIGHT", 0, 0); t:SetSize(math.max(1, c), 4); t:SetShown(c > 0)
            local x, y
            if L < 280 then x, y = s * L, -125 elseif L < 530 then x, y = s * 280, -125 + (L - 280) else x, y = s * (280 - (L - 530)), 125 end
            local h = X.head[side + 1]; h:SetPoint("CENTER", X.f, "CENTER", x, y); h:Show()
            if math.random() < 0.35 then X.Spark(x, y, 1, { 1, 0.56, 0.80 }, 220) end
        end
    end
    -- Le sort est fini : le néon claque
    function X.Snap()
        for _, t in ipairs(X.neon) do t:Hide() end
        for _, h in ipairs(X.head) do h:Hide() end
        if not X.On() then return end
        X.Ring(0, 125, 300, { 1, 0.56, 0.80 }, 0.5); X.Spark(0, 125, 24, { 1, 0.56, 0.80 }, 460); X.shake = 3
    end
    -- Un rouleau vient de s'arrêter : chacun tape plus fort que le précédent (i = 0 : les deux autres jeux)
    function X.Hit(i)
        if not X.On() or not SL.out then return end
        local c, x, n = X.Col(SL.out.k), i > 0 and (i - 2) * 172 or X.Cx(), i > 0 and i or 3
        X.col = c; SL.Frame()
        X.shake = 2 + n * 2
        X.Flash(x, 0, 150, c, 0.45); X.Ring(x, 0, 80 + n * 26, c, 0.45)
        X.Spark(x, -99, 8 + n * 4, c, 430, 0, math.pi); X.Spark(x, 99, 5 + n * 3, c, 280, math.pi, 2 * math.pi)
        if i == 2 then X.link = 1; if SL.out.tier == "big" or SL.out.tier == "jack" then X.sus = true; SL.r1:SetText("Attends..."); SL.r1:SetTextColor(1, 0.86, 0.54, 1) end end
        if i == 3 then X.sus = nil end
    end
    function X.Sign(text, c, hold)   -- l'enseigne s'écrit lettre par lettre, puis redevient CASINO
        local l = {}
        for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do l[#l + 1] = ch end
        X.sign = { l = l, n = 0, t = 0, c = c, hold = hold }
    end
    -- Le résultat est affiché
    function X.End(o, coins)
        X.link, X.sus = nil, nil
        for _, t in ipairs(X.arc) do t:Hide() end
        if not X.On() then return end
        local tier, x, c = o.tier, X.cxEnd or 0, X.Col(o.k)
        local big = tier == "big" or tier == "jack"
        if tier == "lose" then   -- court-circuit : l'enseigne grésille, les compos tombent en morceaux
            X.shake, X.flick = 6, 0
            local n = SL.g == 3 and 3 or 1
            for r = 1, n do
                X.Shards(SL.Icon(o.k), n == 3 and (r - 2) * 172 or x, 0, 62, function(p, i)
                    p.vx, p.vy, p.g, p.gray, p.d, p.wait = (i - 1) * 46 + math.random(-30, 30), 60 + math.random() * 90, 620, true, 0.8 + math.random() * 0.3, (r - 1) * 0.05
                end)
            end
            for i = 0, 3 do X.Add({ k = "z", tex = FLAT, d = 0.01, wait = i * 0.18, f = function() X.Spark(math.random(-110, 110), 150, 7, { 1, 0.85, 0.63 }, 240, math.pi, 2 * math.pi) end }) end
            return
        end
        if big then c = SL.GOLD end
        X.big = { t = 0, d = big and 2.6 or 1.5, c = c, x = x, z = big and 118 or 96, jack = tier == "jack" }
        X.bigF.icon:SetTexture(SL.Icon(o.k))
        X.shake = big and 12 or 6
        X.Ring(x, 0, big and 260 or 190, c, 0.6, 0.12); X.Spark(x, 0, big and 60 or 26, c, big and 760 or 520)
        if big then
            X.Ring(x, 0, 300, SL.PINK, 0.75, 0.22); X.Ring(x, 0, 340, SL.CYAN, 0.9, 0.36)
            X.Sign(tier == "jack" and "JACKPOT" or "GROS LOT", SL.GOLD, 1.9)
            for i = 0, 5 do
                X.Add({ k = "b", tex = MEDIA .. "sl_beam.tga", x = -340 + i * 136, y = 215, a = -math.pi / 2, ph = i * 1.7, r = 620, d = 2.2, c = ({ SL.CYAN, SL.PINK, SL.GOLD })[i % 3 + 1] })
            end
            for _ = 1, 34 do X.Add({ k = "c", tex = MEDIA .. "sl_coin.tga", solid = true, x = math.random(-340, 340), y = 230 + math.random(60), vx = math.random(-30, 30), vy = -60 - math.random(110), g = 300, w = 11 + math.random(6), sp = 6 + math.random() * 9, ph = math.random() * 6, d = 1.2, wait = math.random() * 1.4 }) end
        end
        if (o.gain or 0) > 0 then   -- les pièces volent jusqu'au total
            local tx, ty = X.Total()
            for i = 1, math.max(6, coins) do
                local x1, y1 = x + math.random(-30, 30), math.random(-10, 10)
                X.Add({ k = "c", tex = MEDIA .. "sl_coin.tga", solid = true, a = { x1, y1 }, b = { x1 + (tx - x1) * (0.2 + math.random() * 0.5), math.max(y1, ty) + 20 + math.random(110) }, to = { tx + math.random(-60, 60), ty }, w = 14, sp = 9 + math.random() * 8, ph = math.random() * 6,
                    d = 0.6 + math.random() * 0.2, wait = 0.15 + i * 0.035, last = function() X.Spark(tx + math.random(-60, 60), ty, 2, { 1, 0.84, 0.32 }, 170); X.got = 1 end })
            end
        end
    end
    function X.Arc(from, x1, x2, c)   -- éclair de 7 segments entre deux points à mi-hauteur
        local n, px, py = 7, x1, 0
        for i = 1, n do
            local q = i / n
            local nx, ny = x1 + (x2 - x1) * q, i == n and 0 or (math.random() - 0.5) * 44 * math.sin(q * math.pi) + (math.random() - 0.5) * 8
            local t, dx, dy = X.arc[from + i], nx - px, ny - py
            local len = math.sqrt(dx * dx + dy * dy) * 1.12
            t:SetSize(len, len); t:SetPoint("CENTER", X.f, "CENTER", (px + nx) / 2, (py + ny) / 2)
            t:SetRotation(math.atan2(dy, dx)); PaintTex(t, c[1], c[2], c[3], 0.65 + math.random() * 0.35); t:Show()
            px, py = nx, ny
        end
    end
    function X.Step(dt)
        if not X.f then return end
        local on = X.On()
        -- morceaux, étincelles, ondes, pièces, lasers
        for i = #X.p, 1, -1 do
            local p = X.p[i]
            local t = p.t
            p.age = p.age + dt
            if p.age >= 0 then
                local k = p.age / p.d
                if k >= 1 or not on then
                    t:Hide(); X.free[#X.free + 1] = t; table.remove(X.p, i)
                    if on and p.last then p.last() end
                else
                    if p.vx then
                        p.vy = p.vy - (p.g or 560) * dt
                        p.x, p.y = p.x + p.vx * dt, p.y + p.vy * dt
                    end
                    if p.k == "s" then
                        p.vx = p.vx * (1 - 1.6 * dt)
                        local z = math.max(14, math.min(60, math.sqrt(p.vx * p.vx + p.vy * p.vy) * 0.11))
                        t:SetSize(z, z); t:SetRotation(math.atan2(p.vy, p.vx)); t:SetAlpha(1 - k)
                    elseif p.k == "r" then
                        local z = 2 * p.r * (1 - (1 - k) ^ 3)
                        t:SetSize(z, z); t:SetAlpha((1 - k) ^ 1.3)
                    elseif p.k == "f" then t:SetSize(p.r * 2, p.r * 2); t:SetAlpha(0.9 * (1 - k))
                    elseif p.k == "b" then
                        local a = p.a + math.sin(GetTime() * 1.3 + p.ph) * 0.6
                        t:SetSize(p.r, p.r); t:SetRotation(a); t:SetAlpha(0.75 * math.min(1, k * 6, (1 - k) * 4))
                        t:SetPoint("CENTER", X.f, "CENTER", p.x + math.cos(a) * p.r / 2, p.y + math.sin(a) * p.r / 2)
                    elseif p.k == "c" then
                        if p.to then
                            local q = k * k * (3 - 2 * k)
                            local u = 1 - q
                            p.x = u * u * p.a[1] + 2 * q * u * p.b[1] + q * q * p.to[1]; p.y = u * u * p.a[2] + 2 * q * u * p.b[2] + q * q * p.to[2]
                        end
                        t:SetSize(math.max(2, p.w * math.abs(math.cos(p.age * p.sp + p.ph))), p.w); t:SetAlpha(math.min(1, (1 - k) * 6))
                    elseif p.k == "i" then
                        if p.to then
                            local q, an, r = k * k, p.ph + k * 7, p.r * math.sin(k * math.pi)
                            p.x = p.a[1] + (p.to[1] - p.a[1]) * q + math.cos(an) * r; p.y = p.a[2] + (p.to[2] - p.a[2]) * q + math.sin(an) * r
                            t:SetSize(p.w * (1 - 0.6 * q), p.w * (1 - 0.6 * q)); t:SetAlpha(1)
                        else t:SetSize(p.w, p.w); t:SetAlpha(1 - k * k) end
                    elseif p.k == "z" then if p.f then local f = p.f; p.f = nil; f() end end
                    if p.k ~= "b" and p.k ~= "z" then t:SetPoint("CENTER", X.f, "CENTER", p.x, p.y) end
                    t:SetShown(p.k ~= "z")
                end
            end
        end
        -- fumée et lumières qui courent autour du cadre
        local w, h = Hooks.Num(SL.wallF:GetWidth()) or 900, Hooks.Num(SL.wallF:GetHeight()) or 480
        for _, m in ipairs(X.smoke) do
            m.x = m.x + m.v * dt
            if m.x > 1.25 then m.x = -0.25 end
            m.t:SetShown(on); m.t:SetPoint("CENTER", SL.wallF, "TOPLEFT", m.x * w, -h * (m.y + 0.05 * math.sin(m.x * 9)))
        end
        local live = on and not X.flick and SL.state ~= "wait"
        X.lz = X.lz + dt * (X.sus and 0.1 or SL.state ~= "idle" and 0.8 or X.big and 0.7 or 0.13)
        for i, t in ipairs(X.com) do
            t:SetShown(live)
            if live then
                local j = (i - 1) % 10
                local x, y = X.Per(X.lz + (i > 10 and 0.5 or 0) - j * 0.007)
                local c = (X.big and X.big.c) or SL.state == "show" and X.col or SV.on and SL.GOLD or i > 10 and SL.PINK or SL.CYAN
                local z = j == 0 and 40 or 26 - j * 1.6
                t:SetSize(z, z); PaintTex(t, c[1], c[2], c[3], 0.9 * (1 - j / 10)); t:SetPoint("CENTER", X.f, "CENTER", x, y)
            end
        end
        -- secousse : le cadre seulement, jamais le bouton
        if X.shake > 0.3 and on then
            SL.cab:SetPoint("TOP", (math.random() - 0.5) * 2 * X.shake, -66 + (math.random() - 0.5) * 2 * X.shake)
            X.shake, X.moved = X.shake * math.exp(-9 * dt), true
        elseif X.moved then X.moved, X.shake = nil, 0; SL.cab:SetPoint("TOP", 0, -66) end
        -- suspense : tout s'assombrit, l'éclair relie les deux premiers rouleaux
        X.ca = X.ca + ((X.sus and on and 1 or 0) - X.ca) * math.min(1, dt * 7)
        X.shade:SetAlpha(0.72 * X.ca)
        if X.sus or X.dimmed then X.dimmed = X.ca > 0.02; SL.neon:SetAlpha(1 - 0.8 * X.ca) end
        if X.link and on then
            X.at = (X.at or 0) - dt
            if X.at <= 0 then X.at = 0.05; X.Arc(0, -172, 0, X.col or SL.CYAN) end
        end
        -- grosse compo
        local b = X.big
        if b and on then
            b.t = b.t + dt
            local a = math.min(1, b.t * 8, (b.d - b.t) * 4)
            if a <= 0 then X.big = nil; X.bigF:Hide()
            else
                local z = b.z * (b.t < 0.1 and 0.4 + b.t * 6 or 1 + 0.35 * math.exp(-(b.t - 0.1) * 8) * math.cos((b.t - 0.1) * 17))
                local f, c, R = X.bigF, b.c, b.z * 2.5
                f:SetPoint("CENTER", b.x, math.sin(b.t * 2.6) * 3); f:SetAlpha(a); f:Show()
                f.icon:SetSize(z, z); f.edge:SetSize(z + 6, z + 6); PaintTex(f.edge, c[1], c[2], c[3], 1)
                f.ray:SetSize(R, R); f.ray:SetRotation(b.t * 0.5); PaintTex(f.ray, c[1], c[2], c[3], 0.6)
                f.halo:SetSize(z * 2.7, z * 2.7); PaintTex(f.halo, c[1], c[2], c[3], 0.75)
            end
        elseif X.bigF:IsShown() then X.bigF:Hide() end
        -- enseigne
        if X.flick then   -- 3 coupures au plus
            X.flick = X.flick + dt
            local u = X.flick
            local lit = u > 0.10 and u < 0.20 or u > 0.42 and u < 0.50 or u > 1.0
            SL.neon:SetAlpha(lit and 1 or 0.14); SL.neonG:SetAlpha(lit and 0.55 or 0.05)
            if u > 1.05 or not on then X.flick = nil; SL.neon:SetAlpha(1); SL.neonG:SetAlpha(0.55) end
        end
        local g = X.sign
        if g then
            g.t = g.t + dt
            local n = math.min(#g.l, math.floor(g.t / 0.07))
            if n ~= g.n then
                g.n = n
                local o = {}
                for i, ch in ipairs(g.l) do o[i] = (i <= n and "|cfffff0c0" or "|cff3b3318") .. ch .. "|r" end
                SL.neon:SetText(table.concat(o, " ")); PaintTex(SL.neonG, g.c[1], g.c[2], g.c[3], 0.65)
                X.Spark((n - (#g.l + 1) / 2) * 30, 151, 4, g.c, 190)
            end
            if g.t > #g.l * 0.07 + g.hold or not on then X.sign = nil; SL.bon = nil; SL.Frame() end
        end
        if X.got then X.got = X.got - dt * 2.5; if X.got <= 0 then X.got = nil end; PaintTex(SL.totG, 1, 0.80, 0.30, 0.25 + 0.6 * (X.got or 0)); if not X.got then SL.Total() end end
    end
    SL.PINK, SL.CYAN, SL.GOLD = { 1, 0.31, 0.69 }, { 0.16, 0.84, 1 }, { 1, 0.80, 0.25 }
    -- Tube lumineux autour d'un cadre : un trait net et un halo fait de traits de plus en plus pâles
    function SL.Tube(f)
        local T = {}
        local function Ring(o, th, a)
            for _, e in ipairs({ { "TOPLEFT", "TOPRIGHT", -o, o, o, o }, { "BOTTOMLEFT", "BOTTOMRIGHT", -o, -o, o, -o },
                { "TOPLEFT", "BOTTOMLEFT", -o, o, -o, -o }, { "TOPRIGHT", "BOTTOMRIGHT", o, o, o, -o } }) do
                local t = f:CreateTexture(nil, "BORDER")
                t:SetPoint(e[1], e[3], e[4]); t:SetPoint(e[2], e[5], e[6])
                if e[2] == "TOPRIGHT" or e[1] == "BOTTOMLEFT" and e[2] == "BOTTOMRIGHT" then t:SetHeight(th) else t:SetWidth(th) end
                t.a = a; T[#T + 1] = t
            end
        end
        for i = 1, 7 do Ring(i * 2, 2, 0.42 * (1 - i / 8) ^ 1.5) end
        for i = 1, 5 do Ring(-i * 2, 2, 0.30 * (1 - i / 6) ^ 1.5) end
        Ring(0, 2, 1)
        return function(c) for _, t in ipairs(T) do t:SetColorTexture(c[1], c[2], c[3], 1); t:SetAlpha(t.a) end end
    end
    function SL.Pink(b)   -- bouton actif en rose, quel que soit le thème de l'addon
        local set, c = b.SetActive, SL.PINK
        function b.SetActive(self, a)
            set(self, a)
            if a then self:SetBackdropColor(0.46, 0.18, 0.36, 1); self:SetBackdropBorderColor(c[1], c[2], c[3], 1) end
        end
    end
    function SL.Tier(k, v, base, free)
        if k == 20725 then return "jack" end
        -- objet non acheté : comparé à ce qu'il aurait rapporté à la vente
        if free and v and base and base > 0 then return v <= base and "lose" or v < base * 1.1 and "small" or v < base * 2 and "win" or "big" end
        if free then return "win" end
        if not v or not base or base <= 0 then return "even" end
        return v < base * 0.95 and "lose" or v < base * 1.1 and "even" or v < base * 2 and "win" or "big"
    end
    -- Objets proposés : les rentables ; avec « Casino libre », tout ce qui peut se désenchanter.
    -- Jamais les ensembles, les violets, les ignorés, ni ce qui demande plus d'Enchantement
    function SL.Items()
        ScanBags()
        local out = {}
        for _, e in ipairs(state.deAll or {}) do
            if e.q < 4 and (e.verdict == "de" or DB.slotFree and e.verdict ~= "set" and e.verdict ~= "rank") then out[#out + 1] = e end
        end
        SortList(out)
        return out
    end
    -- Compos possibles de l'objet en jeu, la plus probable d'abord : { id, chance }
    function SL.SetItem(e, fresh)
        local pool, sum = {}, 0
        for _, l in ipairs(e and e.lots or {}) do pool[#pool + 1] = { l[1], l[3] } end
        table.sort(pool, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
        for _, l in ipairs(pool) do sum = sum + l[2] end
        local sig = {}
        for i, l in ipairs(pool) do sig[i] = l[1] .. ":" .. l[2] end
        sig = table.concat(sig, ",")
        if sig ~= SL.sig then
            SL.sig, SL.pool, SL.poolN = sig, pool, sum
            for _, r in ipairs(SL.reels) do r.seq, r.mark = {}, nil; SL.Draw(r) end
            SL.sp.seq = {}; SL.DrawStrip()
        elseif not fresh and not SL.lit then return end
        SL.lit = nil
        SL.Tiles()
    end
    -- Case c d'un rouleau ou de la bande : tirée au sort parmi les compos possibles, selon leurs vraies chances
    function SL.Mat(r, c)
        local id = r.seq[c]
        if not id then
            local pool = SL.pool
            if pool and #pool > 0 then
                local x = math.random() * SL.poolN
                id = pool[1][1]
                for _, l in ipairs(pool) do x = x - l[2]; if x < 0 then id = l[1]; break end end
            else id = MATS[math.random(#MATS)] end
            r.seq[c] = id; r.seq[c - 12] = nil
        end
        return id
    end
    function SL.Icon(id)
        local _, _, _, _, icon = C_Item.GetItemInfoInstant(id)
        return icon or 134400
    end
    function SL.Draw(r)
        local b = math.floor(r.p)
        for c = b - 1, b + 2 do
            local t = r.t[c % 4 + 1]
            if t.c ~= c or t.id ~= SL.Mat(r, c) then t.c, t.id = c, SL.Mat(r, c); t:SetTexture(SL.Icon(t.id)) end
            t:SetPoint("CENTER", r.f, "CENTER", 0, (c - r.p) * SL.H)
            local z, al = 55, 1
            if r.mark and c == r.target then
                if r.mark == "dim" then al = 0.3 else z = 55 + 12 * math.abs(math.sin(math.min(SL.since or 9, 1.5) * 2 * math.pi)) end
            end
            t:SetSize(z, z)
            -- lancé à fond : deux images fantômes de chaque côté donnent le flou de vitesse
            local run = r.mode == "run" and DB.animations ~= false
            if run and not r.gh then
                r.gh = {}
                for i = 1, 16 do r.gh[i] = r.f:CreateTexture(nil, "ARTWORK", nil, -1); r.gh[i]:SetSize(55, 55); r.gh[i]:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
            end
            for i = 1, r.gh and 4 or 0 do
                local g = r.gh[(c % 4) * 4 + i]
                g:SetShown(run)
                if run then g:SetTexture(SL.Icon(t.id)); g:SetPoint("CENTER", r.f, "CENTER", 0, (c - r.p) * SL.H + (i < 3 and i - 3 or i - 2) * 13); g:SetAlpha((i == 2 or i == 3) and 0.34 or 0.17) end
            end
            t:SetAlpha(run and 0.5 or al)
        end
    end

    -- Ampoules : défilent au repos et pendant le tour, clignotent quand on gagne, s'éteignent quand on perd (jamais plus de 3 éclats par seconde)
    function SL.Bulbs(force)
        local fx, now = SL.fx, GetTime()
        local mode = (SL.state ~= "idle") and "spin" or fx or "idle"
        local rate = mode == "spin" and 5 or mode == "idle" and 2 or 2.5
        local ph = math.floor(now * rate)
        if not force and SL.ph == ph and SL.mode == mode then return end
        SL.ph, SL.mode = ph, mode
        for j = 1, #SL.bulbs + #SL.sb do
            local i = j > #SL.bulbs and j - #SL.bulbs or j
            local t = j > #SL.bulbs and SL.sb[i] or SL.bulbs[i]
            local on, r, g, b = (i - ph) % 3 == 0, 0.62, 0.95, 1
            if SV.on then r, g, b = 1, 0.86, 0.45 elseif j > #SL.bulbs then r, g, b = 1, 0.66, 0.88 end
            if mode == "lose" then on = false
            elseif mode == "win" or mode == "big" or mode == "jack" then
                on = (i + ph) % 2 == 0
                if mode == "win" then r, g, b = 0.49, 1, 0.66
                elseif mode == "jack" then
                    if i % 3 == 0 then r, g, b = 1, 0.42, 0.84 elseif i % 3 == 1 then r, g, b = 0.42, 0.89, 1 end
                end
            end
            if on then PaintTex(t, r, g, b, 1) else PaintTex(t, 0.42, 0.36, 0.58, 0.45) end
        end
    end
    function SL.Frame()   -- couleur du cadre de la machine
        if SL.bon ~= (SV.on or false) then   -- mode BONUS : enseigne et machine passent au doré
            SL.bon = SV.on or false
            SL.neon:SetText(SV.on and "B O N U S" or "C A S I N O")
            local b = SV.on and SL.GOLD or SL.CYAN
            SL.neon:SetTextColor(SV.on and 1 or 0.85, SV.on and 0.95 or 0.98, SV.on and 0.80 or 1, 1)
            PaintTex(SL.neonG, b[1], b[2], b[3], 0.55)
        end
        local fx = SL.state == "idle" and SL.fx or nil
        local c = fx == "win" and TIERS.win[2] or (fx == "big" or fx == "jack") and TIERS.big[2] or fx == "lose" and { 0.36, 0.33, 0.32 }
            or DB.animations ~= false and (SL.state == "wait" and SL.PINK or SL.state == "show" and X.col) or SV.on and SL.GOLD or SL.CYAN
        SL.cab:SetBackdropBorderColor(c[1], c[2], c[3], 1); SL.cabT(c)
        SL.sideT((fx == "win" or fx == "big" or fx == "jack") and c or SL.PINK)
        for _, t in ipairs(SL.line) do t:SetColorTexture(c[1], c[2], c[3], fx and 1 or 0.45) end
        for _, t in ipairs(SL.sp.mk) do t:SetColorTexture(c[1], c[2], c[3], fx and 1 or 0.8) end
        local ray = fx == "jack" and 0.42 or fx == "big" and 0.24 or 0
        PaintTex(SL.ray, 1, 0.81, 0.29, ray); SL.ray:SetShown(ray > 0)
        local halo = fx == "jack" and 0.55 or fx == "big" and 0.4 or fx == "win" and 0.3 or 0
        local h = fx == "jack" and { 0.78, 0.49, 1 } or c
        PaintTex(SL.halo, h[1], h[2], h[3], halo)
    end
    function SL.Coins(n)
        for i = 1, n do
            local c = SL.coins[i]
            if not c then
                c = { t = SL.top:CreateTexture(nil, "OVERLAY") }
                c.t:SetTexture(MEDIA .. "sl_coin.tga"); c.t:SetSize(15, 15); SL.coins[i] = c
            end
            local a = math.random() * 2 * math.pi
            c.x, c.y, c.vx, c.vy = 0, 0, math.cos(a) * (60 + math.random() * 200), 120 + math.random() * 260
            c.life, c.wait = 0.8 + math.random() * 0.4, n > 12 and math.random() * 0.25 or 0
            c.t:Hide()
        end
    end
    function SL.StepCoins(dt)
        for _, c in ipairs(SL.coins) do
            if c.life then
                if c.wait > 0 then c.wait = c.wait - dt
                else
                    c.life = c.life - dt
                    if c.life <= 0 then c.life = nil; c.t:Hide()
                    else
                        c.vy = c.vy - 620 * dt; c.x, c.y = c.x + c.vx * dt, c.y + c.vy * dt
                        c.t:SetPoint("CENTER", SL.cab, "CENTER", c.x, c.y); c.t:SetAlpha(math.min(1, c.life * 2)); c.t:Show()
                    end
                end
            end
        end
    end

    function SL.Idle()   -- arrête tout sans résultat
        for i, r in ipairs(SL.reels) do r.mode, r.mark, r.target = nil, nil, nil; r.p = math.floor(r.p + 0.5); SL.Draw(r) end
        local sp = SL.sp
        sp.mode, sp.mark, sp.target, sp.p = nil, nil, nil, math.floor(sp.p + 0.5)
        SL.DrawStrip(); SL.Light(0)
        SL.state = "idle"
        X.Clear()
    end
    -- Valeur de l'objet : prix payé, sinon la meilleure vente possible (HV si l'objet se vend vraiment, ou marchand), nette elle aussi
    function SL.Base(e, paid)   -- paid : prix payé, ou false si l'objet n'a pas été acheté ; par défaut celui du tour en cours
        if paid == nil then paid = SL.paid end
        local ah, npc = e.ahOK and e.ah or 0, e.vendor or 0
        local base = paid or math.max(ah, npc)
        return base, paid and "paid" or base <= 0 and "none" or ah >= npc and "ah" or "npc"
    end
    -- Jeu 2 : la bande. Les compos défilent de droite à gauche et freinent dans le cadre du milieu
    function SL.DrawStrip()
        local sp = SL.sp
        if not sp.f then return end
        local b = math.floor(sp.p) - 3
        for c = b, b + 6 do
            local t = sp.t[c % 7 + 1]
            local id = SL.Mat(sp, c)
            if t.id ~= id then t.id = id; t:SetTexture(SL.Icon(id)) end
            t:SetPoint("CENTER", sp.f, "CENTER", (c - sp.p) * 110, 0)
            local hit = sp.mark and c == sp.target
            local z = hit and 68 + 12 * math.abs(math.sin(math.min(SL.since or 9, 1.5) * 2 * math.pi)) or 68
            t:SetSize(z, z); t:SetAlpha(sp.mark and not hit and 0.35 or 1)
        end
    end
    -- Jeu 1 : une case par compo possible, la lumière passe de l'une à l'autre
    function SL.Tiles(won, tier, q)
        local pool = SL.pool or {}
        local n = math.min(3, #pool)
        local at
        for i = 1, n do if won and pool[i][1] == won then at = i end end
        SL.nT = n
        for i, t in ipairs(SL.tl) do
            local l = pool[i]
            if won and not at and i == math.max(1, n) then l = { won, 0 }; at = i end   -- compo inattendue : montrée quand même
            t:SetShown(l and true or false)
            if l then
                t:SetPoint("CENTER", SL.tf, "CENTER", (i - (math.max(1, n) + 1) / 2) * 172, 0)
                t.icon:SetTexture(SL.Icon(l[1]))
                t.name:SetText(ItemName(l[1]))
                t.sub:SetText(won and at == i and "reçu : " .. (q or 1) or (string.format("%.1f", l[2]):gsub("%.0$", ""):gsub("%.", ",")) .. " %")
                t.id, t.pct = l[1], l[2]
                SL.Tile1(t, won and (at == i and (tier == "lose" and "lose" or (tier == "big" or tier == "jack") and "gold" or "win") or "dim") or nil)
            end
        end
    end
    function SL.Tile1(t, look)
        local bg, bo, al, gl = t.pct >= 50 and { 0.14, 0.155, 0.175 } or t.pct >= 10 and { 0.18, 0.165, 0.27 } or { 0.35, 0.24, 0.07 }, { 0.25, 0.27, 0.31 }, 1, 0
        local h = { 1, 0.75, 0.38 }
        if look == "on" then bo, gl = { 1, 0.95, 0.81 }, 0.55
        elseif look == "win" then bg, bo, h, gl = { 0.11, 0.35, 0.22 }, { 0.37, 0.88, 0.56 }, { 0.37, 0.88, 0.56 }, 0.5
        elseif look == "lose" then bg, bo = { 0.33, 0.14, 0.165 }, { 1, 0.48, 0.48 }
        elseif look == "gold" then bg, bo, h, gl = { 0.48, 0.33, 0.09 }, { 1, 0.84, 0.42 }, { 1, 0.81, 0.29 }, 0.6
        elseif look == "dim" then al = 0.3 end
        t:SetBackdropColor(bg[1], bg[2], bg[3], 1); t:SetBackdropBorderColor(bo[1], bo[2], bo[3], 1)
        PaintTex(t.glow, h[1], h[2], h[3], gl); t:SetAlpha(al)
        local z = (look == "win" or look == "gold") and 84 or 72
        t.icon:SetSize(z, z)
    end
    function SL.Light(i)   -- allume la case i (0 : aucune)
        SL.cur = i
        if SL.state ~= "idle" then SL.Sync(SL.tl[i] and SL.tl[i].id) end
        for k = 1, SL.nT or 0 do SL.Tile1(SL.tl[k], k == i and "on" or nil) end
    end
    -- Affiche le jeu choisi, et ses mini cases
    function SL.Game()
        local g = DB.slotGame
        if g ~= 1 and g ~= 2 then g = 3 end
        SL.g = g
        for _, r in ipairs(SL.reels) do r.f:SetShown(g == 3) end
        for _, t in ipairs(SL.line) do t:SetShown(g == 3) end
        SL.tf:SetShown(g == 1); SL.sp.f:SetShown(g == 2)
        for i, b in ipairs(SL.pk) do b:SetActive(i == g) end
        SL.pkT:SetText(SL.GAMES[g][1])
    end
    SL.GAMES = { { "Lumière", "Une case par compo possible. La lumière tourne et s'arrête sur la tienne." },
        { "Bande", "Les compos défilent et freinent dans le cadre. Une compo rare passe rarement." },
        { "Rouleaux", "Trois rouleaux qui s'arrêtent ensemble sur ta compo." } }
    function SL.Start(e)
        local b = BL.Open(e.id, e.link)
        SL.e, SL.paid, SL.since, SL.fx, SL.res, SL.t0 = e, b and b.price or nil, nil, nil, nil, GetTime()
        SL.c0, SL.c1, SL.k, SL.hold = nil, nil, 0, nil
        SL.state = "wait"
        for _, c in ipairs(SL.coins) do c.life = nil; c.t:Hide() end
        SL.SetItem(e, true)
        for _, r in ipairs(SL.reels) do r.mode, r.mark, r.target = "run", nil, nil end
        SL.sp.mode, SL.sp.mark, SL.sp.target, SL.nextL = "run", nil, nil, 0
        if SL.snd and StopSound then pcall(StopSound, SL.snd) end
        SL.snd = nil
        SL.Play("lever")
        X.col = SL.PINK
        SL.Refresh()
        X.Start(e)
    end
    -- Le jeu a donné le résultat (appelé par le bilan)
    function SL.Result(b, P)
        if SL.state ~= "wait" or not SL.e or b.id ~= SL.e.id then return end
        local got = b.got or {}
        if #got == 0 then SL.Idle(); SL.res = { "Résultat non lu", { 1, 0.7, 0.36 }, "Le Bilan garde quand même une trace de ce dez." }; return end
        local k, q, best = got[1][1], got[1][2], -1
        for _, g in ipairs(got) do
            local v = (GetAHPrice(g[1], "sell") or 0) * g[2] + (g[1] == 20725 and 1e9 or 0)
            if v > best then k, q, best = g[1], g[2], v end
        end
        local base, from = SL.Base(SL.e)
        local tier = SL.Tier(k, b.val, base, not SL.paid)
        SL.out = { k = k, q = q, got = got, val = b.val, tier = tier, gain = b.val and b.val - base or nil,
            base = base, from = from }
        SL.state, SL.t1 = "show", GetTime()
        -- les rouleaux s'arrêtent l'un après l'autre ; seul un gros lot fait attendre le dernier (1,7 s en tout). Un clic sur le bouton passe l'animation
        local big = tier == "big" or tier == "jack"
        for i, r in ipairs(SL.reels) do
            r.final, r.time = k, i == 1 and 0.3 or i == 2 and 0.6 or big and 1.7 or 0.95
            r.far = math.max(2, math.floor(SL.V * r.time / 2 + 0.5)); SL.Aim(r)
        end
        X.Snap(); SL.Refresh()
        SL.sp.final, SL.sp.far, SL.sp.time = k, 2, 0.6; SL.Aim(SL.sp)
        SL.nextL = 0
        if DB.animations == false or not SL.f:IsVisible() then SL.Finish() end
    end
    function SL.Aim(r)   -- commence à freiner vers la case finale
        r.p0, r.target = r.p, math.ceil(r.p) + r.far
        r.seq[r.target] = r.final
        r.el, r.mode = 0, "stop"
    end
    function SL.Brake(r, dt)   -- renvoie vrai quand la case finale est atteinte
        r.el = r.el + dt
        local u = math.min(1, r.el / r.time)
        r.p = r.p0 + (r.target - r.p0) * (1 - (1 - u) ^ 2)
        if u >= 1 then r.p, r.mode = r.target, nil; return true end
    end
    function SL.Finish()   -- dernière image : résultat affiché, compté, bouton rendu
        local o = SL.out
        if SL.state ~= "show" or not o then return end
        for _, r in ipairs(SL.reels) do r.p, r.mode, r.mark = r.target, nil, "hit" end
        SL.sp.p, SL.sp.mode, SL.sp.mark = SL.sp.target, nil, true
        SL.lit = true
        for _, r in ipairs(SL.reels) do if o.tier == "lose" and DB.animations ~= false then r.mark = "dim" end end
        SL.Tiles(o.k, o.tier, o.q)
        X.cxEnd = X.Cx()
        SL.state, SL.fx, SL.since, SL.out = "idle", o.tier, 0, nil
        local T, names = TIERS[o.tier], {}
        for _, g in ipairs(o.got) do names[#names + 1] = g[2] .. " × " .. ItemName(g[1]) end
        SL.res = { T[1] .. (o.gain and ("  " .. (o.gain > 0 and "+" or "") .. Money(o.gain)) or ""), T[2],
            table.concat(names, ", ") .. (o.val and string.format(" : %s à l'HV, %s après commission", Money(o.val / (1 - AHCut())), Money(o.val)) or " : prix inconnu"),
            o.from == "paid" and SL.e.name .. " payé " .. Money(o.base) or o.from == "ah" and string.format("%s : %s à l'HV, %s après commission", SL.e.name, Money(o.base / (1 - AHCut())), Money(o.base))
                or o.from == "npc" and SL.e.name .. " : " .. Money(o.base) .. " chez le marchand" or SL.e.name .. " : invendable, tout est gagné" }
        SL.n = SL.n + 1
        SL.from = SL.shown or SL.sum
        if o.gain then SL.sum = SL.sum + o.gain; SL.roll = 0; SL.best = math.max(SL.best or 0, o.gain); if o.gain > 0 then SL.wins = SL.wins + 1 end end
        table.insert(SL.hist, 1, { q = o.q, k = o.k, gain = o.gain, e = SL.e, text = table.concat(names, ", ") }); SL.hist[6] = nil
        SL.won, SL.hold = o.k, 2.6   -- la ligne gagnante reste allumée un instant dans « Ce que tu peux gagner »
        SL.last = SL.e
        SL.snd = SL.Play(o.tier == "small" and "even" or o.tier)
        X.End(o, T[4])
        for _, r in ipairs(SL.reels) do SL.Draw(r) end
        SL.DrawStrip()
        SL.Refresh()
    end
    function SL.Fail()
        if SL.state ~= "wait" then return end
        SL.Idle()
        SL.res = { "Interrompu", { 0.93, 0.94, 0.95 }, "Rien n'a été désenchanté." }
        SL.Refresh()
    end
    function SL.Salv()   -- barre du Récupérateur, relue chaque seconde
        local t, c, ready = SV.Status()
        SL.rb:SetShown(t and true or false)
        local off = t and 1 or 0
        if SL.off ~= off then SL.off = off; SL.Rows() end
        if not t then return end
        local left, wait = SV.Left(), SV.Wait()
        local show = ready and SL.state == "idle" and true or false
        SL.rt:SetText(SV.on and (left and "BONUS : environ " .. SV.Room(left) .. " dez" or "BONUS arcanique") or left and "Posé : rapproche-toi" or ready and "Récupérateur prêt" or wait > 0 and "Récupérateur" or "Récupérateur : va dehors")
        SL.rv:SetText(left and SV.Clock(left) or SV.on and "actif" or wait > 0 and (wait >= 60 and math.ceil(wait / 60) .. " min" or math.ceil(wait) .. " s") or "")
        SL.put:SetShown(show)
        local k = left and left / SV.LAST or SV.on and 1 or wait > 0 and 1 - math.min(1, wait / 3600) or 0
        SL.rf:SetWidth(math.max(1, k * 227)); SL.rf:SetShown(k > 0)
        if SV.on then PaintTex(SL.rf, 0.55, 0.40, 0.08, 1) elseif left then PaintTex(SL.rf, 0.55, 0.35, 0.12, 1) else PaintTex(SL.rf, 0.24, 0.27, 0.31, 1) end
        local g = ready and not SV.on
        SL.rb:SetBackdropColor(g and 0.10 or 0.09, g and 0.21 or 0.11, g and 0.15 or 0.17, 1)
    end
    function SL.Rows()   -- cache les blocs qui dépasseraient en bas quand la fenêtre est petite
        local H = SL.host:GetHeight() or 0
        local h = H - (SL.off == 1 and 34 or 0)
        SL.pay:SetShown(h >= 294); SL.hsF:SetShown(h >= 368); SL.nxF:SetShown(h >= 426)
        if H > 40 and H ~= SL.bh then   -- ampoules réparties sur tout le tour du cadre
            SL.bh = H
            local W, n = 275, 0
            local function Put(x, y) n = n + 1; SL.sb[n]:SetPoint("CENTER", SL.host, "TOPLEFT", x, -y) end
            for i = 0, 7 do Put(9 + (W - 18) * i / 7, 9) end
            for i = 1, 16 do Put(W - 9, 9 + (H - 18) * i / 17) end
            for i = 7, 0, -1 do Put(9 + (W - 18) * i / 7, H - 9) end
            for i = 16, 1, -1 do Put(9, 9 + (H - 18) * i / 17) end
        end
    end
    -- Montant court pour les petites cases : une seule unité
    function SL.Short(v)
        local a = math.abs(v)
        local t = a >= 99950 and math.floor(a / 10000 + 0.5) .. COIN_G or a >= 9950 and (string.format("%.1f", a / 10000):gsub("%.0$", ""):gsub("%.", ",")) .. COIN_G
            or a >= 100 and math.floor(a / 100 + 0.5) .. COIN_S or math.floor(a + 0.5) .. COIN_C
        return (v > 0 and "|cff5fe08f+" or v < 0 and "|cffff7b7b-" or "|cffeef0f2") .. t .. "|r"
    end
    function SL.Gain(v) return (v > 0 and "|cff5fe08f+" or v < 0 and "|cffff7b7b" or "|cffeef0f2") .. Money(v) .. "|r" end
    -- « Ce que tu peux gagner » : chaque résultat possible de l'objet, sa chance, et ce qu'il rapporterait
    function SL.Pay(e, paid, won)
        SL.payH:SetText(won and "TU AS REÇU" or "CE QUE TU PEUX GAGNER")
        local lots = {}
        for _, l in ipairs(e and e.lots or {}) do lots[#lots + 1] = l end
        table.sort(lots, function(a, b) if a[3] ~= b[3] then return a[3] > b[3] end return a[1] < b[1] end)
        local base = e and SL.Base(e, paid or false) or 0
        local h, known = won and SL.hist[1], false
        for _, l in ipairs(lots) do if l[1] == won then known = true end end
        if won and h and not known then table.insert(lots, 1, { won, 1, 0 }) end   -- résultat hors de la table : montré quand même
        for i, r in ipairs(SL.pr) do
            local l = lots[i]
            r:SetShown(l and true or i == 1)
            r.icon:SetShown(l and true or false); r.edge:SetShown(l and true or false)
            r.id, r.on = l and l[1] or nil, nil
            r.glow:SetAlpha(0)
            if l then
                local pct = l[3]
                local q = l[2] == 0 and 1 or l[2] / math.max(0.0001, pct / 100)
                local v = GetAHPrice(l[1], "sell")
                local kind = pct >= 50 and 1 or pct >= 10 and 2 or 3
                local hit = won == l[1]
                r.icon:SetTexture(SL.Icon(l[1]))
                r.name:SetText(ItemName(l[1]))
                r.sub:SetText((string.format("%.1f", pct):gsub("%.0$", ""):gsub("%.", ",")) .. " %  ·  " ..
                    (math.abs(q - 1) < 0.05 and "1" or "environ " .. (string.format("%.1f", q):gsub("%.0$", ""):gsub("%.", ","))))
                r.val:SetText(v and SL.Gain(Net(v * q) - base) or "|cffadb5c2?|r")
                if hit and h then r.sub:SetText("reçu : " .. h.q); r.val:SetText(h.gain and SL.Gain(h.gain) or "|cffadb5c2?|r") end
                r.bg = kind == 1 and { 0.10, 0.085, 0.145, 1 } or kind == 2 and { 0.16, 0.11, 0.27, 1 } or { 0.33, 0.20, 0.08, 1 }
                r.bo = kind == 3 and { 0.72, 0.51, 0.17, 1 } or { 0.29, 0.23, 0.42, 1 }
                if hit and h and (h.gain or 0) < 0 then r.bg, r.bo = { 0.33, 0.10, 0.14, 1 }, { 1, 0.48, 0.48, 1 }
                elseif hit then r.bg, r.bo = { 0.50, 0.35, 0.09, 1 }, { 1, 0.95, 0.77, 1 }; SL.hot = r end
                r:SetBackdropColor(unpack(r.bg)); r:SetBackdropBorderColor(unpack(r.bo))
                r:SetAlpha(won and not hit and 0.45 or 1)
            elseif i == 1 then
                r.name:SetText(e and "Résultat inconnu" or "Aucun objet"); r.sub:SetText(e and "pour ce niveau d'objet" or "à désenchanter"); r.val:SetText("")
                r:SetBackdropColor(0.15, 0.17, 0.19, 1); r:SetBackdropBorderColor(0.25, 0.27, 0.31, 1); r:SetAlpha(1)
            end
        end
    end
    function SL.Total()
        local s = SL.shown or 0
        SetFontSafe(SL.total, math.abs(SL.sum) >= 1000000 and 21 or 28, "")
        SL.total:SetText(SL.n == 0 and "À toi !" or (s > 0 and "+" or "") .. Money(s))
        if SL.sum < 0 then SL.total:SetTextColor(1, 0.56, 0.64, 1); PaintTex(SL.totG, 1, 0.18, 0.33, 0.34)
        else SL.total:SetTextColor(0.49, 0.95, 1, 1); PaintTex(SL.totG, 0.16, 0.84, 1, 0.34) end
    end
    function SL.Side(list)   -- remplit la colonne de droite
        if not SL.roll then SL.shown = SL.sum end
        SL.Total()
        SL.count:SetText(SL.n == 0 and "gain de la session" or string.format("%d dez, %d gagnant%s", SL.n, SL.wins, SL.wins > 1 and "s" or ""))
        SL.bestT:SetText((SL.best or 0) > 0 and "|cffffe27a+" .. Money(SL.best) .. "|r" or "|cff9a93b0aucun|r")
        local e = list[1]
        if SL.state ~= "idle" then SL.Pay(SL.e, SL.paid)
        elseif SL.hold and SL.e then SL.Pay(SL.e, SL.paid, SL.won)
        else local o = e and BL.Open(e.id, e.link); SL.Pay(e, o and o.price) end
        for i, t in ipairs(SL.hs) do
            local h = SL.hist[i]
            t.h = h; t:SetShown(h and true or false)
            if h then
                local g = h.gain or 0
                t.icon:SetTexture(SL.Icon(h.k))
                if g > 0 then t.edge:SetColorTexture(0.25, 0.81, 0.47, 1) elseif g < 0 then t.edge:SetColorTexture(0.88, 0.35, 0.35, 1) else t.edge:SetColorTexture(0.45, 0.48, 0.53, 1) end
                t.val:SetText(h.gain and SL.Short(h.gain) or "|cffadb5c2?|r")
            end
        end
        SL.hs0:SetShown(#SL.hist == 0)
        for i, t in ipairs(SL.nx) do
            local x = list[i + 1]
            t.entry = x; t:SetShown(x and true or false)
            if x then
                t.icon:SetTexture(x.icon)
                if x.q == 3 then t.edge:SetColorTexture(0.18, 0.53, 0.90, 1) else t.edge:SetColorTexture(0.12, 0.77, 0.05, 1) end
            end
        end
        SL.more:SetText(#list <= 1 and "" or #list > 5 and "+ " .. #list - 5 or ""); SL.nx0:SetShown(#list <= 1)
    end
    function SL.Sync(id)   -- la ligne de la compo qui passe s'allume dans « Ce que tu peux gagner »
        for _, r in ipairs(SL.pr) do
            if r.id then
                local on = r.id == id
                if on ~= r.on then
                    r.on = on
                    r:SetBackdropColor(unpack(on and { 0.29, 0.22, 0.10, 1 } or r.bg)); r:SetBackdropBorderColor(unpack(on and { 1, 0.89, 0.48, 1 } or r.bo))
                end
            end
        end
    end
    function SL.Roll(dt)   -- les chiffres du gain défilent jusqu'au nouveau total, puis la ligne gagnante clignote
        if SL.roll then
            SL.roll = SL.roll + dt / 0.6
            local u = math.min(1, SL.roll)
            SL.shown = SL.from + (SL.sum - SL.from) * (1 - (1 - u) ^ 3)
            if u >= 1 or DB.animations == false then SL.shown, SL.roll = SL.sum, nil end
            SL.Total()
        end
        local r = SL.hot
        if r then
            local a = SL.hold and SL.hold > 1.4 and DB.animations ~= false and 0.25 + 0.35 * math.abs(math.sin(SL.hold * 7)) or 0
            PaintTex(r.glow, 1, 0.85, 0.40, a)
            if a == 0 then SL.hot = nil end
        end
    end
    function SL.Tick(dt)
        if GetTime() - (SL.sv or 0) > 0.5 then SL.sv = GetTime(); SL.Salv(); if SL.bon ~= (SV.on or false) then SL.Refresh() end end
        dt = math.min(dt, 0.1)
        SL.Roll(dt)
        SL.Cast()
        SL.Bulbs()
        SL.StepCoins(dt)
        X.Step(dt)
        if SL.ray:IsShown() and SL.ray.SetRotation then SL.ang = (SL.ang or 0) + dt * 0.45; SL.ray:SetRotation(SL.ang) end
        local now = GetTime()
        if SL.state == "idle" then
            if SL.hold then
                SL.hold = SL.hold - dt
                if SL.hold <= 0 then SL.hold = nil; SL.Side(SL.list or {}); if SL.list and SL.list[1] then SL.SetItem(SL.list[1]) end end
            end
            if SL.since and SL.since < 1.6 then
                SL.since = SL.since + dt
                if SL.g == 3 then for _, r in ipairs(SL.reels) do SL.Draw(r) end elseif SL.g == 2 then SL.DrawStrip() end
            end
            return
        end
        if SL.state == "wait" and (now - SL.t0 > 15 or now - SL.t0 > 2 and not BL.cur and not (UnitCastingInfo and UnitCastingInfo("player"))) then SL.Fail(); return end
        local show = SL.state == "show"
        local function Tock(gap) if now - (SL.tk or 0) > gap then SL.tk = now; SL.Play("tick") end end
        if SL.g == 1 then
            if now >= (SL.nextL or 0) then
                local n = math.max(1, SL.nT or 1)
                SL.nextL = now + (show and 0.06 or 0.13)
                SL.Light(n == 1 and ((SL.cur or 0) == 1 and 0 or 1) or (SL.cur or 0) % n + 1)   -- une seule compo : la case clignote
                Tock(0.05)
                local t = SL.tl[SL.cur]
                if show and (t and t.id == SL.out.k or now - SL.t1 > 0.25) then SL.Play("stop3"); X.Hit(0); SL.Finish() end
            end
            return
        end
        if SL.g == 2 then
            local sp, was = SL.sp, math.floor(SL.sp.p + 0.5)
            if sp.mode == "run" then sp.p = sp.p + 9 * dt
            elseif sp.mode == "stop" and SL.Brake(sp, dt) then SL.DrawStrip(); SL.Play("stop3"); X.Hit(0); SL.Finish(); return end
            if math.floor(sp.p + 0.5) ~= was then Tock(0.055); SL.Sync(sp.seq[math.floor(sp.p + 0.5)]) end
            SL.DrawStrip()
            return
        end
        local moving = false
        for i, r in ipairs(SL.reels) do
            local was = math.floor(r.p + 0.5)
            if r.mode == "run" then r.p = r.p + SL.V * dt; moving = true
            elseif r.mode == "stop" then
                if SL.Brake(r, dt) then SL.Play("stop" .. i); X.Hit(i) else moving = true end
            end
            if math.floor(r.p + 0.5) ~= was then Tock(0.055); if i == 1 then SL.Sync(r.seq[math.floor(r.p + 0.5)]) end end
            SL.Draw(r)
        end
        if not moving and show then SL.Finish() end
    end

    -- Le bouton « Lancer » sert de barre de sort : il se remplit pendant le désenchantement
    function SL.Cast()
        local b = SL.go
        if SL.state ~= "wait" then
            if b.casting then b.casting = false; b.fill:Hide(); b.spark:Hide(); b:SetActive(true) end
            return
        end
        if not b.casting then b.casting = true; b:SetBackdropColor(unpack(C.panel)); b.fill:Show(); b.spark:Show() end
        local t0, t1 = SL.t0, SL.t0 + 3
        if UnitCastingInfo then
            local _, _, _, a, z = UnitCastingInfo("player")
            if type(a) == "number" and type(z) == "number" and not (issecretvalue and (issecretvalue(a) or issecretvalue(z))) then SL.c0, SL.c1 = a / 1000, z / 1000 end
        end
        if SL.c0 and SL.c1 > SL.c0 then t0, t1 = SL.c0, SL.c1 end
        local now = GetTime()
        local k = math.max(0, math.min(1, (now - t0) / (t1 - t0)))
        SL.k = k
        X.Charge(k)
        b.fill:SetWidth(math.max(1, k * 552)); b.spark:SetPoint("CENTER", b, "LEFT", 4 + k * 552, 0)
        b.text:SetText(k < 1 and string.format("Désenchantement  %s s", (string.format("%.1f", t1 - now):gsub("%.", ","))) or "Résultat...")
    end
    function SL.Pre(b)
        b.skip = nil
        if SL.state == "idle" then b.free = DB.slotFree; PreDez(b); return end
        b:SetAttribute("type", nil); b.fired = false
        b.skip = SL.state == "show"
    end
    function SL.Post(b)
        local fired, e = b.fired, b.entry
        if b.skip then
            b.skip = nil
            SL.Finish()
            state.deLock = GetTime() + 0.5   -- un double clic ne doit pas lancer l'objet suivant
            return
        end
        if SL.state ~= "idle" then b:SetAttribute("type", nil); return end
        PostDez(b)
        if fired and e then SL.Start(e) end
    end
    function SL.Fit()   -- la machine s'adapte à la taille de la fenêtre
        local w, h = SL.left:GetWidth() or 0, SL.left:GetHeight() or 0
        local s = math.min(w / 560, h / 428, 1.3)
        SL.small:SetShown(s < 0.5); SL.m:SetShown(s >= 0.5)
        SL.m:SetScale(math.max(0.5, s))
        SL.Rows()
    end
    function SL.Refresh()
        if not SL.f then return end
        SL.Salv(); SL.Frame(); SL.Bulbs(true)
        local list = SL.state == "idle" and SL.Items() or SL.list or {}
        SL.list = list
        local b, nxt = SL.go, list[1]
        if SL.state == "idle" then
            if b.entry and nxt and (b.entry.link ~= nxt.link or b.entry.bag ~= nxt.bag or b.entry.slot ~= nxt.slot) then
                state.deLock = math.max(state.deLock or 0, GetTime() + 0.5)
            end
            b.entry = nxt
        end
        b.text:SetText(SL.state == "wait" and "Désenchantement..." or SL.state == "show" and "Passer l'animation" or nxt and "Lancer : " .. nxt.name or DB.slotFree and "Aucun objet à désenchanter" or "Aucun objet rentable à désenchanter")
        b:SetAlpha(not nxt and SL.state == "idle" and 0.5 or 1)
        SL.Cast()
        local e = SL.state ~= "idle" and SL.e or nxt
        SL.ign:SetShown(SL.state == "idle" and e and true or false)
        SL.Game()
        if SL.state == "idle" and not SL.hold then SL.SetItem(nxt) end
        for _, k in ipairs(SL.pk) do k:SetAlpha(SL.state == "idle" and 1 or 0.45) end
        if e then
            local paid = SL.paid
            if SL.state == "idle" then local o = BL.Open(e.id, e.link); paid = o and o.price end
            SL.item:SetText("|T" .. tostring(e.icon) .. ":18:18:0:0:64:64:5:59:5:59|t  |c" .. QHex(e.q) .. e.name .. "|r   |cff8b919c" ..
                (paid and "payé " .. Money(paid) or "dez moyen " .. Money(e.de)) .. "|r" ..
                (SL.state == "idle" and (e.verdict == "ah" or e.verdict == "vendor") and e.gain and "   |cffffb35cvendu : " .. Money(e.de - e.gain) .. "|r" or ""))
            SL.ign:SetPoint("LEFT", SL.item, "CENTER", math.min(275, (SL.item:GetStringWidth() or 0) / 2) + 5, 0)
        else SL.item:SetText("") end
        local R = SL.state == "idle" and SL.res
        SL.r1:SetText(R and R[1] or ""); SL.r2:SetText(R and R[3] or ""); SL.r3:SetText(R and R[4] or "")
        if R then SL.r1:SetTextColor(R[2][1], R[2][2], R[2][3], 1) end
        SL.Side(list)
        dv.info:SetText(DB.slotFree and string.format("%d objet%s, rentable%s ou non", #list, #list > 1 and "s" or "", #list > 1 and "s" or "")
            or string.format("%d objet%s rentable%s à dez", #list, #list > 1 and "s" or "", #list > 1 and "s" or ""))
    end
    function SL.Tile(parent, x, y)   -- case carrée : icône dans un cadre de couleur
        local t = CreateFrame("Frame", nil, parent); t:SetSize(34, 34); t:SetPoint("TOPLEFT", x, -y); t:EnableMouse(true)
        t.edge = t:CreateTexture(nil, "BACKGROUND"); t.edge:SetAllPoints(); t.edge:SetColorTexture(0.29, 0.31, 0.34, 1)
        t.icon = t:CreateTexture(nil, "ARTWORK"); t.icon:SetPoint("TOPLEFT", 2, -2); t.icon:SetPoint("BOTTOMRIGHT", -2, 2); t.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        t:SetScript("OnLeave", function() EtchebestCookMasterTip:Hide() end)
        t:Hide()
        return t
    end
    function SL.BuildGames(f, bf)   -- jeux 1 et 2 dans la machine, et mini cases à gauche pour choisir
        local lv = bf:GetFrameLevel() + 1
        local tf = CreateFrame("Frame", nil, SL.cab); tf:SetPoint("TOPLEFT", 26, -26); tf:SetPoint("BOTTOMRIGHT", -26, 26); tf:SetFrameLevel(lv); SL.tf = tf
        local bg = tf:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0.055, 0.06, 0.07, 1)
        for i = 1, 3 do
            local t = CreateFrame("Frame", nil, tf, "BackdropTemplate"); t:SetSize(164, 182); t:SetFrameLevel(lv + 1); t:SetPoint("CENTER")
            Skin(t, { 0.14, 0.155, 0.175, 1 }, { 0.25, 0.27, 0.31, 1 })
            t.glow = t:CreateTexture(nil, "ARTWORK"); t.glow:SetTexture(MEDIA .. "sl_halo.tga"); t.glow:SetPoint("TOPLEFT", 3, -3); t.glow:SetPoint("BOTTOMRIGHT", -3, 3); t.glow:SetAlpha(0)
            t.icon = t:CreateTexture(nil, "ARTWORK", nil, 2); t.icon:SetSize(72, 72); t.icon:SetPoint("CENTER", 0, 26); t.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            t.name = Label(t, 13, C.text, "CENTER"); t.name:SetPoint("TOP", 0, -118); t.name:SetWidth(150); t.name:SetHeight(32)
            t.sub = Label(t, 13, { 0.84, 0.85, 0.88, 1 }, "CENTER"); t.sub:SetPoint("BOTTOM", 0, 12)
            t.pct = 100
            SL.tl[i] = t
        end
        local sp = SL.sp
        local w = CreateFrame("Frame", nil, SL.cab); w:SetPoint("TOPLEFT", 26, -26); w:SetPoint("BOTTOMRIGHT", -26, 26); w:SetFrameLevel(lv); sp.f = w
        if w.SetClipsChildren then w:SetClipsChildren(true) end
        local b2 = w:CreateTexture(nil, "BACKGROUND"); b2:SetAllPoints(); b2:SetColorTexture(0.055, 0.06, 0.07, 1)
        for k = 1, 7 do sp.t[k] = w:CreateTexture(nil, "ARTWORK"); sp.t[k]:SetSize(68, 68); sp.t[k]:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
        for i = 0, 17 do   -- les bords se fondent dans le noir
            for k = 1, 2 do
                local t = w:CreateTexture(nil, "OVERLAY"); t:SetColorTexture(0.055, 0.06, 0.07, 1); t:SetWidth(8); t:SetAlpha(1 - i / 18)
                t:SetPoint(k == 1 and "TOPLEFT" or "TOPRIGHT", k == 1 and i * 8 or -i * 8, 0); t:SetPoint(k == 1 and "BOTTOMLEFT" or "BOTTOMRIGHT", k == 1 and i * 8 or -i * 8, 0)
            end
        end
        sp.mk = {}
        for k, a in ipairs({ { "TOP", 0, 116, 3 }, { "BOTTOM", 0, 116, 3 }, { "CENTER", -58, 3, 198 }, { "CENTER", 58, 3, 198 } }) do
            local t = w:CreateTexture(nil, "OVERLAY", nil, 2); t:SetSize(a[3], a[4]); t:SetPoint(a[1], a[2], 0); sp.mk[k] = t
        end
        -- mini cases
        local pk = CreateFrame("Frame", nil, f); pk:SetSize(55, 202); pk:SetPoint("LEFT", 0, 13)
        for i = 1, 3 do
            local b = FlatButton(pk, 55, 55, ""); SL.Pink(b); b:SetPoint("TOPLEFT", 0, -(i - 1) * 63); SL.pk[i] = b
            local function Box(x, y, bw, h, r, g, bl, a, tex, sub)
                local t = b:CreateTexture(nil, "ARTWORK", nil, sub or 0)
                t:SetSize(bw, h); t:SetPoint("CENTER", x, y)
                if tex then t:SetTexture(MEDIA .. tex); PaintTex(t, r, g, bl, a or 1) else t:SetColorTexture(r, g, bl, a or 1) end
            end
            if i == 1 then
                Box(-14, 0, 11, 19, 0.36, 0.38, 0.42); Box(14, 0, 11, 19, 0.36, 0.38, 0.42)
                Box(0, 0, 34, 40, 1, 0.7, 0.3, 0.7, "sl_halo.tga"); Box(0, 0, 13, 23, 1, 0.84, 0.42, 1, nil, 1)
            elseif i == 2 then
                Box(-18, 0, 9, 9, 0.36, 0.38, 0.42, 1, "circle.tga"); Box(18, 0, 9, 9, 0.36, 0.38, 0.42, 1, "circle.tga"); Box(0, 0, 13, 13, 0.66, 0.52, 1, 1, "circle.tga")
                Box(0, 11, 23, 2, 1, 0.31, 0.69); Box(0, -11, 23, 2, 1, 0.31, 0.69); Box(-11, 0, 2, 23, 1, 0.31, 0.69); Box(11, 0, 2, 23, 1, 0.31, 0.69)
            else
                for k = -1, 1 do
                    Box(k * 14, 0, 11, 34, 0.13, 0.14, 0.16)
                    Box(k * 14, 0, 9, 9, 0.56, 0.82, 1, 1, "circle.tga", 1); Box(k * 14, 12, 5, 5, 0.42, 0.44, 0.47, 1, "circle.tga", 1); Box(k * 14, -12, 5, 5, 0.42, 0.44, 0.47, 1, "circle.tga", 1)
                end
                Box(0, 7, 43, 1, 1, 0.31, 0.69, 1, nil, 2); Box(0, -7, 43, 1, 1, 0.31, 0.69, 1, nil, 2)
            end
            b:SetScript("OnClick", function()
                if SL.state ~= "idle" or DB.slotGame == i then return end   -- pas de changement en plein tirage
                DB.slotGame = i
                SL.fx, SL.hold, SL.since = nil, nil, nil
                for _, r in ipairs(SL.reels) do r.mark = nil; SL.Draw(r) end
                SL.sp.mark = nil; SL.DrawStrip()
                SL.lit = true
                SL.Refresh()
            end)
            b:HookScript("OnEnter", function(self)
                local T = EtchebestCookMasterTip
                T:SetOwner(self, "ANCHOR_RIGHT"); T:AddLine(SL.GAMES[i][1], 1, 1, 1); T:AddLine(SL.GAMES[i][2], 0.8, 0.8, 0.8, true)
                if SL.state ~= "idle" then T:AddLine("Attends la fin du tirage pour changer.", 1, 0.7, 0.36, true) end
                T:Show()
            end)
            b:HookScript("OnLeave", function() EtchebestCookMasterTip:Hide() end)
        end
        SL.pkT = Label(pk, 11, { 1, 0.84, 0.54, 1 }, "CENTER"); SL.pkT:SetPoint("TOP", 0, -189)
    end
    function SL.Wall(f)   -- mur de briques sombre derrière les néons
        local w = CreateFrame("Frame", nil, f); SL.wallF = w; w:SetPoint("TOPLEFT", -11, 11); w:SetPoint("BOTTOMRIGHT", 11, -11); w:SetFrameLevel(f:GetFrameLevel())
        if w.SetClipsChildren then w:SetClipsChildren(true) end
        local b = w:CreateTexture(nil, "BACKGROUND"); b:SetAllPoints(); b:SetColorTexture(0.095, 0.075, 0.14, 1)
        for i = 0, 44 do
            local t = w:CreateTexture(nil, "BORDER"); t:SetColorTexture(0.04, 0.03, 0.065, 1); t:SetHeight(1); t:SetPoint("TOPLEFT", 0, -21 * (i + 1)); t:SetPoint("TOPRIGHT", 0, -21 * (i + 1))
        end
        for i = 1, 28 do   -- joints décalés d'une rangée sur deux
            for k = 0, 1 do
                for j = k, 43, 4 do
                    local t = w:CreateTexture(nil, "BORDER"); t:SetColorTexture(0.04, 0.03, 0.065, 1); t:SetSize(1, 21); t:SetPoint("TOPLEFT", i * 55 - k * 27, -21 * j)
                end
            end
        end
    end
    function SL.BuildSide(f)   -- colonne de droite : écran du gain, table des gains, derniers tirages, à suivre, Récupérateur
        local host = CreateFrame("Frame", nil, f); host:SetPoint("TOPRIGHT"); host:SetPoint("BOTTOMRIGHT"); host:SetWidth(275); SL.host = host
        local hb = host:CreateTexture(nil, "BACKGROUND"); hb:SetAllPoints(); hb:SetColorTexture(0.05, 0.04, 0.086, 0.94)
        SL.sideT = SL.Tube(host)
        local side = CreateFrame("Frame", nil, host); side:SetPoint("TOPLEFT", 21, -18); side:SetPoint("BOTTOMRIGHT", -21, 18)
        local GOLD = { 0.49, 0.95, 1, 1 }
        local function Block(y, h, title)
            local b = CreateFrame("Frame", nil, side); b:SetPoint("TOPLEFT", 0, -y); b:SetSize(233, h)
            b.title = Label(b, 11, GOLD, "LEFT"); b.title:SetPoint("TOPLEFT"); b.title:SetText(title)
            return b
        end
        -- enseigne et écran du gain
        local sg = host:CreateTexture(nil, "ARTWORK"); sg:SetTexture(MEDIA .. "sl_halo.tga"); sg:SetPoint("TOP", 0, -4); sg:SetSize(240, 56); PaintTex(sg, 1, 0.31, 0.69, 0.6)
        local st = Label(side, 21, { 1, 0.86, 0.95, 1 }, "CENTER"); st:SetPoint("TOP", 0, -2); st:SetText("T E S   G A I N S")
        local mar = CreateFrame("Frame", nil, side, "BackdropTemplate"); mar:SetSize(233, 66); mar:SetPoint("TOPLEFT", 0, -30)
        Skin(mar, { 0.027, 0.02, 0.047, 1 }, { 0.16, 0.84, 1, 1 })
        SL.totG = mar:CreateTexture(nil, "ARTWORK"); SL.totG:SetTexture(MEDIA .. "sl_halo.tga"); SL.totG:SetPoint("TOPLEFT", 3, -3); SL.totG:SetPoint("BOTTOMRIGHT", -3, 3)
        SL.total = Label(mar, 28, GOLD, "CENTER"); SL.total:SetPoint("CENTER", 0, 9)
        SL.count = Label(mar, 11, C.chalk, "CENTER"); SL.count:SetPoint("CENTER", 0, -18)
        local bl = Label(side, 11, C.chalk, "LEFT"); bl:SetPoint("TOPLEFT", 2, -102); bl:SetText("Meilleur coup")
        SL.bestT = Label(side, 11, C.text, "RIGHT"); SL.bestT:SetPoint("TOPRIGHT", -2, -102)
        for i = 1, 48 do
            local t = host:CreateTexture(nil, "OVERLAY"); t:SetTexture(MEDIA .. "sl_bulb.tga"); t:SetSize(17, 17); t:SetPoint("CENTER", host, "TOPLEFT", 9, -9)
            SL.sb[i] = t
        end
        -- table des gains
        local pay = Block(126, 132, ""); SL.pay, SL.payH, SL.pr = pay, pay.title, {}
        for i = 1, 3 do
            local r = CreateFrame("Frame", nil, pay, "BackdropTemplate"); r:SetSize(233, 36); r:SetPoint("TOPLEFT", 0, -16 - (i - 1) * 39)
            Skin(r, { 0.10, 0.085, 0.145, 1 }, { 0.29, 0.23, 0.42, 1 })
            r.glow = r:CreateTexture(nil, "BACKGROUND", nil, 3); r.glow:SetTexture(MEDIA .. "sl_halo.tga"); r.glow:SetPoint("TOPLEFT", 3, -3); r.glow:SetPoint("BOTTOMRIGHT", -3, 3); r.glow:SetAlpha(0)
            r.edge = r:CreateTexture(nil, "ARTWORK"); r.edge:SetColorTexture(0.29, 0.31, 0.34, 1); r.edge:SetSize(28, 28); r.edge:SetPoint("LEFT", 5, 0)
            r.icon = r:CreateTexture(nil, "ARTWORK", nil, 1); r.icon:SetSize(26, 26); r.icon:SetPoint("CENTER", r.edge); r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            r.val = Label(r, 12, C.text, "RIGHT"); r.val:SetPoint("RIGHT", -8, 0)
            r.name = Label(r, 12, C.text, "LEFT"); r.name:SetWordWrap(false); r.name:SetPoint("TOPLEFT", 40, -5); r.name:SetPoint("RIGHT", r.val, "LEFT", -5, 0)
            r.sub = Label(r, 10, { 0.80, 0.82, 0.86, 1 }, "LEFT"); r.sub:SetPoint("TOPLEFT", 40, -21)
            SL.pr[i] = r
        end
        -- derniers tirages et objets suivants
        SL.hsF, SL.nxF, SL.hs, SL.nx = Block(264, 68, "DERNIERS TIRAGES"), Block(338, 52, "À SUIVRE"), {}, {}
        for i = 1, 5 do
            local t = SL.Tile(SL.hsF, (i - 1) * 49.75, 16)
            t.val = Label(t, 11, C.text, "CENTER"); t.val:SetPoint("TOP", t, "BOTTOM", 0, -3)
            t:SetScript("OnEnter", function(self)
                local h, T = self.h, EtchebestCookMasterTip
                if not h then return end
                T:SetOwner(self, "ANCHOR_LEFT"); T:AddLine("|c" .. QHex(h.e.q) .. h.e.name .. "|r"); T:AddLine(h.text, 1, 1, 1, true)
                if h.gain then T:AddDoubleLine(h.gain < 0 and "Perdu" or "Gagné", SL.Gain(h.gain), 0.7, 0.7, 0.7, 1, 1, 1) end
                T:Show()
            end)
            SL.hs[i] = t
        end
        for i = 1, 4 do
            SL.nx[i] = SL.Tile(SL.nxF, (i - 1) * 49.75, 16)
            SL.nx[i]:SetScript("OnEnter", RowTip)
        end
        SL.hs0 = Label(SL.hsF, 11, C.muted, "LEFT"); SL.hs0:SetPoint("TOPLEFT", 0, -20); SL.hs0:SetText("Aucun pour l'instant")
        SL.nx0 = Label(SL.nxF, 11, C.muted, "LEFT"); SL.nx0:SetPoint("TOPLEFT", 0, -20); SL.nx0:SetText("Aucun autre objet")
        SL.more = Label(SL.nxF, 12, C.chalk, "CENTER"); SL.more:SetPoint("CENTER", SL.nxF, "TOPLEFT", 214, -33)
        -- Récupérateur arcanique : une barre en bas
        local rb = CreateFrame("Frame", nil, side, "BackdropTemplate"); rb:SetSize(233, 29); rb:SetPoint("BOTTOMLEFT"); rb:EnableMouse(true); rb:Hide(); SL.rb = rb
        Skin(rb, { 0.09, 0.11, 0.17, 1 }, { 0.29, 0.23, 0.42, 1 })
        SL.rf = rb:CreateTexture(nil, "ARTWORK"); SL.rf:SetTexture(FLAT); SL.rf:SetPoint("LEFT", 3, 0); SL.rf:SetSize(1, 23)
        SL.rt = Label(rb, 12, C.text, "LEFT"); SL.rt:SetPoint("LEFT", 10, 0); SL.rt:SetWordWrap(false)
        SL.rv = Label(rb, 12, C.text, "RIGHT"); SL.rv:SetPoint("RIGHT", -10, 0)
        local put = FlatButton(rb, 55, 21, "Poser", "InsecureActionButtonTemplate"); SL.Pink(put); put:SetPoint("RIGHT", -4, 0); put:Hide(); SL.put = put
        put:RegisterForClicks("LeftButtonUp"); put:SetAttribute("useOnKeyDown", false)
        put:SetAttribute("type", "item"); put:SetAttribute("item", "item:" .. SV.ITEM); put:SetActive(true)
        rb:SetScript("OnEnter", function(self)
            local T = EtchebestCookMasterTip
            T:SetOwner(self, "ANCHOR_LEFT"); T:AddLine(SV.Name(), 1, 1, 1)
            T:AddLine("Pendant 15 minutes, les objets verts donnent en moyenne une demi-compo de plus. Chiffre relevé par des joueurs, pas par Blizzard. Aucun effet connu sur les bleus et les violets.", 0.8, 0.8, 0.8, true)
            T:AddLine("À poser dehors, hors combat, à côté d'un feu de camp.", 0.8, 0.8, 0.8, true)
            local st = SV.Status(); if st then T:AddLine(st, 0.55, 0.72, 1, true) end
            local left = SV.Left()
            if left or not SV.on then
                T:AddDoubleLine(left and "Dez possibles avant la fin" or "Dez possibles en 15 minutes", "environ " .. SV.Room(left or SV.LAST), 0.8, 0.8, 0.8, 1, 1, 1)
                T:AddDoubleLine("Verts dans tes sacs", tostring(SV.Greens()), 0.8, 0.8, 0.8, 0.12, 1, 0)
                T:AddDoubleLine("Ton rythme", (string.format("%.1f", DB.dezPace or 5):gsub("%.", ",")) .. " s par dez", 0.8, 0.8, 0.8, 1, 1, 1)
            else T:AddLine("Posé par un autre joueur : temps restant inconnu, impossible d'estimer le nombre de dez.", 1, 0.7, 0.36, true) end
            local a, x = SV.Stats(true); local b, y = SV.Stats(false)
            if a + b > 0 then
                T:AddLine(" "); T:AddLine("Tes verts, par rapport à la normale", AR())
                T:AddDoubleLine("Avec : " .. a .. " dez", a > 0 and string.format("%+d %%", x) or "—", 1, 1, 1, 1, 1, 1)
                T:AddDoubleLine("Sans : " .. b .. " dez", b > 0 and string.format("%+d %%", y) or "—", 1, 1, 1, 1, 1, 1)
                if a < 30 then T:AddLine("Attends au moins 30 dez avec pour en tirer une conclusion.", 0.6, 0.6, 0.6, true) end
            end
            T:Show()
        end)
        rb:SetScript("OnLeave", function() EtchebestCookMasterTip:Hide() end)
    end
    function SL.Build()
        local f = CreateFrame("Frame", nil, dv)
        f:SetPoint("TOPLEFT", 13, -78); f:SetPoint("BOTTOMRIGHT", -26, 38); f:Hide()
        SL.f = f
        local left = CreateFrame("Frame", nil, f); left:SetPoint("TOPLEFT", 68, 0); left:SetPoint("BOTTOMRIGHT", -299, 0); SL.left = left
        SL.Wall(f)
        SL.small = Label(f, 12, C.muted, "CENTER"); SL.small:SetPoint("CENTER", left, "CENTER"); SL.small:SetText("Agrandis un peu la fenêtre pour voir la machine."); SL.small:Hide()
        local m = CreateFrame("Frame", nil, left); m:SetSize(560, 428); m:SetPoint("CENTER"); SL.m = m
        SL.item = Label(m, 13, C.text, "CENTER"); SL.item:SetPoint("TOP", 0, -2); SL.item:SetWidth(550); SL.item:SetWordWrap(false)
        local x = CreateFrame("Button", nil, m); x:SetSize(21, 21); x:Hide(); SL.ign = x
        x.t = Label(x, 16, C.muted, "CENTER"); x.t:SetPoint("CENTER"); x.t:SetText("×")
        x.aCur, x.aTarget = 0, 0
        x.aApply = function(self, t) self.t:SetTextColor(Mix(C.muted, { 1, 0.55, 0.5, 1 }, t)) end
        x:SetScript("OnEnter", function(self)
            AnimTo(self, 1)
            EtchebestCookMasterTip:SetOwner(self, "ANCHOR_RIGHT"); EtchebestCookMasterTip:AddLine("Ignorer cet objet", 1, 1, 1)
            EtchebestCookMasterTip:AddLine("Il ne sera plus proposé. Pour le remettre : « Mes sacs », bouton « Ignorés ».", 0.75, 0.75, 0.75, true); EtchebestCookMasterTip:Show()
        end)
        x:SetScript("OnLeave", function(self) AnimTo(self, 0); EtchebestCookMasterTip:Hide() end)
        x:SetScript("OnClick", function()
            local e = SL.go.entry
            if SL.state ~= "idle" or not e then return end
            DB.deIgnore[e.id] = e.link
            EtchebestCookMasterTip:Hide()
            SL.Refresh()
        end)
        SL.halo = m:CreateTexture(nil, "BACKGROUND", nil, -3); SL.halo:SetTexture(MEDIA .. "sl_halo.tga"); SL.halo:SetPoint("CENTER", 0, 26); SL.halo:SetSize(760, 440); SL.halo:SetTexCoord(0.02, 0.98, 0.02, 0.98); SL.halo:SetAlpha(0)
        local ng = m:CreateTexture(nil, "BACKGROUND", nil, -2); ng:SetTexture(MEDIA .. "sl_halo.tga"); ng:SetPoint("TOP", 0, -6); ng:SetSize(380, 80)
        PaintTex(ng, 1, 0.45, 0.14, 0.7)
        local neon = Label(m, 28, { 1, 0.91, 0.80, 1 }, "CENTER"); SL.neon, SL.neonG, SL.bon = neon, ng, nil; neon:SetPoint("TOP", 0, -26); neon:SetText("C A S I N O")
        -- machine
        local cab = CreateFrame("Frame", nil, m, "BackdropTemplate"); cab:SetSize(560, 250); cab:SetPoint("TOP", 0, -66); SL.cab = cab
        Skin(cab, { 0.05, 0.04, 0.086, 1 }, { 0.16, 0.84, 1, 1 }, "s"); SL.cabT = SL.Tube(cab)
        local rf = CreateFrame("Frame", nil, cab); rf:SetPoint("TOPLEFT", 3, -3); rf:SetPoint("BOTTOMRIGHT", -3, 3); if rf.SetClipsChildren then rf:SetClipsChildren(true) end
        SL.ray = rf:CreateTexture(nil, "BACKGROUND", nil, 3); SL.ray:SetTexture(MEDIA .. "sl_ray.tga"); SL.ray:SetSize(760, 760); SL.ray:SetPoint("CENTER"); SL.ray:Hide()
        local bf = CreateFrame("Frame", nil, cab); bf:SetAllPoints(); bf:SetFrameLevel(rf:GetFrameLevel() + 1)
        local function Bulb(x, y)
            local t = bf:CreateTexture(nil, "ARTWORK"); t:SetTexture(MEDIA .. "sl_bulb.tga"); t:SetSize(30, 30); t:SetPoint("CENTER", cab, "TOPLEFT", x, -y)
            SL.bulbs[#SL.bulbs + 1] = t
        end
        for i = 0, 12 do Bulb(13 + 534 * i / 12, 13) end
        for i = 1, 5 do Bulb(547, 13 + 224 * i / 6) end
        for i = 12, 0, -1 do Bulb(13 + 534 * i / 12, 237) end
        for i = 5, 1, -1 do Bulb(13, 13 + 224 * i / 6) end
        for i = 1, 3 do
            local r = { seq = {}, p = i * 5, t = {} }
            local w = CreateFrame("Frame", nil, cab); w:SetSize(164, 198); w:SetPoint("TOPLEFT", 26 + (i - 1) * 172, -26); w:SetFrameLevel(bf:GetFrameLevel() + 1)
            if w.SetClipsChildren then w:SetClipsChildren(true) end
            r.f = w
            local bg = w:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0.125, 0.137, 0.155, 1)
            for k = 1, 4 do r.t[k] = w:CreateTexture(nil, "ARTWORK"); r.t[k]:SetSize(55, 55); r.t[k]:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
            local sh = w:CreateTexture(nil, "OVERLAY"); sh:SetTexture(MEDIA .. "sl_shade.tga"); sh:SetAllPoints()
            SL.reels[i] = r
        end
        local top = CreateFrame("Frame", nil, m); top:SetAllPoints(); top:SetFrameLevel(bf:GetFrameLevel() + 6); SL.top = top
        SL.line = {}
        for k, a in ipairs({ { "TOPLEFT", 22, -85, "TOPRIGHT", -22, -85 }, { "TOPLEFT", 22, -163, "TOPRIGHT", -22, -163 }, { "TOPLEFT", 22, -85, "TOPLEFT", 22, -165 }, { "TOPRIGHT", -22, -85, "TOPRIGHT", -22, -165 } }) do
            local t = top:CreateTexture(nil, "ARTWORK")
            if k < 3 then t:SetPoint("TOPLEFT", cab, a[1], a[2], a[3]); t:SetPoint("TOPRIGHT", cab, a[4], a[5], a[6]); t:SetHeight(2)
            else t:SetPoint("TOP", cab, a[1], a[2], a[3]); t:SetPoint("BOTTOM", cab, a[4], a[5], a[6]); t:SetWidth(2) end
            SL.line[k] = t
        end
        SL.r1 = Label(m, 21, C.text, "CENTER"); SL.r1:SetPoint("TOP", 0, -321)
        SL.r2 = Label(m, 11, C.chalk, "CENTER"); SL.r2:SetPoint("TOP", 0, -347); SL.r2:SetWidth(550); SL.r2:SetWordWrap(false)
        SL.r3 = Label(m, 11, C.muted, "CENTER"); SL.r3:SetPoint("TOP", 0, -362); SL.r3:SetWidth(550); SL.r3:SetWordWrap(false)
        local go = FlatButton(m, 560, 42, "", "InsecureActionButtonTemplate"); go:SetPoint("TOP", 0, -382); SetFontSafe(go.text, 16)
        go:RegisterForClicks("LeftButtonUp"); go:SetAttribute("useOnKeyDown", false); go:SetFrameLevel(bf:GetFrameLevel() + 3)
        go:SetScript("PreClick", SL.Pre); go:SetScript("PostClick", SL.Post); SL.Pink(go); go:SetActive(true)
        go:HookScript("OnEnter", function(self) if SL.state == "idle" and self.entry then RowTip(self) end end)
        go:HookScript("OnLeave", function() EtchebestCookMasterTip:Hide() end)
        go.fill = go:CreateTexture(nil, "BACKGROUND", nil, 2); go.fill:SetTexture(FLAT); go.fill:SetPoint("LEFT", 4, 0); go.fill:SetSize(1, 34); go.fill:Hide()
        PaintTex(go.fill, 0.87, 0.28, 0.60, 0.95)
        go.spark = go:CreateTexture(nil, "ARTWORK"); go.spark:SetTexture(MEDIA .. "sl_halo.tga"); go.spark:SetSize(26, 60); PaintTex(go.spark, 1, 0.80, 0.93, 0.9); go.spark:Hide()
        SL.go = go
        SL.BuildGames(f, bf)
        SL.BuildSide(f)
        X.Build()
        -- volume : curseur à 6 positions, comme celui de l'échelle
        local sd = CreateFrame("Frame", nil, dv); sd:SetSize(190, 20); sd:SetPoint("TOPRIGHT", 0, -32); sd:Hide(); SL.sound = sd
        local val = Label(sd, 11, C.text, "RIGHT"); val:SetPoint("RIGHT"); val:SetWidth(38)
        local sl = CreateFrame("Slider", nil, sd); sl:SetOrientation("HORIZONTAL"); sl:EnableMouse(true); sl:SetSize(110, 14); sl:SetPoint("RIGHT", val, "LEFT", -8, 0)
        local lab = Label(sd, 10, C.muted, "RIGHT"); lab:SetPoint("RIGHT", sl, "LEFT", -8, 0); lab:SetText("Son")
        local track = sl:CreateTexture(nil, "BACKGROUND"); track:SetColorTexture(1, 1, 1, 0.12); track:SetPoint("LEFT"); track:SetPoint("RIGHT"); track:SetHeight(3)
        local fill = sl:CreateTexture(nil, "ARTWORK"); fill:SetColorTexture(AR()); fill:SetPoint("LEFT"); fill:SetHeight(3); fill:SetWidth(1)
        OnAccent(function() fill:SetColorTexture(AR()) end)
        sl:SetThumbTexture(FLAT)
        local th = sl:GetThumbTexture(); th:SetTexture(MEDIA .. "circle.tga"); th:SetVertexColor(1, 1, 1, 1); th:SetSize(14, 14)
        sl:SetMinMaxValues(0, 5); sl:SetValueStep(1)
        if sl.SetObeyStepOnDrag then sl:SetObeyStepOnDrag(true) end
        sl:SetScript("OnValueChanged", function(_, v, user)
            v = math.max(0, math.min(5, math.floor(v + 0.5)))
            val:SetText(v == 0 and "Muet" or v * 20 .. " %")
            fill:SetWidth(math.max(1, v / 5 * 110))
            if v == DB.slotVol then return end
            DB.slotVol = v
            if SL.snd and StopSound then pcall(StopSound, SL.snd); SL.snd = nil end   -- un son lancé garde son ancien volume
            if user ~= false and SL.state == "idle" then SL.snd = SL.Play("even") end   -- extrait, pour juger
        end)
        sl:EnableMouseWheel(true)
        sl:SetScript("OnMouseWheel", function(self, d) self:SetValue(math.max(0, math.min(5, (DB.slotVol or 5) + d))) end)
        sl:SetValue(DB.slotVol or 5)
        SL.vol = sl
        left:SetScript("OnSizeChanged", SL.Fit)
        f:SetScript("OnShow", function() SL.Fit(); for _, r in ipairs(SL.reels) do SL.Draw(r) end end)
        f:SetScript("OnUpdate", function(_, dt) SL.Tick(dt) end)
        f:SetScript("OnHide", function()   -- on quitte l'onglet pendant un tour : le résultat est compté sans attendre
            if SL.state == "show" then SL.Finish() end
            X.Clear()
            if SL.snd and StopSound then pcall(StopSound, SL.snd); SL.snd = nil end
        end)
        OnAccent(function() SL.Frame() end)
    end

    -----------------------------------------------------------------
    -- Animations des listes : tri, achat, bonne affaire, scan, bilan. Aucune ne retarde un clic ni la touche d'achat
    -----------------------------------------------------------------
    function AS.PutRow(r, dy)
        local y = -((r.pos or 1) - 1) * ROWH + dy
        r:SetPoint("TOPLEFT", dv.content, "TOPLEFT", 0, y); r:SetPoint("TOPRIGHT", dv.content, "TOPRIGHT", 0, y)
    end
    -- Même ligne avant et après : l'annonce d'un groupe change après un achat, pas son objet ni son prix
    function AS.RowKey(e) return e.log or e.auc and e.s.kid .. ":" .. e.ah .. ":" .. e.lvl .. ":" .. e.name or (e.bag or "") .. ":" .. (e.slot or "") .. ":" .. e.id end
    function AS.Flip(dur)   -- retient la place des lignes ; la prochaine peinture les fait glisser
        if DB.animations == false then return end
        Hooks.AnimEnd("row")
        local m = { dur = dur }
        for i, e in ipairs(dv.list or {}) do m[AS.RowKey(e)] = i end
        AS.flip = m
    end
    -- Texte de la ligne d'infos : \1 = objets lus, \2 = gain de la session, tous deux défilent
    function AS.InfoSet()
        local t = dv.infoT
        if not t then return end
        t = t:gsub("\1", function() return tostring(math.floor(AS.totV or AS.total or 0)) end):gsub("\2", function() return Money(math.floor(AS.gainV or 0)) end)
        dv.info:SetText(t)
    end
    function AS.Count(name, to, dur)   -- fait défiler AS[name] jusqu'à to
        local from = AS[name] or 0
        if from == to then return end
        if to < from then AS[name] = to; return end
        if AS[name .. "To"] == to and Hooks.AnimOn(name) then return end
        AS[name .. "To"] = to
        Hooks.Anim(name, dur, function(q) AS[name] = from + (to - from) * q; if dv.view == "buy" then AS.InfoSet() end end)
    end
    -- Achat confirmé : la ligne part à droite en vert, le gain s'envole vers le total
    function AS.BuyFx(e, late)   -- late : achat raté, la ligne tremble en rouge puis s'efface
        if DB.animations == false then return end
        Hooks.AnimEnd("buy")
        local N = Hooks.Num
        if AS.mini then
            local f = AS.mf
            local c = f.card
            if not c.flash then c.flash = c:CreateTexture(nil, "BACKGROUND", nil, 4); c.flash:SetTexture(FLAT); c.flash:SetPoint("TOPLEFT", 2, -2); c.flash:SetPoint("BOTTOMRIGHT", -2, 2) end
            if not f.fl then f.flF = CreateFrame("Frame", nil, f); f.flF:SetAllPoints(); f.flF:SetFrameLevel(f:GetFrameLevel() + 20); f.fl = Label(f.flF, 16, { 0.29, 0.87, 0.5, 1 }, "RIGHT") end
            f.fl:SetText(late or "+" .. Money(e.gain)); f.fl:Show()
            f.fl:SetTextColor(late and 1 or 0.29, late and 0.5 or 0.87, late and 0.47 or 0.5)
            Hooks.Anim("buyflash", 0.5, function(_, k) if late then PaintTex(c.flash, 0.55, 0.16, 0.16, 0.8 * (1 - k)) else PaintTex(c.flash, 0.16, 0.50, 0.30, 0.8 * (1 - k)) end end)
            Hooks.Anim("buyfloat", 0.7, function(q, k) f.fl:ClearAllPoints(); f.fl:SetPoint("TOPRIGHT", -22, -88 + 46 * q); f.fl:SetAlpha(1 - k * k) end, function() f.fl:Hide() end)
            Hooks.Anim("buyrows", 0.36, function(q) for i, r in ipairs(f.rows) do r:ClearAllPoints(); r:SetPoint("TOPLEFT", 11, -(213 + (i - 1) * 28) - 28 * (1 - q)) end end)
            return
        end
        if not frame:IsShown() or dv.view ~= "buy" then return end
        local row
        for _, r in ipairs(drows) do if r:IsShown() and r.entry and r.entry.auc and AS.RowKey(r.entry) == AS.RowKey(e) then row = r end end
        AS.Flip(0.4)
        if not row then return end
        local g = AS.ghost
        if not g then
            g = CreateFrame("Frame", nil, dv.content); AS.ghost = g
            g:SetHeight(ROWH); g:SetFrameLevel(dv.content:GetFrameLevel() + 12)
            g.bg = g:CreateTexture(nil, "BACKGROUND"); g.bg:SetAllPoints()
            g.icon = g:CreateTexture(nil, "ARTWORK"); g.icon:SetSize(21, 21); g.icon:SetPoint("LEFT", 13, 0); g.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            g.name = Label(g, 13, C.text, "LEFT"); g.name:SetPoint("LEFT", 47, 0)
            g.ok = Label(g, 13, { 0.29, 0.87, 0.5, 1 }, "CENTER"); g.ok:SetPoint("RIGHT", -30, 0); g.ok:SetWidth(114); g.ok:SetText("Acheté")
            AS.fxF = CreateFrame("Frame", nil, dv); AS.fxF:SetAllPoints(); AS.fxF:SetFrameLevel(dv:GetFrameLevel() + 30)
            AS.fl = Label(AS.fxF, 15, { 0.29, 0.87, 0.5, 1 }, "CENTER")
        end
        g.icon:SetPoint("LEFT", 13 + (row.shift or 0), 0); g.name:SetPoint("LEFT", 47 + (row.shift or 0), 0)
        Hooks.RankTag(g, Hooks.Rank(e.rate), 16, 21)
        g.icon:SetTexture(e.icon); g.name:SetText("|c" .. QHex(e.q) .. e.name .. "|r")
        local y, w, last = -((row.pos or 1) - 1) * ROWH, N(dv.content:GetWidth()) or 800, (e.count or 1) < 2
        g:Show()
        g.bg:SetColorTexture(late and 0.33 or 0.11, late and 0.12 or 0.33, late and 0.12 or 0.20, 1)
        g.ok:SetText(late or "Acheté"); g.ok:SetTextColor(late and 1 or 0.29, late and 0.5 or 0.87, late and 0.47 or 0.5)
        if late then
            Hooks.Anim("buyghost", 0.9, function(_, k)
                local x = k < 0.4 and math.sin(k * 47) * 7 * (1 - k / 0.4) or 0
                g:SetPoint("TOPLEFT", dv.content, "TOPLEFT", x, y); g:SetPoint("TOPRIGHT", dv.content, "TOPRIGHT", x, y)
                g:SetAlpha(k < 0.7 and 1 or (1 - k) / 0.3)
            end, function() g:Hide() end)
            return
        end
        Hooks.Anim("buyghost", last and 0.42 or 0.5, function(_, k)
            local x = last and w * k * k or 0
            g:SetPoint("TOPLEFT", dv.content, "TOPLEFT", x, y); g:SetPoint("TOPRIGHT", dv.content, "TOPRIGHT", x, y)
            g:SetAlpha(1 - k * k)
        end, function() g:Hide() end)
        local rr, rt, dl, dt, il = N(row:GetRight()), N(row:GetTop()), N(dv:GetLeft()), N(dv:GetTop()), N(dv.info:GetLeft())
        if not (rr and rt and dl and dt and il) then return end
        local sx, sy, tx = rr - dl - 190, rt - dt - ROWH / 2, math.min(rr - dl - 230, il - dl + 0.6 * (N(dv.info:GetStringWidth()) or 200))
        AS.fl:SetText("+" .. Money(e.gain)); AS.fl:Show()
        Hooks.Anim("buyfloat", 0.7, function(q, k)
            AS.fl:ClearAllPoints(); AS.fl:SetPoint("CENTER", dv, "TOPLEFT", sx + (tx - sx) * q, sy + (-42 - sy) * q); AS.fl:SetAlpha(1 - 0.9 * k * k)
        end, function() AS.fl:Hide() end)
    end
    -- Budget de la session : jauge en bas à gauche, qui se vide à chaque achat
    function AS.Gauge()
        local S, g = dv.view == "buy" and state.deSess, dv.gauge
        if not S then if g then g:Hide() end return end
        if not g then
            g = CreateFrame("Frame", nil, dv); dv.gauge = g
            g:SetSize(330, 16); g:SetPoint("BOTTOMLEFT", 2, 0)
            local l = Label(g, 10, C.muted, "LEFT"); l:SetPoint("LEFT", 0, 0); l:SetText("Reste à dépenser")
            g.tr = g:CreateTexture(nil, "BACKGROUND"); g.tr:SetColorTexture(1, 1, 1, 0.08); g.tr:SetSize(130, 9); g.tr:SetPoint("LEFT", 96, 0)
            g.w = g:CreateTexture(nil, "ARTWORK"); g.w:SetColorTexture(1, 1, 1, 0.6); g.w:SetHeight(9); g.w:SetPoint("LEFT", g.tr, "LEFT")
            g.f = g:CreateTexture(nil, "ARTWORK", nil, 1); g.f:SetTexture(FLAT); g.f:SetHeight(9); g.f:SetPoint("LEFT", g.tr, "LEFT")
            g.v = Label(g, 11, C.text, "LEFT"); g.v:SetPoint("LEFT", g.tr, "RIGHT", 8, 0)
            g.k = 1
        end
        g:Show()
        local left = math.max(0, S.budget - S.spent)
        local k = left / math.max(1, S.budget)
        g.f:SetWidth(math.max(1, 130 * k)); g.v:SetText(Money(left))
        if k < 0.15 then PaintTex(g.f, 0.97, 0.44, 0.44, 1) else PaintTex(g.f, C.accent[1], C.accent[2], C.accent[3], 1) end
        if k == g.k then return end
        local from, v0 = g.k, g.v0 or left
        g.k, g.v0 = k, left
        if k > from then g.w:SetWidth(1); return end
        Hooks.Anim("gauge", 0.6, function(q) g.w:SetWidth(math.max(1, 130 * (from + (k - from) * q))); g.v:SetText(Money(math.floor(v0 + (left - v0) * q + 0.5))) end, function() g.w:SetWidth(1) end)
    end
    -- Scan auto : le bouton « Rescanner » se remplit jusqu'au prochain scan
    function AS.WaitFill()
        local b = dv.scan
        local f = b.wait
        if not f then
            f = b:CreateTexture(nil, "ARTWORK", nil, -2); b.wait = f
            f:SetTexture(FLAT); f:SetPoint("TOPLEFT", 3, -3); f:SetPoint("BOTTOMLEFT", 3, 3); f:Hide()
        end
        local now = GetTime()
        if AS.autoAt ~= AS.wAt then AS.wAt = AS.autoAt; AS.wLen = math.max(0.1, (AS.autoAt or now) - now) end
        local on = DB.animations ~= false and dv.view == "buy" and #AS.rows == 0 and next(AS.have) and not Scanning() and AS.state ~= "prep" and not AS.AutoWhy()
        f:SetShown(on and true or false)
        if not on then return end
        f:SetWidth(math.max(1, 184 * math.max(0, math.min(1, 1 - ((AS.autoAt or now) - now) / AS.wLen))))
        PaintTex(f, C.accent[1], C.accent[2], C.accent[3], 0.45)
    end
    -- Le scan auto a trouvé : reflet sur les lignes, contour sur la première
    function AS.Deal()
        if DB.animations == false then return end
        if AS.mini then
            local c = AS.mf.card
            AS.MiniShine(0.95); Hooks.Pulse(c, "dealmini")
            return
        end
        local w = Hooks.Num(dv.content:GetWidth()) or 800
        for k, r in ipairs(drows) do
            if r:IsShown() and r.pos and r.pos <= 8 then
                Hooks.Shine(r, "deal" .. k, w, ROWH, 0.1 + r.pos * 0.1, 0.9)
                if r.pos == 1 then Hooks.Pulse(r, "dealedge", 0.1) end
            end
        end
    end
    function AS.MiniShine(dur)
        local c = AS.mf.card
        if not c.clip then
            c.clip = CreateFrame("Frame", nil, c); c.clip:SetPoint("TOPLEFT", 2, -2); c.clip:SetPoint("BOTTOMRIGHT", -2, 2)
            if c.clip.SetClipsChildren then c.clip:SetClipsChildren(true) end
            c.in1 = CreateFrame("Frame", nil, c.clip); c.in1:SetAllPoints()
        end
        Hooks.Shine(c.in1, "minishine", 338, 58, 0, dur, 0.18)
    end
    -- Pendant la lecture de l'HV : lignes vides balayées par une lumière
    function AS.Skel(on)
        local f = dv.skel
        if not on then if f then f:Hide() end return end
        if not f then
            f = CreateFrame("Frame", nil, dv); dv.skel = f
            f:SetPoint("TOPLEFT", dv.sf, "TOPLEFT"); f:SetPoint("BOTTOMRIGHT", dv.sf, "BOTTOMRIGHT"); f:SetFrameLevel(dv.sf:GetFrameLevel() + 4)
            if f.SetClipsChildren then f:SetClipsChildren(true) end
            local h = CreateFrame("Frame", nil, f); h:SetAllPoints()
            for i = 1, 24 do
                local y = -(i - 1) * ROWH
                local function B(x, w, bh, right)
                    local t = h:CreateTexture(nil, "ARTWORK"); t:SetColorTexture(1, 1, 1, 0.085); t:SetSize(w, bh)
                    t:SetPoint(right and "RIGHT" or "LEFT", h, right and "TOPRIGHT" or "TOPLEFT", x, y - ROWH / 2)
                end
                if i % 2 == 0 then local z = h:CreateTexture(nil, "BACKGROUND"); z:SetColorTexture(1, 1, 1, 0.03); z:SetPoint("TOPLEFT", 0, y); z:SetPoint("TOPRIGHT", 0, y); z:SetHeight(ROWH) end
                B(13, 21, 21); B(47, 120 + (i * 53) % 90, 9)
                B(-30, 114, 18, true); B(-165, 50, 9, true); B(-360, 42, 9, true)
            end
            local sw = CreateFrame("Frame", nil, f); sw:SetAllPoints(); sw:SetFrameLevel(h:GetFrameLevel() + 1)
            local t = sw:CreateTexture(nil, "OVERLAY"); t:SetTexture(MEDIA .. "sl_halo.tga"); t:SetTexCoord(0, 1, 0.49, 0.51); PaintTex(t, 1, 1, 1, 0.13); t:SetWidth(300)
            f.t = 0
            f:SetScript("OnUpdate", function(self, dt)
                self.t = (self.t + (dt or 0) / 1.5) % 1
                local k = self.t * self.t * (3 - 2 * self.t)
                local x = -300 + ((Hooks.Num(self:GetWidth()) or 800) + 300) * k
                t:ClearAllPoints(); t:SetPoint("TOPLEFT", x, 0); t:SetPoint("BOTTOMLEFT", x, 0)
            end)
        end
        f:Show()
    end
    function AS.LogLayout(on, log)
        local off = log and 26 or 0
        BL.tabF:SetShown(log and true or false)
        if not log then BL.gv:Hide() end
        if dv.off == off then return end
        dv.off = off
        BL.tabF:SetPoint("TOPLEFT", 0, -61)
        BL.gv:SetPoint("TOPLEFT", 0, -65 - off)
        dv.headF:SetPoint("TOPLEFT", 0, -70 - off); dv.headF:SetPoint("TOPRIGHT", -18, -70 - off)
        dv.sf:SetPoint("TOPLEFT", 0, -96 - off); dv.bar:SetPoint("TOPRIGHT", 0, -96 - off)
        if dv.panelT then dv.panelT:SetPoint("TOPLEFT", 0, -65 - off) end
    end

    -----------------------------------------------------------------
    -- Bilan : autres façons de voir le bénéfice (par jour, par compo, par objet, prévu ou reçu, ventes)
    -----------------------------------------------------------------
    BL.MODES = { { "det", "Détail", 62 }, { "jour", "Par jour", 72 }, { "compo", "Par compo", 84 }, { "objet", "Par objet", 80 }, { "chance", "Prévu ou reçu", 108 } }
    BL.k, BL.bars, BL.rows, BL.fills, BL.top = 1, {}, {}, {}, 0
    function BL.Go()   -- les barres poussent à l'ouverture d'une vue ou au changement de période
        BL.top = 0
        if dv.view == "log" then Hooks.Anim("gv", 0.5, function(q) BL.k = q; BL.Scale() end) end
    end
    function BL.Scale()
        for _, f in ipairs(BL.fills) do
            if f.full then if f.up then f:SetHeight(math.max(1, f.full * BL.k)) else f:SetWidth(math.max(1, f.full * BL.k)) end end
        end
    end
    BL.mode0 = "objet"
    function BL.Sg(v) return (v > 0 and "|cff4ade80+|r" or "") .. Profit(v) end
    function BL.Agg(list, mode)   -- dez achetés regroupés par compo ou par objet, les plus rentables en haut
        local by, out = {}, {}
        for _, e in ipairs(list) do
            if e.gain then
                local id, name, q, icon = e.id, e.name, e.q, e.icon
                if mode == "compo" then
                    local best = -1
                    for _, g in ipairs(e.log.got or {}) do   -- plusieurs compos : compté sur la principale
                        local m = BL.P[g[1]]
                        local v = m and m.market * g[2] or 0
                        if v > best then best, id = v, g[1] end
                    end
                    name, q = ItemName(id), 1
                    icon = select(5, C_Item.GetItemInfoInstant(id))
                end
                local key = mode == "compo" and id or name
                local o = by[key]
                if not o then o = { name = name, q = q, icon = icon, n = 0, gain = 0, win = 0, p = 0, v = 0 }; by[key] = o; out[#out + 1] = o end
                o.p, o.v = o.p + e.paid, o.v + e.val
                o.n, o.gain, o.win = o.n + 1, o.gain + e.gain, o.win + (e.gain > 0 and 1 or 0)
            end
        end
        table.sort(out, function(a, b) if a.gain ~= b.gain then return a.gain > b.gain end return a.name < b.name end)
        return out
    end
    function BL.Day0(t) local d = date("*t", t); return time({ year = d.year, month = d.month, day = d.day, hour = 12 }) end
    function BL.Days(list)   -- { { label, gain, n } } : par heure sur un jour, sinon par jour, ou par paquet de jours si c'est long
        local out, now = {}, BL.Day0(time())
        if dv.per == 1 or dv.per == "h" then
            local lo, hi
            for _, e in ipairs(list) do if e.gain then local h = tonumber(date("%H", e.t)); lo, hi = math.min(lo or h, h), math.max(hi or h, h) end end
            for h = lo or 0, hi or -1 do out[#out + 1] = { h .. " h", 0, 0 } end
            for _, e in ipairs(list) do if e.gain then local o = out[tonumber(date("%H", e.t)) - lo + 1]; o[2], o[3] = o[2] + e.gain, o[3] + 1 end end
            return out
        end
        local far = (dv.per or 7) - 1
        if not dv.per then for _, e in ipairs(list) do if e.gain then far = math.max(far, math.floor((now - BL.Day0(e.t)) / 86400 + 0.5)) end end end
        local step = math.ceil((far + 1) / 31)
        local n = math.ceil((far + 1) / step)
        for i = 1, n do
            local a, b = now - ((n - i + 1) * step - 1) * 86400, now - (n - i) * step * 86400
            out[i] = { step == 1 and date("%d/%m", b) or date("%d/%m", a) .. " au " .. date("%d/%m", b), 0, 0 }
        end
        for _, e in ipairs(list) do
            if e.gain then
                local o = out[n - math.floor(math.floor((now - BL.Day0(e.t)) / 86400 + 0.5) / step)]
                if o then o[2], o[3] = o[2] + e.gain, o[3] + 1 end
            end
        end
        return out
    end
    function BL.Cap(o) BL.cap:SetText("|cffffffff" .. o[1] .. "|r   " .. (o[3] > 0 and BL.Sg(o[2]) .. "   |cff8b919cen " .. o[3] .. " dez|r" or "|cff8b919caucun dez|r")) end
    function BL.Bar(i)
        local b = BL.bars[i]
        if b then return b end
        b = CreateFrame("Button", nil, BL.gv); BL.bars[i] = b
        b.hl = b:CreateTexture(nil, "BACKGROUND"); b.hl:SetAllPoints(); b.hl:SetColorTexture(1, 1, 1, 0.05); b.hl:Hide()
        b.f = b:CreateTexture(nil, "ARTWORK"); b.f:SetTexture(FLAT); b.f.up = true
        BL.fills[#BL.fills + 1] = b.f
        b:SetScript("OnEnter", function(self) self.hl:Show(); BL.Cap(self.o) end)
        b:SetScript("OnLeave", function(self) self.hl:Hide(); if BL.best then BL.Cap(BL.best) end end)
        return b
    end
    function BL.Row(i)
        local r = BL.rows[i]
        if r then return r end
        r = CreateFrame("Frame", nil, BL.gv); BL.rows[i] = r
        r:SetHeight(34)
        r.bg = r:CreateTexture(nil, "BACKGROUND"); r.bg:SetAllPoints()
        r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(21, 21); r.icon:SetPoint("LEFT", 13, 0); r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = Label(r, 13, C.text, "LEFT"); r.name:SetPoint("LEFT", 47, 0); r.name:SetWidth(520); r.name:SetWordWrap(false)
        r.tr = r:CreateTexture(nil, "ARTWORK"); r.tr:SetColorTexture(1, 1, 1, 0.07); r.tr:SetPoint("LEFT", 580, 0); r.tr:SetHeight(9)
        r.f = r:CreateTexture(nil, "ARTWORK", nil, 1); r.f:SetTexture(FLAT); r.f:SetPoint("LEFT", r.tr, "LEFT"); r.f:SetHeight(9)
        BL.fills[#BL.fills + 1] = r.f
        r.val = Label(r, 13, C.text, "RIGHT"); r.val:SetPoint("RIGHT", -18, 0)
        return r
    end
    function BL.Rows(list, y, draw)   -- remplit les lignes à partir de BL.top ; la molette fait défiler
        local fit = math.max(1, math.floor(((Hooks.Num(BL.gv:GetHeight()) or 300) - y - 6) / 34))
        BL.maxTop = math.max(0, #list - fit)
        BL.top = math.max(0, math.min(BL.maxTop, BL.top))
        local w = math.max(40, (Hooks.Num(BL.gv:GetWidth()) or 890) - 580 - 130)
        for i = 1, math.max(fit, #BL.rows) do
            local o = i <= fit and list[BL.top + i]
            if o then
                local r = BL.Row(i)
                r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, -y - (i - 1) * 34); r:SetPoint("TOPRIGHT", 0, -y - (i - 1) * 34)
                r.bg:SetColorTexture(1, 1, 1, (BL.top + i) % 2 == 0 and 0.03 or 0)
                r.tr:SetWidth(w)
                r.icon:SetTexture(o.icon)
                draw(r, o, w)
                r:Show()
            elseif BL.rows[i] then BL.rows[i]:Hide() end
        end
    end
    function BL.Paint(list)
        local gv, m = BL.gv, dv.mode or BL.mode0
        for _, b in ipairs(BL.tabs) do b:SetActive(b.mode == m) end
        gv:SetShown(m ~= "det")
        if m == "det" then return end
        for _, w in ipairs({ dv.sf, dv.headF, dv.lines, dv.bar, dv.empty }) do w:Hide() end
        for _, b in ipairs(BL.bars) do b:Hide() end
        for _, w in ipairs(BL.parts) do w:Hide() end
        BL.best, BL.maxTop = nil, 0
        local W, H = Hooks.Num(gv:GetWidth()) or 890, Hooks.Num(gv:GetHeight()) or 300
        local none = BL.T.n == 0
        BL.none:SetShown(none)
        BL.cap:SetText("")
        if none then BL.none:SetText("Aucun dez acheté avec ces choix."); BL.Rows({}, 0); return end
        if m == "jour" then
            BL.Rows({}, 0)
            local d = BL.Days(list)
            local hi, lo = 1, 0
            for _, o in ipairs(d) do hi, lo = math.max(hi, o[2]), math.min(lo, o[2]); if o[3] > 0 and (not BL.best or o[2] > BL.best[2]) then BL.best = o end end
            local A, w = math.max(40, H - 84), (W - 36) / math.max(1, #d)
            local z = 32 + A * -lo / (hi - lo)   -- hauteur du zéro
            for i, o in ipairs(d) do
                local b = BL.Bar(i)
                b.o = o
                b:ClearAllPoints(); b:SetPoint("BOTTOMLEFT", 18 + (i - 1) * w, 28); b:SetSize(w, H - 72)
                b.f:ClearAllPoints()
                if o[2] >= 0 then b.f:SetPoint("BOTTOMLEFT", gv, "BOTTOMLEFT", 18 + (i - 0.5) * w - math.min(w * 0.36, 40), z) else b.f:SetPoint("TOPLEFT", gv, "BOTTOMLEFT", 18 + (i - 0.5) * w - math.min(w * 0.36, 40), z) end
                b.f:SetWidth(math.min(w * 0.72, 80))
                b.f.full = A * math.abs(o[2]) / (hi - lo)
                if o[2] >= 0 then PaintTex(b.f, 0.29, 0.87, 0.50, 1) else PaintTex(b.f, 0.97, 0.44, 0.44, 1) end
                b.f:SetShown(o[3] > 0)
                b:Show()
            end
            BL.zero:ClearAllPoints(); BL.zero:SetPoint("BOTTOMLEFT", 18, z); BL.zero:SetPoint("BOTTOMRIGHT", -18, z); BL.zero:Show()
            BL.xl:SetText(d[1] and d[1][1] or ""); BL.xr:SetText(#d > 1 and d[#d][1] or ""); BL.xl:Show(); BL.xr:Show()
            if BL.best then BL.Cap(BL.best) end
            BL.help:SetText("Meilleur moment affiché. Passe la souris sur une barre pour voir les autres."); BL.help:Show()
        elseif m == "compo" or m == "objet" then
            local l, top = BL.Agg(list, m), 1
            for _, o in ipairs(l) do top = math.max(top, math.abs(o.gain)) end
            BL.Rows(l, 8, function(r, o, w)
                r.name:SetText("|c" .. (m == "objet" and QHex(o.q) or "ffffffff") .. o.name .. "|r  |cff8b919c" .. string.format("%d dez, %d %% gagnants", o.n, o.win / o.n * 100 + 0.5) .. (m == "objet" and ", payé|r " .. Money(math.floor(o.p / o.n + 0.5)) .. " |cff8b919creçu|r " .. Money(math.floor(o.v / o.n + 0.5)) or "|r"))
                r.f.full = w * math.abs(o.gain) / top
                if o.gain >= 0 then PaintTex(r.f, 0.29, 0.87, 0.50, 1) else PaintTex(r.f, 0.97, 0.44, 0.44, 1) end
                r.val:SetText(BL.Sg(o.gain))
            end)
        elseif m == "chance" then
            BL.Rows({}, 0)
            local e, g, n = 0, 0, 0
            for _, o in ipairs(list) do if o.gain and o.log.de then e, g, n = e + o.log.de, g + o.val, n + 1 end end
            if n == 0 then BL.none:SetText("Pas encore de dez avec une valeur prévue sur cette période."); BL.none:Show(); return end
            local d, top = g - e, math.max(e, g, 1)
            BL.cap:SetText((math.abs(d) < e * 0.02 and "|cffffffffPile dans la moyenne|r   " or d > 0 and "|cffffffffTu as eu de la chance|r   " or "|cffffffffPas de chance sur cette période|r   ") .. BL.Sg(d))
            for i, v in ipairs({ e, g }) do
                local c = BL.duo[i]
                c.val:SetText(Money(v)); c.tr:SetWidth(W - 36); c.f.full = (W - 36) * v / top
                for _, x in ipairs({ c.lab, c.val, c.tr, c.f }) do x:Show() end
            end
            BL.help:SetText(string.format("Sur %d dez. « Prévu » est la moyenne calculée au moment de l'achat. Plus tu en fais, plus les deux se rapprochent.", n)); BL.help:Show()
        end
        BL.Scale()
    end
    function BL.Build()
        local tf = CreateFrame("Frame", nil, dv); BL.tabF = tf; tf:SetSize(600, 20); tf:SetPoint("TOPLEFT", 0, -61); tf:Hide()
        BL.tabs = {}
        for i, c in ipairs(BL.MODES) do
            local b = FlatButton(tf, c[3], 20, c[2])
            if i == 1 then b:SetPoint("TOPLEFT", 0, 0) else b:SetPoint("LEFT", BL.tabs[i - 1], "RIGHT", 5, 0) end
            b.mode = c[1]
            b:SetScript("OnClick", function() dv.mode = c[1]; dv.sf:SetVerticalScroll(0); BL.Go(); RefreshDez() end)
            BL.tabs[i] = b
        end
        local gv = CreateFrame("Frame", nil, dv); BL.gv = gv
        gv:SetPoint("TOPLEFT", 0, -65); gv:SetPoint("BOTTOMRIGHT", -13, 25); gv:Hide()
        gv:EnableMouseWheel(true)
        gv:SetScript("OnMouseWheel", function(_, d)
            local t = math.max(0, math.min(BL.maxTop or 0, BL.top - d))
            if t ~= BL.top then BL.top = t; BL.Paint(dv.list or {}) end
        end)
        gv:SetScript("OnSizeChanged", function() if gv:IsShown() and dv.view == "log" then BL.Paint(dv.list or {}) end end)
        BL.cap = Label(gv, 14, C.text, "LEFT"); BL.cap:SetPoint("TOPLEFT", 18, -12)
        BL.none = Label(gv, 12, C.muted, "CENTER"); BL.none:SetPoint("CENTER", 0, -20)
        BL.help = Label(gv, 10, C.muted, "RIGHT"); BL.help:SetPoint("TOPRIGHT", -18, -14)
        BL.zero = gv:CreateTexture(nil, "ARTWORK", nil, 2); BL.zero:SetColorTexture(1, 1, 1, 0.28); BL.zero:SetHeight(1); NoSnap(BL.zero)
        BL.xl = Label(gv, 10, C.muted, "LEFT"); BL.xl:SetPoint("BOTTOMLEFT", 18, 10)
        BL.xr = Label(gv, 10, C.muted, "RIGHT"); BL.xr:SetPoint("BOTTOMRIGHT", -18, 10)
        BL.parts = { BL.help, BL.zero, BL.xl, BL.xr }
        local function Part(x) BL.parts[#BL.parts + 1] = x; return x end
        BL.duo = {}
        for i, t in ipairs({ "Prévu en moyenne", "Vraiment reçu" }) do
            local y, c = -58 - (i - 1) * 64, {}
            c.lab = Part(Label(gv, 12, C.muted, "LEFT")); c.lab:SetPoint("TOPLEFT", 18, y); c.lab:SetText(t)
            c.val = Part(Label(gv, 14, C.text, "RIGHT")); c.val:SetPoint("TOPRIGHT", -18, y)
            c.tr = Part(gv:CreateTexture(nil, "ARTWORK")); c.tr:SetColorTexture(1, 1, 1, 0.07); c.tr:SetPoint("TOPLEFT", 18, y - 20); c.tr:SetHeight(16)
            c.f = Part(gv:CreateTexture(nil, "ARTWORK", nil, 1)); c.f:SetTexture(FLAT); c.f:SetPoint("TOPLEFT", 18, y - 20); c.f:SetHeight(16)
            BL.fills[#BL.fills + 1] = c.f
            BL.duo[i] = c
        end
        local function P()
            local A = C.accent
            PaintTex(BL.duo[1].f, 0.545, 0.57, 0.61, 1); PaintTex(BL.duo[2].f, A[1], A[2], A[3], 1)
        end
        P(); OnAccent(P)
    end
    -- Courrier de l'HV : l'or d'une vente, sans le dépôt rendu, enregistré quand on le récupère
    function BL.NameID(name)
        for _, id in ipairs(MATS) do if C_Item.GetItemInfo(id) == name then return id end end
        for id, p in pairs(type(DB.journal) == "table" and DB.journal.prod or {}) do if p.name == name or C_Item.GetItemInfo(id) == name then return id end end
    end
    function BL.Sale(i)
        if not (DB and GetInboxInvoiceInfo and GetInboxHeaderInfo) or type(i) ~= "number" then return end
        local ok, kind, item, _, bid, _, dep, cut, _, _, _, count = pcall(GetInboxInvoiceInfo, i)
        if not ok or kind ~= "seller" or type(item) ~= "string" then return end
        local _, _, _, subject, money, _, days = GetInboxHeaderInfo(i)
        money = tonumber(money) or 0
        local key = table.concat({ tostring(subject), money, tostring(days), tostring(GetInboxNumItems and GetInboxNumItems()) }, "|")
        if key == BL.lastSale and GetTime() - (BL.lastSaleT or 0) < 20 then return end   -- même courrier cliqué deux fois
        BL.lastSale, BL.lastSaleT = key, GetTime()
        local name, n = item:match("^(.-)%s*%((%d+)%)$")
        name = name or item
        n = tonumber(count) and count > 0 and count or tonumber(n) or tonumber(tostring(subject):match("%((%d+)%)")) or 1
        local net = money > 0 and money - (dep or 0) or (bid or 0) - (cut or 0)
        if net <= 0 then return end
        local id = BL.NameID(name)
        Log(string.format("vente encaissée : %d x %s, %d net (dépôt %s, commission %s)%s", n, name, net, tostring(dep), tostring(cut), id and "" or ", ni compo ni craft"))
        if not id then   -- ni compo ni craft : on garde la vente, avec l'objet si le jeu le connaît
            local _, l = C_Item.GetItemInfo(name)
            id = type(l) == "string" and tonumber(l:match("item:(%d+)")) or nil
        end
        DB.sales[#DB.sales + 1] = { t = time(), id = id, name = name, n = n, net = net }
        while #DB.sales > 2000 do table.remove(DB.sales, 1) end
        Hooks.DezSoon()
        if Hooks.SellSoon then Hooks.SellSoon() end
        Hooks.JournalChanged()
    end
    if hooksecurefunc then
        for _, f in ipairs({ "TakeInboxMoney", "AutoLootMailItem" }) do
            if _G[f] then pcall(hooksecurefunc, f, function(i) local ok, err = pcall(BL.Sale, i); if not ok then Log("vente : " .. tostring(err)) end end) end
        end
    end

    -----------------------------------------------------------------
    -- Infobulle des objets de mes sacs : désenchanter, vendre à l'HV ou au PNJ ?
    -----------------------------------------------------------------
    function BL.BagTip(tt, data)
        if not DB or DB.bagTip == false or tt ~= GameTooltip or not Hooks.IsEnchanter() then return end
        local id = type(data) == "table" and data.id
        if not id and tt.GetItem then local _, l = tt:GetItem(); id = l and tonumber(l:match("item:(%d+)")) end
        if not id or (issecretvalue and issecretvalue(id)) then return end
        local _, _, _, _, _, class = C_Item.GetItemInfoInstant(id)
        if class ~= 2 and class ~= 4 or (C_Item.GetItemCount(id) or 0) < 1 then return end
        if C_Item.IsEquippedItem and C_Item.IsEquippedItem(id) then return end
        local de, need, rank = Hooks.DezVal(id)
        if de == nil then return end   -- pas désenchantable
        local set = false
        for bag = 0, 4 do
            for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
                local ci = C_Container.GetContainerItemInfo(bag, slot)
                if ci and ci.itemID == id and InSet(bag, slot) then set = true end
            end
        end
        local bound = false
        for _, l in ipairs(type(data) == "table" and data.lines or {}) do
            local t = l.leftText
            if type(t) == "string" and not (issecretvalue and issecretvalue(t)) and t == ITEM_SOULBOUND then bound = true end
        end
        local sold = GetSoldPerDay(id)
        local ah = not bound and GetAHPrice(id, "sell")
        local rare = sold and sold < (DB.deMinSold or 1)
        local pv = select(11, C_Item.GetItemInfo(id))
        local o = { { "Désenchanter", de and de.de or nil, de and not (need and rank and rank < need) },
            { "Vendre à l'HV", ah and math.floor(Net(ah) + 0.5) or nil, not rare, bound and "lié" or nil }, { "Vendre au PNJ", pv and pv > 0 and pv or nil, true } }
        local top, best = 1, nil
        for _, x in ipairs(o) do
            if x[2] then
                top = math.max(top, x[2])
                if x[3] and (not best or x[2] > best[2]) then best = x end
            end
        end
        if not best then return end
        tt:AddLine(" ")
        tt:AddLine("Etchebest CookMaster", AR())
        for _, x in ipairs(o) do
            if x[2] then
                local w, c = math.max(2, math.floor(55 * x[2] / top + 0.5)), x == best and "74:222:128" or "139:145:156"
                local function T(px, rgb) return px > 0 and "|TInterface\\Buttons\\WHITE8X8:7:" .. px .. ":0:0:8:8:0:8:0:8:" .. rgb .. "|t" or "" end
                local note = x[1] == "Vendre à l'HV" and sold and "  |cff8b919c" .. (sold < 0.05 and "presque jamais vendu" or Num(sold) .. " vendu par jour") .. "|r" or x[1] == "Désenchanter" and need and rank and rank < need and "  |cfff87171Enchantement " .. need .. "|r" or ""
                tt:AddDoubleLine((x == best and "|cff4ade80" or "|cffffffff") .. x[1] .. "|r" .. note, "|cffffffff" .. Money(x[2]) .. "|r  " .. T(w, c) .. T(57 - w, "52:55:61"), 1, 1, 1, 1, 1, 1)
            elseif x[4] then tt:AddDoubleLine(x[1], x[4], 0.55, 0.57, 0.61, 0.55, 0.57, 0.61) end
        end
        if set then tt:AddLine("Cet objet fait partie d'un ensemble : garde-le.", 1, 0.7, 0.36) end
        tt:Show()
    end
    do
        local function Go(tt, data) local ok, err = pcall(BL.BagTip, tt, data); if not ok and not BL.tipErr then BL.tipErr = true; Log("infobulle des sacs : " .. tostring(err)) end end
        if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType then pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, Go)
        elseif GameTooltip and GameTooltip.HookScript then pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", Go) end
    end

    -- Remplit les lignes visibles à partir de la position de défilement
    local function PaintRows()
        local list, ignView = dv.list, dv.ignShown
        if not list or dv.view == "slot" then return end
        local buy, log, S = dv.view == "buy", dv.view == "log", state.deSess
        local pool = math.max(12, math.ceil((dv.sf:GetHeight() or 0) / ROWH) + 2)
        local first = math.max(0, math.floor((dv.sf:GetVerticalScroll() or 0) / ROWH))
        local used = {}
        for i = first + 1, math.min(#list, first + pool) do
            local e, k = list[i], (i - 1) % pool + 1
            local r = DRow(k)
            used[k] = true
            if r.pos ~= i then
                Hooks.AnimEnd("row" .. k .. ".")
                r.pos = i
                r:ClearAllPoints()
                AS.PutRow(r, 0)
                r.bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.03 or 0)
            end
            r.entry, r.act.entry = e, e
            r:Show()
            r.icon:SetTexture(e.icon)
            local sh = buy and DB.ranks ~= false and 30 or 0
            if (r.shift or 0) ~= sh then
                r.shift = sh
                r.icon:SetPoint("LEFT", 13 + sh, 0); r.name:SetPoint("LEFT", 47 + sh, 0)
            end
            Hooks.RankTag(r, buy and e.auc and Hooks.Rank(e.rate) or nil, 16, 21)
            r.name:SetText("|c" .. QHex(e.q) .. e.name .. "|r" .. (buy and e.lvl and "  |cff8b919cniv. " .. e.lvl .. "|r" .. AS.MatTag(e) or "") .. ((e.count or 1) > 1 and "  |cff8b919c× " .. e.count .. "|r" or ""))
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
        for k, r in ipairs(drows) do if not used[k] then r:Hide(); r.entry, r.act.entry = nil, nil end end
        local m = AS.flip
        AS.flip = nil
        if not m then return end
        for k, r in ipairs(drows) do
            local j = used[k] and m[AS.RowKey(r.entry)]
            if j and j ~= r.pos then
                local d = math.max(-pool, math.min(pool, r.pos - j)) * ROWH
                Hooks.Anim("row" .. k .. ".", m.dur, function(q) AS.PutRow(r, d * (1 - q)) end)
            end
        end
    end

    -- Liste d'achat vide après un scan : dit pourquoi, avec l'objet le plus proche d'être rentable
    -----------------------------------------------------------------
    -- Mini fenêtre d'achat : le prochain objet en grand, les 4 suivants, et les réglages utiles
    -----------------------------------------------------------------
    function AS.BuildMini()
        local f = CreateFrame("Frame", "EtchebestCookMasterMini", UIParent, "BackdropTemplate"); AS.mf = f
        f:SetSize(364, 362); f:Hide()
        Skin(f, C.bg, C.border, "l")
        Hooks.FxDress(f, 36, 200, 160)
        f:SetFrameStrata("HIGH"); f:SetClampedToScreen(true)
        f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); DB.miniPos = { x = self:GetLeft(), y = self:GetTop() }; DB.miniFree = true; AS.MiniPlace() end)
        local t = Label(f, 15, C.text, "LEFT"); t:SetPoint("TOPLEFT", 12, -10)
        local function Title() t:SetText("Cook|cff" .. AccentHex() .. "Master|r") end
        Title(); OnAccent(Title)
        local st = Label(f, 11, C.muted, "LEFT"); st:SetPoint("LEFT", t, "RIGHT", 8, -1); st:SetText("achat dez")
        local function Tip(b, a, c)
            b:HookScript("OnEnter", function(self)
                local T = EtchebestCookMasterTip
                T:SetOwner(self, "ANCHOR_TOP"); T:AddLine(a, 1, 1, 1); T:AddLine(c, 0.8, 0.8, 0.8, true); T:Show()
            end)
            b:HookScript("OnLeave", function() EtchebestCookMasterTip:Hide() end)
        end
        local x = FlatButton(f, 22, 22, "×"); x:SetPoint("TOPRIGHT", -10, -7); x:SetScript("OnClick", function() AS.MiniOff() end)
        Tip(x, "Fermer", "La session reste ouverte tant que l'hôtel des ventes l'est, mais le scan auto et la touche sont en pause. Rouvre la grande fenêtre pour reprendre.")
        local big = FlatButton(f, 22, 22, ""); big:SetPoint("RIGHT", x, "LEFT", -6, 0)
        for _, e in ipairs({ { "TOPLEFT", "TOPRIGHT", 1 }, { "BOTTOMLEFT", "BOTTOMRIGHT", 1 }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do   -- petit carré
            local l = big:CreateTexture(nil, "ARTWORK"); l:SetColorTexture(0.92, 0.93, 0.95, 1)
            if e[3] then l:SetHeight(1.5) else l:SetWidth(1.5) end
            local function P(p) return p, big, "CENTER", p:find("LEFT") and -5 or 5, p:find("TOP") and 5 or -5 end
            l:SetPoint(P(e[1])); l:SetPoint(P(e[2]))
        end
        big:SetScript("OnClick", function() AS.MiniOff(); frame:Show() end)
        Tip(big, "Grande fenêtre", "Marge, prix max, niveaux et liste complète.")
        f.dock = FlatButton(f, 34, 22, "HV"); f.dock:SetPoint("RIGHT", big, "LEFT", -6, 0)
        f.dock:SetScript("OnClick", function()
            DB.miniFree = not DB.miniFree
            if DB.miniFree then DB.miniPos = { x = f:GetLeft(), y = f:GetTop() } end   -- détachée : elle reste où elle est
            AS.MiniPlace()
        end)
        Tip(f.dock, "Coller à l'hôtel des ventes", "Place la mini à droite de l'hôtel des ventes, alignée en bas, et la fait suivre. La déplacer à la souris la détache.")
        -- réglages : les mêmes interrupteurs que la grande fenêtre
        local prev
        f.tg = {}
        for i, c in ipairs({ { "Vert", "q2", "deQ2", { 0.12, 1, 0, 1 } }, { "Bleu", "q3", "deQ3", { 0.29, 0.64, 1, 1 } }, { "Auto", "autoB", "deAuto" } }) do
            local ch = Checkbox(f, c[1])
            if prev then ch:SetPoint("LEFT", prev, "RIGHT", 4, 0) else ch:SetPoint("TOPLEFT", 11, -44) end
            ch:SetScript("OnClick", function() local src = dv[c[2]]; src:GetScript("OnClick")(src) end)
            if c[4] then ch.tcol = c[4]; ch.hv.aApply(ch.hv, 0) end
            f.tg[i] = { ch, c[3] }; prev = ch
        end
        f.mat = FlatButton(f, 100, 22, "Compos"); f.mat:SetPoint("TOPRIGHT", -11, -45)
        f.mat:SetScript("OnClick", function()
            local p = dv.mPop
            if p:IsShown() then p:Hide() else p:ClearAllPoints(); p:SetPoint("TOPLEFT", f, "TOPLEFT", 11, -70); p:Show() end
            AS.MatPaint()
        end)
        -- prochain objet
        local cd = CreateFrame("Frame", nil, f, "BackdropTemplate"); cd:SetSize(342, 62); cd:SetPoint("TOPLEFT", 11, -76); f.card = cd
        Skin(cd, C.panel, C.border)
        cd:EnableMouse(true); cd:SetScript("OnEnter", function(self) if self.entry then RowTip(self) end end); cd:SetScript("OnLeave", function() EtchebestCookMasterTip:Hide() end)
        cd.icon = cd:CreateTexture(nil, "ARTWORK"); cd.icon:SetSize(42, 42); cd.icon:SetPoint("LEFT", 10, 0); cd.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        cd.gain = Label(cd, 15, C.text, "RIGHT"); cd.gain:SetPoint("TOPRIGHT", -11, -13)
        cd.rate = Label(cd, 11, C.muted, "RIGHT"); cd.rate:SetPoint("TOPRIGHT", -11, -36)
        cd.name = Label(cd, 14, C.text, "LEFT"); cd.name:SetWordWrap(false); cd.name:SetPoint("TOPLEFT", 62, -13); cd.name:SetPoint("RIGHT", cd.gain, "LEFT", -6, 0)
        cd.sub = Label(cd, 11, C.muted, "LEFT"); cd.sub:SetPoint("TOPLEFT", 62, -36)
        cd.m1 = Label(cd, 13, C.text, "CENTER"); cd.m1:SetPoint("TOP", 0, -14)
        cd.m2 = Label(cd, 11, C.muted, "CENTER"); cd.m2:SetPoint("TOP", 0, -35); cd.m2:SetWidth(322); cd.m2:SetWordWrap(false)
        f.buy = FlatButton(f, 342, 36, "Acheter"); f.buy:SetPoint("TOPLEFT", 11, -144); SetFontSafe(f.buy.text, 15)
        f.buy:SetScript("OnClick", AS.Press)
        -- suite de la liste
        local nx = Label(f, 10, C.accent, "LEFT"); nx:SetPoint("TOPLEFT", 12, -194); nx:SetText("ENSUITE"); f.nx = nx
        OnAccent(function() nx:SetTextColor(unpack(C.accent)) end)
        f.scan = FlatButton(f, 160, 20, ""); f.scan:SetPoint("TOPRIGHT", -11, -189); SetFontSafe(f.scan.text, 10)
        f.scan:SetScript("OnClick", function() dv.scan:GetScript("OnClick")(dv.scan) end)
        f.rows = {}
        for i = 1, 4 do
            local r = CreateFrame("Frame", nil, f); r:SetSize(342, 28); r:SetPoint("TOPLEFT", 11, -(213 + (i - 1) * 28))
            r:EnableMouse(true); r:SetScript("OnEnter", function(self) if self.entry then RowTip(self) end end); r:SetScript("OnLeave", function() EtchebestCookMasterTip:Hide() end)
            if i % 2 == 0 then local z = r:CreateTexture(nil, "BACKGROUND"); z:SetAllPoints(); z:SetColorTexture(1, 1, 1, 0.045) end
            r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(20, 20); r.icon:SetPoint("LEFT", 5, 0); r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            r.gain = Label(r, 11, C.text, "RIGHT"); r.gain:SetPoint("RIGHT", -5, 0); r.gain:SetWidth(72)
            r.price = Label(r, 11, C.text, "RIGHT"); r.price:SetPoint("RIGHT", -79, 0); r.price:SetWidth(66)
            r.name = Label(r, 12, C.text, "LEFT"); r.name:SetWordWrap(false); r.name:SetPoint("LEFT", 32, 0); r.name:SetPoint("RIGHT", -168, 0)
            r.mat = r:CreateTexture(nil, "ARTWORK"); r.mat:SetSize(14, 14); r.mat:SetPoint("RIGHT", -148, 0); r.mat:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            f.rows[i] = r
        end
        -- budget
        local bb = f:CreateTexture(nil, "ARTWORK"); bb:SetColorTexture(1, 1, 1, 0.09); bb:SetPoint("TOPLEFT", 11, -331); bb:SetSize(342, 4)
        f.bar = f:CreateTexture(nil, "ARTWORK", nil, 1); f.bar:SetPoint("TOPLEFT", 11, -331); f.bar:SetSize(1, 4); f.bar:SetColorTexture(AR())
        OnAccent(function() f.bar:SetColorTexture(AR()) end)
        f.spent = Label(f, 11, C.chalk, "LEFT"); f.spent:SetPoint("TOPLEFT", 12, -341)
        f.n = Label(f, 11, C.chalk, "RIGHT"); f.n:SetPoint("TOPRIGHT", -12, -341)
    end
    function AS.MiniPlace()
        local f, ah = AS.mf, _G.AuctionHouseFrame or _G.AuctionFrame
        local p = type(DB.miniPos) == "table" and DB.miniPos
        f:ClearAllPoints()
        if not DB.miniFree and ah then f:SetPoint("BOTTOMLEFT", ah, "BOTTOMRIGHT", 8, 0)
        elseif p and p.x and p.y then f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", p.x, p.y)
        else f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", (frame:GetRight() or 800) - 364, frame:GetTop() or 600) end
        f.dock:SetActive(not DB.miniFree)
    end
    function AS.MiniOn()
        if not state.deSess then Chat("commence la session d'abord."); return end
        if not AS.mf then AS.BuildMini() end
        local f = AS.mf
        f:SetScale(frame:GetScale() or 1)
        AS.MiniPlace()
        dv.Commit()
        dv.mPop:Hide(); dv.mPop:SetParent(f); dv.mPop:SetFrameStrata("DIALOG"); dv.mPop:SetClampedToScreen(true)
        AS.mini = true
        frame:Hide()
        f:Show()
        RefreshDez()
        AS.Bind()
    end
    function AS.MiniOff()
        if not AS.mini then return end
        AS.mini = nil
        AS.mf:Hide()
        local p = dv.mPop
        p:Hide(); p:SetParent(dv); p:SetFrameStrata("DIALOG"); p:ClearAllPoints(); p:SetPoint("TOPLEFT", dv.headF, "BOTTOMLEFT", 47, -3)
        AS.Bind()
    end
    Hooks.MiniOff = function() AS.MiniOff() end
    function AS.MiniPaint()
        if not AS.mini then return end
        local f, S = AS.mf, state.deSess
        local c, e, b = f.card, AS.Next(), state.deBuying
        local byMat = AS.Any()
        for i, t in ipairs(f.tg) do
            if i < 3 then t[1]:SetChecked(AS.Q(i + 1)); t[1]:SetAlpha(byMat and 0.45 or 1)
            else t[1]:SetChecked(DB[t[2]] and true or false) end
        end
        local function Price(x) return Money(x.ah) end
        local function Gain(x) return "|cff4ade80+" .. Money(x.gain) .. "|r" end
        local function MatIcon(x) local _, _, _, _, ic = C_Item.GetItemInfoInstant(AS.Main(x.lots) or 0); return ic end
        c.entry = e
        local rk = DB.ranks ~= false
        if f.rkOn ~= rk then   -- place du rang, rendue si on le masque
            f.rkOn = rk
            local a, b2 = rk and 34 or 0, rk and 20 or 0
            c.icon:SetPoint("LEFT", 10 + a, 0); c.name:SetPoint("TOPLEFT", 62 + a, -13); c.sub:SetPoint("TOPLEFT", 62 + a, -36)
            for _, r in ipairs(f.rows) do r.icon:SetPoint("LEFT", 5 + b2, 0); r.name:SetPoint("LEFT", 32 + b2, 0) end
        end
        Hooks.RankTag(c, e and Hooks.Rank(e.rate) or nil, 28, 23)
        c.icon:SetShown(e and true or false)
        for _, w in ipairs({ c.name, c.sub, c.gain, c.rate }) do w:SetShown(e and true or false) end
        c.m1:SetShown(not e); c.m2:SetShown(not e)
        if e then
            c.icon:SetTexture(e.icon)
            c.name:SetText("|c" .. QHex(e.q) .. e.name .. "|r" .. ((e.count or 1) > 1 and "  |cff8b919c× " .. e.count .. "|r" or ""))
            c.sub:SetText("niv. " .. e.lvl .. AS.MatTag(e) .. "  |cffeef0f2" .. Price(e) .. "|r")
            c.gain:SetText(Gain(e)); c.rate:SetText(math.floor(e.rate + 0.5) .. " %")
        elseif Scanning() then if DB.animations ~= false then AS.MiniShine(1.0) end c.m1:SetText(AS.state == "search" and "Vérification des annonces" or "Scan en cours"); c.m2:SetText(AS.Prog())
        else
            local why = AS.AutoWhy()
            c.m1:SetText(#AS.rows > 0 and "Budget ou or insuffisant" or not next(AS.have) and "Pas encore de scan" or "Rien de rentable pour l'instant")
            c.m2:SetText(why == "budget" and "Budget de la session atteint" or why == "max" and "Scan auto en pause : clique sur Rescanner"
                or not why and #AS.rows == 0 and string.format("Prochain scan dans %d s", math.max(0, math.ceil((AS.autoAt or 0) - GetTime())))
                or #AS.rows == 0 and "Coche Auto, ou relance un scan" or "")
        end
        local k = AS.KeyText(DB.deKey)
        f.buy.text:SetText(b and "Achat en cours..." or "Acheter" .. (k and "  |cffe0c4a8[" .. k .. "]|r" or ""))
        f.buy:SetActive(e and not b and true or false); f.buy:SetAlpha((e or b) and 1 or 0.45)
        f.scan.text:SetText(dv.scan.text:GetText())
        -- les 4 suivants qui tiennent aussi dans le budget
        local i, gold = 0, GetMoney()
        for _, x in ipairs(S and not AS.Busy() and dv.list or {}) do
            if i >= 4 then break end
            if x ~= e and x.auc and not AS.gone[x.auc] and S.spent + x.ah <= S.budget and gold >= x.ah then
                i = i + 1
                local r = f.rows[i]
                r.entry = x; r.icon:SetTexture(x.icon); r.mat:SetTexture(MatIcon(x)); Hooks.RankTag(r, Hooks.Rank(x.rate), 14, 13)
                r.name:SetText("|c" .. QHex(x.q) .. x.name .. "|r"); r.price:SetText(Price(x)); r.gain:SetText(Gain(x)); r:Show()
            end
        end
        f.nx:SetShown(i > 0)
        for j = i + 1, 4 do f.rows[j].entry = nil; f.rows[j]:Hide() end
        if S then
            f.bar:SetWidth(math.max(1, 342 * math.min(1, S.spent / math.max(1, S.budget))))
            f.spent:SetText("dépensé " .. Money(S.spent) .. " sur " .. Money(S.budget))
            f.n:SetText(S.n .. " acheté" .. (S.n > 1 and "s" or ""))
        end
    end
    function AS.ScanText() return (AS.Any() or AS.Lvl()) and "Scanner ces niveaux" or "Scanner tous les niveaux" end
    local function WhyEmpty()
        local on, miss = AS.On(), AS.Missing()
        if #on == 0 and AS.Any() then return "Tes cases « Niveau » et les tranches choisies dans « Compos » ne vont pas ensemble.\n\nVide les cases « Niveau », ou choisis une autre tranche." end
        if #on == 0 then return "Coche « Vert », « Bleu » ou « Violet » pour voir des annonces." end
        if next(AS.have) and not AS.Covers() then return "Ce scan ne contient que : " .. (AS.What() or "une partie de l'HV") .. ".\n\nClique sur « " .. AS.ScanText() .. " » pour lire les autres." end
        if #miss == #on then return "Les " .. AS.Names(miss) .. " n'ont pas encore été scannés : clique sur « " .. (next(AS.have) and "Ajouter" or "Scanner") .. " les " .. AS.Names(miss, ", ") .. " »." end
        if AS.Any() then
            local nm, other, sel = {}, 0, AS.Sel()
            for k = 1, 11 do
                if sel[k] == true then nm[#nm + 1] = k == 11 and "violets 56 et +" or "niveau " .. AS.RowText(k)
                elseif sel[k] then for id in pairs(sel[k]) do nm[#nm + 1] = ItemName(id) .. " (" .. AS.RowText(k, true) .. ")" end
                elseif AS.cnt and AS.cnt[k] then other = other + AS.cnt[k] end
            end
            return "Aucune annonce rentable pour : " .. table.concat(nm, ", ") .. "." .. (other > 0 and string.format("\n\n%d annonce%s à d'autres niveaux : « Compos », puis « Tout afficher ».", other, other > 1 and "s" or "") or "")
        end
        if AS.Lvl() then
            local other = 0
            for _, s in ipairs(AS.snap) do
                local v = AS.Q(s.q) and not DB.deIgnore[s.id] and not AS.InLvl(s.lvl) and DeValue(s.weapon, s.q, s.lvl)
                if v and s.min <= PriceLimit(v.de) then other = other + 1 end
            end
            return "Aucune annonce rentable " .. AS.LvlText() .. " avec ces réglages." .. (other > 0 and string.format("\n\n%d objet%s intéressant%s à d'autres niveaux : vide les cases « Niveau » pour tout voir.", other, other > 1 and "s" or "", other > 1 and "s" or "") or "")
        end
        local best
        for q = 2, 4 do
            local x = AS.Q(q) and AS.near and AS.near[q]
            if x and (not best or x.k < best.k) then best = x end
        end
        local anyLow = false
        for _, s in ipairs(AS.snap) do if AS.Q(s.q) and not DB.deIgnore[s.id] then anyLow = true; break end end
        if anyLow then return "Aucune annonce avec ces réglages. Baisse la marge ou monte le prix max : le tri se fait sans rescanner." end
        local what = #on == 1 and "objet " .. QN[on[1]][1] or "objet"
        return "Aucun " .. what .. " n'est moins cher que ce que rapporte son dez." .. (best and string.format("\n\nLe plus proche : %s à %s, pour un dez de %s après commission.", ItemName(best.id), Money(best.min), Money(best.de)) or "")
    end
    RefreshDez = function()
        if not dv or not (frame:IsShown() or AS.mini) or DB.tab ~= "de" and not Hooks.Bil.Dez() then return end
        NormalizeSource()
        dv.tsm:SetShown(HasTSM()); dv.auc:SetShown(HasAuc())
        dv.tsm:SetActive(DB.source == "TSM"); dv.auc:SetActive(DB.source ~= "TSM")
        dv.scan:SetAlpha(Hooks.AHOpen() and 1 or 0.5)   -- estompé tant que l'hôtel des ventes est fermé
        local byMat = dv.view == "buy" and AS.Any()   -- les compos décident : cases estompées, montrant les couleurs cherchées
        for q = 2, 4 do
            local w = dv["q" .. q]
            if byMat then w:SetChecked(AS.Q(q)) else w:SetChecked(DB["deQ" .. q]) end
            w:SetAlpha(byMat and 0.45 or 1)
        end
        dv.only:SetChecked(DB.deOnly)
        if not dv.rate:HasFocus() then dv.rate:SetText(Num(DB.deMinSold or 1)) end
        local nIgn = 0
        for _ in pairs(DB.deIgnore) do nIgn = nIgn + 1 end
        local buy, log, slot = dv.view == "buy", dv.view == "log", dv.view == "slot"
        local S = state.deSess
        local ignView = dv.ignView and not buy and not log and not slot
        dv.vBag:SetActive(not buy and not log and not slot); dv.vBuy:SetActive(buy); dv.vLog:SetActive(log); dv.vSlot:SetActive(slot)
        for _, w in ipairs(dv.bagUI) do w:SetShown(not buy and not log and not slot) end
        for _, w in ipairs({ dv.sf, dv.headF, dv.lines }) do w:SetShown(not slot) end
        for _, w in ipairs(dv.logUI) do w:Hide() end   -- la période se choisit en haut de l'onglet Bilan
        for _, w in ipairs({ dv.vBag, dv.vBuy, dv.vSlot, dv.info }) do w:SetShown(not log) end
        for _, w in ipairs(dv.logQs) do w:SetShown(log); w:SetActive(log and w.q == dv.logQ) end
        for _, w in ipairs({ dv.q2, dv.q3 }) do w:SetShown(not log) end
        dv.q4:SetShown(not log and not slot)
        dv.autoB:SetShown(buy); dv.autoB:SetChecked(DB.deAuto)
        dv.free:SetShown(slot); dv.free:SetChecked(DB.slotFree)
        dv.scan:SetShown(not log and not slot)
        if log then
            dv.tsm:Hide(); dv.auc:Hide()
            for _, b in ipairs(dv.logUI) do b:SetActive(b.per == dv.per) end
        end
        dv.info:SetPoint("RIGHT", dv, "TOPRIGHT", log and 0 or -200, -42)
        for _, w in ipairs(dv.buyUI) do w:SetShown(buy) end
        if not buy then dv.mPop:Hide() end
        AS.Bar()
        AS.Bind()
        dv.nextB:SetShown(buy and S and true or false); dv.miniB:SetShown(buy and S and true or false)
        dv.warn:SetShown(buy and not S)
        dv.fin:SetShown(buy and S and true or false)
        if not log then AS.LogLayout(false, false) end
        SL.sound:SetShown(slot); SL.f:SetShown(slot)
        if slot then
            dv.bar:Hide()
            dv.empty:Hide()
            dv.hint:SetText("« Lancer » désenchante vraiment l'objet affiché   ·   Le résultat vient du jeu, la machine ne fait que le montrer   ·   Tout est compté dans le Bilan")
            SL.Refresh()
            return
        end
        if buy then
            for eb, v in pairs({ [dv.margin] = DB.deMargin or 20, [dv.maxP] = DB.deMaxPrice or 5, [dv.budget] = DB.deBudget or 20 }) do
                if not eb:HasFocus() then eb:SetText(Num(v)) end
            end
            for eb, key in pairs({ [dv.lvlA] = "deLvlMin", [dv.lvlB] = "deLvlMax" }) do
                if not eb:HasFocus() then eb:SetText(DB[key] and Num(DB[key]) or ""); eb:SetBackdropBorderColor(unpack(DB[key] and C.accent or C.border)) end
            end
            dv.scan.text:SetText(Scanning() and "Arrêter le scan" or not next(AS.have) and "Scanner les " .. (#AS.On() > 0 and AS.Names(AS.On(), ", ") or "objets")
                or not AS.Covers() and AS.ScanText()
                or #AS.Missing() > 0 and "Ajouter les " .. AS.Names(AS.Missing(), ", ")
                or AS.todo > 0 and string.format("Vérifier la suite (%d)", AS.todo) or (AS.Any() or AS.Lvl()) and "Rescanner ces niveaux" or "Rescanner l'HV")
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
            if S and AS.state ~= "mats" and AS.state ~= "browse" and AS.state ~= "filter" then
                BuildRows()
                for _, e in ipairs(AS.rows) do list[#list + 1] = e end
            end
            SortList(list)
            for i = #list, 101, -1 do list[i] = nil end   -- les 100 premières selon le tri ; les suivantes remontent après chaque achat
        elseif log then list = BL.List(); AS.LogLayout(false, true)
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
        for _, e in ipairs(list) do if e.verdict == "de" then n = n + 1; total = total + e.gain end end
        dv.content:SetHeight(math.max(1, #list * ROWH))
        local maxS = math.max(0, #list * ROWH - dv.sf:GetHeight())
        if dv.sf:GetVerticalScroll() > maxS then dv.sf:SetVerticalScroll(maxS) end
        dv.list, dv.ignShown = list, ignView
        PaintRows()
        dv.SyncBar()
        dv.empty:SetShown(#list == 0)
        dv.lines:SetShown(#list > 0)
        AS.Skel(buy and S and #list == 0 and AS.Busy() and DB.animations ~= false)
        if buy and (not S or dv.skel and dv.skel:IsShown()) then dv.empty:Hide() end
        AS.emptyT = (log and (dv.per and "Rien sur cette période." or "Aucun achat ni désenchantement enregistré pour l'instant.") or ignView and "Aucun objet ignoré." or buy and (Scanning() and "Scan de l'hôtel des ventes en cours... " .. AS.Prog()
            or next(AS.have) and WhyEmpty() or "Coche les qualités voulues, puis clique sur « Scanner » en haut à droite.") or "Aucun objet à désenchanter dans tes sacs avec ces filtres.")
        dv.empty:SetText(AS.emptyT .. (buy and AS.AutoText() or ""))
        for key, h in pairs(dv.heads) do
            local on = (log and dv.logSort or not log and (DB.deSort or "gain")) == key and not ignView
            h.fs:SetTextColor(unpack(on and C.accent or C.chalk))
            h.fs:SetText(log and h.logT or buy and h.buyT or h.bagT)
        end
        dv.hn:SetText(log and "OBJET" or buy and "OBJET À L'HV" or "OBJET DU SAC")
        local rk = buy and DB.ranks ~= false
        if rk then dv.hn:SetText("OBJET") end   -- plus court : le bouton Compos garde sa place
        dv.hn:SetPoint("LEFT", rk and 77 or 47, 0)
        if not dv.hr then dv.hr = Label(dv.headF, 10, C.chalk, "CENTER"); dv.hr:SetPoint("CENTER", dv.headF, "LEFT", 21, 0); dv.hr:SetText("RANG") end
        dv.hr:SetShown(rk and true or false)
        dv.ha:SetText(log and "OBTENU" or buy and "" or "CONSEIL")
        dv.hint:SetText(buy and (S and "Achat immédiat, sans confirmation   ·   × : ignorer" or "« Acheter » : achat immédiat, sans confirmation   ·   Clic : voir à l'HV   ·   × : ignorer cet objet") or log and "Survol : détail   ·   Maj + clic : lien   ·   × : retirer la ligne   ·   « Reçu » : commission déduite   ·   « Vente conseil » : prix à l'unité" or dv.hintBag)
        AS.Gauge()
        if buy and S then dv.hint:SetText("") end   -- la jauge prend sa place
        if buy then
            AS.NextText()
            AS.MatPaint()
            AS.MiniPaint()
            local t
            if not S then t = "Session non commencée"
            elseif AS.state == "mats" then t = "Lecture du prix des compos..."
            elseif AS.state == "browse" then
                t = "Lecture de l'HV : \1 objets" .. (DB.animations ~= false and " · " .. AS.Prog() or "")
                AS.Count("totV", AS.total or 0, 0.7)
            elseif AS.state == "filter" then t = "Tri des objets..."
            elseif AS.state == "search" then t = string.format("Vérification %d / %d · %d annonce%s", AS.idx, #AS.keys, AS.count or 0, (AS.count or 0) > 1 and "s" or "")
            else
                t = string.format("%d annonce%s", AS.count or 0, (AS.count or 0) > 1 and "s" or "")
                if #AS.rows > 100 then t = t .. string.format(" · 100 premières lignes sur %d", #AS.rows)
                elseif (AS.count or 0) > #AS.rows then t = t .. string.format(" sur %d ligne%s", #AS.rows, #AS.rows > 1 and "s" or "") end
                if AS.time then local m = math.floor((GetTime() - AS.time) / 60); t = t .. " · scan " .. (m < 1 and "à l'instant" or "il y a " .. m .. " min") .. (AS.What() and " (" .. AS.What() .. ")" or "") end
            end
            if S then t = t .. string.format(" · %d acheté%s%s · dépensé %s sur %s", S.n, S.n > 1 and "s" or "", S.gain > 0 and " · gain |cff4ade80+|r\2" or "", S.spent > 0 and Money(S.spent) or "0", Money(S.budget)) end
            AS.Count("gainV", S and S.gain or 0, 0.7)
            dv.infoT = t
            AS.InfoSet()
        elseif log then BL.Paint(list); dv.hint:SetText(BL.Info())
        elseif ignView then dv.info:SetText("Objets ignorés : clique sur « Remettre » pour qu'un objet revienne dans la liste.")
        else
            local t = string.format("%d objet%s", #list, #list > 1 and "s" or "")
            if state.deRank then t = t .. " · Enchantement " .. state.deRank end
            t = t .. string.format(" · %d à désenchanter", n)
            if n > 0 then t = t .. " : +" .. Money(total) .. " par rapport à la vente" end
            local st = SV.Status()
            if st then t = t .. " · " .. (SV.on and "|cff8cb8ff" or "|cffadb5c2") .. "Récupérateur : " .. st .. "|r" end
            if not state.deKnown then t = t .. " · |cffffb35cventes par jour indisponibles (données TSM absentes)|r" end
            dv.info:SetText(t)
        end
    end
    Hooks.RefreshDez = RefreshDez
    Hooks.DezSoon = function()
        if state.deSoon or not dv or dv.view == "buy" or DB.tab ~= "de" and not Hooks.Bil.Dez() or not frame:IsShown() then return end
        state.deSoon = true
        C_Timer.After(0.25, function() state.deSoon = false; RefreshDez() end)
    end

    Hooks.BuildDez = function()
        dv = CreateFrame("Frame", nil, frame)
        dv:SetPoint("TOPLEFT", 21, -104); dv:SetPoint("BOTTOMRIGHT", -21, 13)
        dv:Hide()
        frame.dv = dv
        dv.tsm = FlatButton(dv, 60, 24, "TSM"); dv.tsm:SetPoint("TOPLEFT", 0, 0)
        dv.tsm:SetScript("OnClick", function() DB.source = "TSM"; Changed() end)
        dv.auc = FlatButton(dv, 90, 24, "Auctionator"); dv.auc:SetPoint("LEFT", dv.tsm, "RIGHT", 5, 0)
        dv.auc:SetScript("OnClick", function() DB.source = "Auctionator"; Changed() end)
        local prev = dv.auc
        for _, c in ipairs({ { "q2", "Vert", "deQ2" }, { "q3", "Bleu", "deQ3" }, { "q4", "Violet", "deQ4" }, { "only", "À dez seulement", "deOnly" } }) do
            local ch = Checkbox(dv, c[2])
            ch:SetPoint("LEFT", prev, "RIGHT", prev == dv.auc and 14 or 6, 0)
            ch:SetScript("OnClick", function() AS.QClick(c[3]) end)
            dv[c[1]] = ch; prev = ch
            local col = ({ q2 = { 0.12, 1, 0 }, q3 = { 0.29, 0.64, 1 }, q4 = { 0.78, 0.49, 1 } })[c[1]]   -- couleur de la rareté
            if col then ch.tcol = { col[1], col[2], col[3], 1 }; ch.hv.aApply(ch.hv, 0) end
        end
        local ab = Checkbox(dv, "Auto"); ab:SetPoint("LEFT", dv.q4, "RIGHT", 6, 0); ab:Hide(); dv.autoB = ab
        ab:SetScript("OnClick", function()
            DB.deAuto = not DB.deAuto
            AS.autoN, AS.autoRun = 0, nil
            if DB.deAuto and not Scanning() then AS.autoAt = math.min(AS.autoAt or 0, GetTime() + 1) end   -- premier scan tout de suite
            RefreshDez()
        end)
        ab:HookScript("OnEnter", function(self)
            local T = EtchebestCookMasterTip
            T:SetOwner(self, "ANCHOR_BOTTOM"); T:AddLine("Scan automatique", 1, 1, 1)
            T:AddLine("Tant que rien n'est rentable, le scan repart tout seul après le précédent, avec tes niveaux et tes compos ou tes couleurs : 5 secondes si tu cherches les bleus sans les verts, 15 secondes sinon.", 0.8, 0.8, 0.8, true)
            T:AddLine("Le son de gros gain du Casino te prévient dès qu'une annonce rentable apparaît, et le scan s'arrête. Il reprend quand la liste est vide. Rien n'est jamais acheté sans ton clic. Son volume se règle dans le Casino.", 0.8, 0.8, 0.8, true)
            T:AddLine("Garde l'hôtel des ventes et cette page ouverts. Une recherche faite ailleurs à l'HV sera interrompue.", 1, 0.7, 0.36, true)
            T:Show()
        end)
        ab:HookScript("OnLeave", function() EtchebestCookMasterTip:Hide() end)
        local fr = Checkbox(dv, "Casino libre"); fr:SetPoint("LEFT", dv.q3, "RIGHT", 6, 0); fr:Hide(); dv.free = fr
        fr:SetScript("OnClick", function()
            DB.slotFree = not DB.slotFree
            state.deLock = math.max(state.deLock or 0, GetTime() + 0.5)
            RefreshDez()
        end)
        fr:HookScript("OnEnter", function(self)
            local T = EtchebestCookMasterTip
            T:SetOwner(self, "ANCHOR_BOTTOM"); T:AddLine("Casino libre", 1, 1, 1)
            T:AddLine("Éteint : seulement les objets qui rapportent plus au dez qu'à la vente.", 0.8, 0.8, 0.8, true)
            T:AddLine("Allumé : tous les verts et bleus de tes sacs, même s'ils valent plus à la vente. Les objets d'un ensemble, les violets et les objets ignorés ne sont jamais proposés.", 1, 0.7, 0.36, true)
            T:Show()
        end)
        fr:HookScript("OnLeave", function() EtchebestCookMasterTip:Hide() end)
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
            EtchebestCookMasterTip:SetOwner(self, "ANCHOR_BOTTOM"); EtchebestCookMasterTip:AddLine("Ventes par jour minimum", 1, 1, 1)
            EtchebestCookMasterTip:AddLine("En dessous, l'objet part trop rarement : son prix HV n'est pas compté dans le conseil. Moyenne régionale de TSM. 0 = toujours compter l'HV. Exemple : 0,5 = une vente tous les deux jours.", 0.8, 0.8, 0.8, true); EtchebestCookMasterTip:Show()
        end)
        eb:SetScript("OnLeave", function() EtchebestCookMasterTip:Hide() end)
        dv.rate = eb
        local rl = Label(dv, 11, C.text, "RIGHT"); rl:SetPoint("RIGHT", eb, "LEFT", -8, 0); rl:SetText("Vendus/jour min")
        dv.bagUI = { dv.only, dv.ign, eb, rl }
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
                if v then DB[key] = math.max(lo, math.min(hi, def and v or math.floor(v))) elseif not def then DB[key] = nil end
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
                if self.cancel then if def then DB[key] = self.prev or DB[key] else DB[key] = self.prev end else Take(self) end
                self.cancel = nil
                self:SetText((DB[key] or def) and Num(DB[key] or def) or "")
                if not dv.quiet then Changed() end
            end)
            f:SetScript("OnEnter", function(self) EtchebestCookMasterTip:SetOwner(self, "ANCHOR_BOTTOM"); EtchebestCookMasterTip:AddLine(tip, 1, 1, 1, true); EtchebestCookMasterTip:Show() end)
            f:SetScript("OnLeave", function() EtchebestCookMasterTip:Hide() end)
            return f
        end
        -- cliquer sur un bouton ne quitte pas un champ : on valide ce qui est tapé avant d'agir
        function dv.Commit()
            dv.quiet = true
            for _, f in ipairs({ dv.margin, dv.maxP, dv.budget, dv.lvlA, dv.lvlB }) do if f:HasFocus() then f:ClearFocus() end end
            dv.quiet = nil
        end
        dv.fin = FlatButton(dv, 88, 24, "Terminer"); dv.fin:SetPoint("TOPRIGHT", 0, 0)
        dv.fin:SetScript("OnClick", function()
            if state.deBuying then return end
            local S = state.deSess
            state.deSess = nil
            if S and S.n > 0 then Chat(string.format("session dez terminée : %d achat%s, %s dépensés. Récupère les objets dans ta boîte aux lettres.", S.n, S.n > 1 and "s" or "", Money(S.spent))) end
            ScanStop(next(AS.have) and "done" or "idle")
        end)
        dv.maxP = Field(dv, 44, "deMaxPrice", 5, 0.01, 99999, "Prix maximum pour un seul objet, en or. La liste se met à jour sans rescanner.")
        dv.maxP:SetPoint("TOPRIGHT", -98, 0)
        local ml = Label(dv, 11, C.text, "RIGHT"); ml:SetPoint("RIGHT", dv.maxP, "LEFT", -8, 0); ml:SetText("Max (po)")
        dv.margin = Field(dv, 40, "deMargin", 20, 0, 999, "Marge minimum entre le prix d'achat et la valeur moyenne du dez, en %. 0 = tout ce qui ne perd pas en moyenne. La liste se met à jour sans rescanner.")
        dv.margin:SetPoint("RIGHT", ml, "LEFT", -14, 0)
        local gl = Label(dv, 11, C.text, "RIGHT"); gl:SetPoint("RIGHT", dv.margin, "LEFT", -8, 0); gl:SetText("Marge %")
        for _, w in ipairs({ dv.maxP, ml, dv.margin, gl }) do dv.buyUI[#dv.buyUI + 1] = w end
        -- choix de la vue, à gauche de la ligne d'infos
        dv.vBag = FlatButton(dv, 72, 20, "Mes sacs"); dv.vBag:SetPoint("TOPLEFT", 0, -32)
        dv.vBuy = FlatButton(dv, 66, 20, "Acheter"); dv.vBuy:SetPoint("LEFT", dv.vBag, "RIGHT", 5, 0)
        dv.vBag:SetScript("OnClick", function() dv.view = nil; dv.sf:SetVerticalScroll(0); RefreshDez() end)
        dv.vBuy:SetScript("OnClick", function() dv.view = "buy"; dv.ignView = nil; dv.sf:SetVerticalScroll(0); RefreshDez() end)
        -- avertissement avant la session d'achat
        local wn = CreateFrame("Frame", nil, dv, "BackdropTemplate")
        wn:SetSize(500, 262); wn:SetPoint("TOP", 0, -102); wn:SetFrameLevel(dv:GetFrameLevel() + 20); wn:EnableMouse(true)
        Skin(wn, Hooks.fx and C.card or C.panel, C.border, "s")
        local wt = Label(wn, 14, { 1, 0.70, 0.36, 1 }, "CENTER"); wt:SetPoint("TOP", 0, -18); wt:SetText("Avant de commencer la session")
        for i, t in ipairs({ "Chaque clic sur « Acheter » dépense ton or tout de suite, sans confirmation.",
            "La valeur du dez est une moyenne : un objet peut rapporter moins que son prix.",
            "Avec Auctionator, le prix des compos est relu au début de chaque scan.",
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
            if next(AS.have) and AS.Covers() and AS.time and GetTime() - AS.time < 1800 then
                if #AS.Missing() > 0 then ScanStart(true) else Changed() end
            else ScanStart() end
            RefreshDez()
        end)
        dv.warn, dv.go = wn, go

        dv.vLog = FlatButton(dv, 54, 20, "Bilan"); dv.vLog:SetPoint("LEFT", dv.vBuy, "RIGHT", 5, 0)
        dv.vLog:SetScript("OnClick", function() dv.view = "log"; dv.ignView = nil; dv.sf:SetVerticalScroll(0); RefreshDez() end)
        dv.logUI = {}
        dv.logQs = {}
        for i, c in ipairs({ { "Aujourd'hui", 90, 1 }, { "Hier", 54, "h" }, { "7 jours", 66, 7 }, { "30 jours", 72, 30 }, { "Tout", 54 } }) do
            local b = FlatButton(dv, c[2], 24, c[1])
            if i == 1 then b:SetPoint("TOPLEFT", 0, 0) else b:SetPoint("LEFT", dv.logUI[i - 1], "RIGHT", 5, 0) end
            b.per = c[3]
            b:SetScript("OnClick", function() dv.per = c[3]; dv.sf:SetVerticalScroll(0); BL.Go(); RefreshDez() end)
            dv.logUI[i] = b
        end
        for i, c in ipairs({ { "Bleu", 54, 3, { 0.29, 0.64, 1 } }, { "Vert", 54, 2, { 0.12, 1, 0 } }, { "Toutes", 66 } }) do
            local b = FlatButton(dv, c[2], 20, c[1])
            if i == 1 then b:SetPoint("TOPRIGHT", -13, -61) else b:SetPoint("RIGHT", dv.logQs[i - 1], "LEFT", -5, 0) end
            b.q = c[3]
            b:SetScript("OnClick", function() dv.logQ = c[3]; dv.sf:SetVerticalScroll(0); BL.Go(); RefreshDez() end)
            dv.logQs[i] = b
        end

        dv.vSlot = FlatButton(dv, 62, 20, "Casino"); dv.vSlot:SetPoint("LEFT", dv.vBuy, "RIGHT", 5, 0); dv.vLog:Hide()   -- le bilan du dez vit dans l'onglet Bilan
        dv.vSlot:SetScript("OnClick", function() dv.view = "slot"; dv.ignView = nil; RefreshDez() end)
        SL.Build()
        dv.info = Label(dv, 10, C.muted, "LEFT")
        dv.info:SetPoint("LEFT", dv.vSlot, "RIGHT", 13, 0); dv.info:SetWordWrap(false)
        -- Mise à jour des prix des composants (hôtel des ventes ouvert)
        local sc = FlatButton(dv, 190, 20, "Scanner")
        sc:SetPoint("TOPRIGHT", 0, -32)
        dv.scanN = #MATS
        sc:SetScript("OnClick", function()
            dv.Commit()
            AS.autoN = 0
            if dv.view ~= "buy" then
                if not Scanning() then Hooks.ScanComponents(Hooks.DezTargets) end
            elseif Scanning() then
                if DB.deAuto then DB.deAuto = false; Chat("scan auto coupé.") end   -- « Arrêter » veut dire arrêter
                ScanStop("done")
            elseif state.deSess then
                if IsShiftKeyDown() or not next(AS.have) or not AS.Covers() then ScanStart(nil, IsShiftKeyDown())
                elseif #AS.Missing() > 0 then ScanStart(true)
                elseif AS.todo > 0 then Verify() else ScanStart() end
            else Chat("lis l'avertissement et commence la session d'abord.") end
        end)
        sc:HookScript("OnEnter", function(self)
            if dv.view == "buy" then
                EtchebestCookMasterTip:SetOwner(self, "ANCHOR_BOTTOM")
                EtchebestCookMasterTip:AddLine("Scanner l'hôtel des ventes", 1, 1, 1)
                EtchebestCookMasterTip:AddLine("Cherche les armes et armures vendues moins cher que leur valeur au dez. Les " .. MAXKEYS .. " objets les plus prometteurs sont vérifiés d'affilée.", 0.75, 0.75, 0.75, true)
                EtchebestCookMasterTip:AddLine("Le scan reste en mémoire : change la marge, le prix ou la qualité, la liste se trie toute seule.", 0.75, 0.75, 0.75, true)
                EtchebestCookMasterTip:AddLine("Avec des niveaux choisis, seuls ces niveaux sont lus : c'est plus rapide. Les rares objets sans niveau requis peuvent manquer ; vide les cases « Niveau » pour tout lire.", 0.75, 0.75, 0.75, true)
                if next(AS.have) then EtchebestCookMasterTip:AddLine("Maj + clic : tout relire, même ce qui n'a pas changé.", 0.6, 0.8, 1, true) end
                EtchebestCookMasterTip:Show()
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
            EtchebestCookMasterTip:SetOwner(self, "ANCHOR_BOTTOM")
            EtchebestCookMasterTip:AddLine("Scanner les composants et mes objets", 1, 1, 1)
            EtchebestCookMasterTip:AddLine("Cherche dans Auctionator toutes les poussières, essences, éclats et cristaux, plus les objets non liés de la liste, puis relit les prix.", 0.75, 0.75, 0.75, true)
            if noPrice > 0 then EtchebestCookMasterTip:AddLine(noPrice .. " composant" .. (noPrice > 1 and "s" or "") .. " sans prix connu.", 1, 0.7, 0.36) end
            if oldest and DB.source ~= "TSM" then EtchebestCookMasterTip:AddLine("Prix Auctionator le plus ancien : " .. (oldest == 0 and "aujourd'hui" or oldest .. " jour" .. (oldest > 1 and "s" or "")) .. ".", 0.75, 0.75, 0.75) end
            if not Hooks.AHOpen() then EtchebestCookMasterTip:AddLine("Ouvre l'hôtel des ventes pour lancer le scan.", 1, 0.5, 0.45) end
            EtchebestCookMasterTip:Show()
        end)
        sc:HookScript("OnLeave", function() EtchebestCookMasterTip:Hide() end)
        dv.scan = sc
        dv.info:SetPoint("RIGHT", dv, "TOPRIGHT", -200, -42)
        if ROUND then dv.panelT = Hooks.FxPanel(dv, 0, -65, -13, 25) end
        local pg = CreateFrame("Frame", nil, dv); pg:SetPoint("TOPLEFT", 0, -56); pg:SetPoint("TOPRIGHT", -13, -56); pg:SetHeight(5); pg:Hide(); dv.prog = pg
        local pb = pg:CreateTexture(nil, "BACKGROUND"); pb:SetAllPoints(); pb:SetColorTexture(1, 1, 1, 0.08)
        pg.fill = pg:CreateTexture(nil, "ARTWORK"); pg.fill:SetPoint("TOPLEFT"); pg.fill:SetPoint("BOTTOMLEFT"); pg.fill:SetWidth(1); pg.fill:SetColorTexture(AR())
        OnAccent(function() pg.fill:SetColorTexture(AR()) end)

        local head = CreateFrame("Frame", nil, dv); dv.headF = head
        head:SetPoint("TOPLEFT", 0, -70); head:SetPoint("TOPRIGHT", -18, -70); head:SetHeight(20)
        local hn = Label(head, 10, C.chalk, "LEFT"); hn:SetPoint("LEFT", 47, 0); dv.hn = hn
        local ha = Label(head, 10, C.chalk, "CENTER"); ha:SetPoint("RIGHT", -30, 0); ha:SetWidth(114); dv.ha = ha
        -- recherche par niveau, au-dessus des boutons « Acheter »
        dv.lvlB = Field(head, 34, "deLvlMax", nil, 1, 999); dv.lvlB:SetPoint("RIGHT", -8, 0)
        local la = Label(head, 10, C.chalk, "CENTER"); la:SetPoint("RIGHT", dv.lvlB, "LEFT", -5, 0); la:SetText("à")
        dv.lvlA = Field(head, 34, "deLvlMin", nil, 1, 999); dv.lvlA:SetPoint("RIGHT", la, "LEFT", -5, 0)
        local ln = Label(head, 10, C.chalk, "RIGHT"); ln:SetPoint("RIGHT", dv.lvlA, "LEFT", -6, 0); ln:SetText("NIVEAU")
        for _, f in ipairs({ dv.lvlA, dv.lvlB }) do
            f:SetHeight(20); f:SetMaxLetters(3)
            f:SetScript("OnEnter", AS.LvlTip)
        end
        AS.BuildMats(head, dv)
        dv.lvlA:SetScript("OnTabPressed", function() dv.lvlB:SetFocus() end); dv.lvlB:SetScript("OnTabPressed", function() dv.lvlA:SetFocus() end)
        for _, w in ipairs({ dv.lvlA, dv.lvlB, la, ln }) do dv.buyUI[#dv.buyUI + 1] = w end
        dv.heads = {}
        for _, c in ipairs(COLD) do
            local h = CreateFrame("Button", nil, head)
            h:SetSize(c[4] + 6, 20); h:SetPoint("RIGHT", -c[3] + 2, 0)
            h.fs = Label(h, 10, C.chalk, "RIGHT"); h.fs:SetPoint("RIGHT", -2, 0)
            h.bagT, h.buyT = c[2], ({ gain = "PROFIT", rate = "MARGE", ah = "PRIX HV", de = "VAL. DEZ" })[c[1]] or c[2]
            h.logT = ({ gain = "VENTE CONSEIL", rate = "MARGE", ah = "REÇU", de = "PAYÉ", vendor = "PROFIT" })[c[1]]
            h:SetScript("OnClick", function()
                AS.Flip(0.5)
                if dv.view == "log" then   -- décroissant, croissant, puis retour à l'ordre des dates
                    if dv.logSort ~= c[1] then dv.logSort, dv.logUp = c[1], false
                    elseif not dv.logUp then dv.logUp = true
                    else dv.logSort, dv.logUp = nil, nil end
                elseif (DB.deSort or "gain") == c[1] then DB.deDesc = not (DB.deDesc ~= false) else DB.deSort, DB.deDesc = c[1], true end
                RefreshDez()
            end)
            dv.heads[c[1]] = h
        end
        OnAccent(function() if DB.tab == "de" or Hooks.Bil.Dez() then RefreshDez() end end)

        local sf = CreateFrame("ScrollFrame", nil, dv)
        sf:SetPoint("TOPLEFT", 0, -96); sf:SetPoint("BOTTOMRIGHT", -18, 30)
        local content = CreateFrame("Frame", nil, sf); content:SetSize(700, 10); sf:SetScrollChild(content)
        sf:SetScript("OnSizeChanged", function(_, w) content:SetWidth(math.max(1, w)) end)
        dv.sf, dv.content = sf, content
        local bar = CreateFrame("Slider", nil, dv, "BackdropTemplate")
        bar:SetOrientation("VERTICAL"); bar:SetPoint("TOPRIGHT", 0, -96); bar:SetPoint("BOTTOMRIGHT", 0, 30); bar:SetWidth(5)
        Skin(bar, { 1, 1, 1, 0.04 }, { 0, 0, 0, 0 }, "flat")
        bar:SetThumbTexture(FLAT)
        local thumb = bar:GetThumbTexture(); thumb:SetSize(5, 40)
        bar:SetMinMaxValues(0, 0); bar:SetValueStep(1); bar:SetValue(0); bar:Hide()
        bar.hv = { aCur = 0, aTarget = 0, aApply = function(_, t) thumb:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.8 + 0.2 * t) end }
        bar.hv.aApply(bar.hv, 0)
        OnAccent(function() bar.hv.aApply(bar.hv, bar.hv.aCur or 0) end)
        bar:HookScript("OnEnter", function() AnimTo(bar.hv, 1) end); bar:HookScript("OnLeave", function() AnimTo(bar.hv, 0) end)
        bar:SetScript("OnValueChanged", function(_, v) if math.abs(v - (sf:GetVerticalScroll() or 0)) > 0.5 then sf:SetVerticalScroll(v) end end)
        dv.bar = bar
        function dv.SyncBar()
            local max = dv.view ~= "slot" and dv.list and math.max(0, #dv.list * ROWH - (sf:GetHeight() or 0)) or 0
            bar:SetShown(max > 0)
            if bar.max ~= max then bar.max = max; bar:SetMinMaxValues(0, max) end
            local v = math.min(max, sf:GetVerticalScroll() or 0)
            if math.abs((bar:GetValue() or 0) - v) > 0.5 then bar:SetValue(v) end
        end
        sf:HookScript("OnVerticalScroll", function() PaintRows(); dv.SyncBar() end)
        sf:HookScript("OnSizeChanged", function() PaintRows(); dv.SyncBar() end)
        -- traits entre les colonnes, marge de 8 px en haut et en bas
        local lines = CreateFrame("Frame", nil, dv); dv.lines = lines; lines:SetAllPoints(sf); lines:SetFrameLevel(sf:GetFrameLevel() + 3)
        for _, c in ipairs(COLD) do
            for _, x in ipairs(c[1] == "gain" and { c[3] - 6, c[3] + c[4] + 7 } or { c[3] + c[4] + 7 }) do
                local t = lines:CreateTexture(nil, "OVERLAY")
                t:SetColorTexture(C.chalk[1], C.chalk[2], C.chalk[3], 0.14); t:SetWidth(1); NoSnap(t)
                t:SetPoint("TOPRIGHT", -x, -8); t:SetPoint("BOTTOMRIGHT", -x, 8)
            end
        end
        dv.empty = Label(dv, 12, C.muted, "CENTER"); dv.empty:SetPoint("CENTER", 0, -20); dv.empty:Hide()
        local nb = FlatButton(dv, 340, 22, ""); nb:SetPoint("BOTTOMRIGHT", -18, -3); nb:Hide(); dv.nextB = nb
        nb.text:SetWidth(324); nb.text:SetWordWrap(false)
        nb:SetScript("OnClick", AS.Press)
        nb:HookScript("OnEnter", function(self)
            local T = EtchebestCookMasterTip
            T:SetOwner(self, "ANCHOR_TOP"); T:AddLine("Acheter le suivant", 1, 1, 1)
            T:AddLine("Achète la première ligne qui tient dans ton budget. Un clic = un seul achat, sans confirmation.", 0.8, 0.8, 0.8, true)
            T:AddLine(DB.deKey and "Touche : " .. AS.KeyText(DB.deKey) .. ". Elle se change dans Options, section Désenchantement." or "Tu peux lui donner une touche dans Options, section Désenchantement.", 1, 0.7, 0.36, true)
            T:Show()
        end)
        nb:HookScript("OnLeave", function() EtchebestCookMasterTip:Hide() end)
        local mb = FlatButton(dv, 55, 22, "Mini"); mb:SetPoint("RIGHT", nb, "LEFT", -8, 0); mb:Hide(); dv.miniB = mb
        mb:SetScript("OnClick", AS.MiniOn)
        mb:HookScript("OnEnter", function(self)
            local T = EtchebestCookMasterTip
            T:SetOwner(self, "ANCHOR_TOP"); T:AddLine("Mini fenêtre d'achat", 1, 1, 1)
            T:AddLine("Réduit l'addon à une petite liste d'achat. La session, l'auto scan et ta touche continuent.", 0.8, 0.8, 0.8, true); T:Show()
        end)
        mb:HookScript("OnLeave", function() EtchebestCookMasterTip:Hide() end)
        dv:HookScript("OnUpdate", function() if dv.view == "buy" then AS.WaitFill() elseif dv.scan.wait then dv.scan.wait:Hide() end end)
        dv:HookScript("OnHide", AS.Bind)   -- onglet quitté ou fenêtre fermée : la touche est rendue tout de suite
        local hint = Label(dv, 10, C.muted, "LEFT"); hint:SetPoint("BOTTOMLEFT", 2, 2)
        BL.Build()
        -- les quatre vues glissent comme les onglets
        dv.lastV = 1
        for i, b in ipairs({ dv.vBag, dv.vBuy, dv.vLog, dv.vSlot }) do
            b:HookScript("OnClick", function()
                local d = i - dv.lastV
                dv.lastV = i
                if d == 0 then return end
                if i < 4 then Hooks.SlideIn("slidev", dv.sf, { 0, -96 - (dv.off or 0), -18, 30 }, d > 0 and 1 or -1) end
                if i == 3 then BL.Go(); BL.Scale() end
            end)
        end
        dv.hint, dv.hintBag = hint, ("Clic : chercher l'objet et ses compos à l'HV   ·   Maj + clic : lien   ·   « Désenchanter » : détruit l'objet   ·   × : ignorer")
    end
end
Hooks.InitDez()

---------------------------------------------------------------------
-- Onglet « Vendre » : compos et crafts des sacs, prix relu à l'HV, un clic = une mise en vente
---------------------------------------------------------------------
Hooks.InitSell = function()
    local SE = { price = {}, rows = {}, top = 0, view = "s", lock = 0 }
    Hooks.Sell = SE
    local AS, BL, sv = Hooks.DezBuyState(), Hooks.DezBilan, nil
    local ROWH, DUR = 34, { "12 h", "24 h", "48 h" }
    local COLS = { { "net", 158, 92 }, { "price", 261, 76 }, { "low", 348, 76 }, { "cost", 435, 76 }, { "rate", 522, 56 } }
    local function Me() return UnitGUID and UnitGUID("player") or (UnitName and UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?") end
    local function Num(v) return v >= 10 and string.format("%d", v + 0.5) or (string.format("%.1f", v):gsub("%.0$", ""):gsub("%.", ",")) end
    local function Grey(t) return "|cff8b919c" .. t .. "|r" end
    -- l'HV ne répond qu'à une recherche à la fois : on laisse passer les scans du dez
    local function Free() return Hooks.AHOpen() and not AS.Busy() and AS.state ~= "search" and AS.state ~= "prep" and not state.deBuying end

    -- Ce que la compo ou le craft a coûté à l'unité (nil si inconnu)
    function SE.Costs()
        local sum, n, o = {}, {}, {}
        for _, b in ipairs(DB.deBuys) do
            if b.price and b.got and #b.got == 1 then local g = b.got[1]; sum[g[1]] = (sum[g[1]] or 0) + b.price; n[g[1]] = (n[g[1]] or 0) + g[2] end
        end
        for id, v in pairs(sum) do o[id] = v / n[id] end
        return o
    end
    function SE.Bags()
        local by, out, prod, cost = {}, {}, J().prod, SE.Costs()
        for bag = 0, 5 do
            for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
                local ci = C_Container.GetContainerItemInfo(bag, slot)
                local id = ci and ci.itemID
                if id and (BL.mat[id] or prod[id]) and not ci.isBound then
                    local o = by[id]
                    if not o then
                        local name, _, q = C_Item.GetItemInfo(id)
                        local a = not BL.mat[id] and Advice(id)
                        o = { id = id, n = 0, bag = bag, slot = slot, name = name or ItemName(id), q = q or 1, icon = ci.iconFileID or select(5, C_Item.GetItemInfoInstant(id)),
                            cost = BL.mat[id] and cost[id] or a and a.unit or nil, rate = GetSoldPerDay(id), mat = BL.mat[id] }
                        by[id] = o; out[#out + 1] = o
                    end
                    o.n = o.n + (ci.stackCount or 1)
                end
            end
        end
        for _, o in ipairs(out) do SE.Price(o) end
        table.sort(out, function(a, b) local x, y = (a.u or 0) * a.n, (b.u or 0) * b.n; if x ~= y then return x > y end return a.name < b.name end)
        return out
    end
    -- Prix conseillé : le même que le moins cher de l'HV. Sans annonce en face : le dernier prix connu, ou le coût du craft plus la marge
    function SE.Price(o)
        local P, m = SE.price[o.id], GetAHPrice(o.id, "sell")
        o.fresh = P and GetTime() - P.t < 90 or false
        o.low = P and P.low or nil
        local u = P and (P.low or P.mine) or not P and m or nil
        if not u then
            local a = not o.mat and Advice(o.id)
            u = a and a.rec or m
            if u and u >= 100 then u = math.ceil(u / 100) * 100 end
        end
        o.u = u and math.max(1, math.floor(u + 0.5)) or nil
        o.market = m
        o.net = o.u and math.floor(o.u * o.n * (1 - AHCut()) + 0.5) or nil
        o.bad = o.u and m and P and P.low and P.low < m * 0.6 or false   -- quelqu'un casse le prix : on demande confirmation
        o.loss = o.u and o.cost and o.u * (1 - AHCut()) < o.cost or false
    end

    -----------------------------------------------------------------
    -- Lecture des prix à l'HV, un objet après l'autre
    -----------------------------------------------------------------
    function SE.Ids()   -- objets affichés dont le prix n'est pas connu ou date
        local out, seen = {}, {}
        for _, o in ipairs(SE.list or {}) do
            local P = SE.price[o.id]
            if not seen[o.id] and (not P or GetTime() - P.t > 60) then seen[o.id] = true; out[#out + 1] = o.id end
        end
        return out
    end
    function SE.Read(id)
        local low, mine, n = nil, nil, C_AuctionHouse.GetNumCommoditySearchResults and C_AuctionHouse.GetNumCommoditySearchResults(id) or 0
        for i = 1, math.min(n, 60) do
            local r = C_AuctionHouse.GetCommoditySearchResultInfo(id, i)
            if r and r.unitPrice then
                if r.containsOwnerItem or r.containsAccountItem then mine = mine or r.unitPrice end
                if not low and not ((r.containsOwnerItem or r.containsAccountItem) and (r.numOwnerItems or r.quantity or 0) >= (r.quantity or 0)) then low = r.unitPrice end
            end
        end
        if n == 0 and SE.key then
            for i = 1, math.min(C_AuctionHouse.GetNumItemSearchResults(SE.key) or 0, 60) do
                local r = C_AuctionHouse.GetItemSearchResultInfo(SE.key, i)
                local p = r and r.buyoutAmount and r.buyoutAmount / math.max(1, r.quantity or 1)
                if p and p > 0 then
                    if r.containsOwnerItem or r.containsAccountItem then mine = math.min(mine or p, p) else low = math.min(low or p, p) end
                end
            end
        end
        SE.price[id] = { low = low, mine = mine, t = GetTime() }
    end
    function SE.Tick()
        C_Timer.After(0.3, SE.Tick)
        if not sv or not sv:IsShown() or not frame:IsShown() then return end
        if SE.asked and GetTime() > SE.asked + 5 then   -- pas de réponse : prix connu gardé, on passe au suivant
            Log("vente : pas de réponse de l'HV pour " .. tostring(SE.cur)); SE.price[SE.cur] = SE.price[SE.cur] or { t = GetTime() }; SE.price[SE.cur].t = GetTime(); SE.asked = nil; SE.Refresh()
        end
        if SE.asked or not Free() or not (C_AuctionHouse and C_AuctionHouse.SendSearchQuery and C_AuctionHouse.MakeItemKey) then return end
        if C_AuctionHouse.IsThrottledMessageSystemReady and not C_AuctionHouse.IsThrottledMessageSystemReady() then return end
        if SE.ownAsk and C_AuctionHouse.QueryOwnedAuctions then
            SE.ownAsk = nil
            pcall(C_AuctionHouse.QueryOwnedAuctions, {})
            return
        end
        local id = SE.want or SE.Ids()[1]
        if not id then return end
        SE.want = nil
        SE.cur, SE.key, SE.asked = id, C_AuctionHouse.MakeItemKey(id), GetTime()
        AS.own, AS.loaded = true, nil
        local so = Enum.AuctionHouseSortOrder
        local ok, err = pcall(C_AuctionHouse.SendSearchQuery, SE.key, so and { { sortOrder = so.Price or so.Buyout or 0, reverseSort = false } } or {}, false)
        AS.own = false
        if not ok then Log("vente, recherche : " .. tostring(err)); SE.asked = nil; SE.price[id] = { t = GetTime() } end
    end

    -----------------------------------------------------------------
    -- Mise en vente et annulation : toujours pendant un vrai clic
    -----------------------------------------------------------------
    function SE.Post(o, force)
        if GetTime() < SE.lock or SE.posting then return end
        if not Hooks.AHOpen() then Chat("ouvre l'hôtel des ventes d'abord."); return end
        if not Free() then Chat("attends la fin du scan pour vendre."); return end
        SE.Price(o)   -- l'âge du prix est jugé maintenant, pas au dernier affichage
        if not o.fresh then SE.want = o.id; o.wait = true; SE.Refresh(); return end
        if not o.u then Chat("aucun prix connu pour « " .. o.name .. " » : mets-le en vente à la main la première fois."); return end
        if o.bad and not force then
            Chat("« " .. o.name .. " » : le moins cher est à " .. Money(o.low) .. ", bien en dessous du prix habituel (" .. Money(o.market) .. "). Maj + clic pour vendre quand même.")
            return
        end
        local loc = ItemLocation and ItemLocation:CreateFromBagAndSlot(o.bag, o.slot)
        if not loc or C_Item.DoesItemExist and not C_Item.DoesItemExist(loc) then SE.Refresh(); return end
        local st = C_AuctionHouse.GetItemCommodityStatus and C_AuctionHouse.GetItemCommodityStatus(loc)
        local com = st ~= (Enum.ItemCommodityStatus and Enum.ItemCommodityStatus.Item or 1)
        local max = C_AuctionHouse.GetAvailablePostCount and C_AuctionHouse.GetAvailablePostCount(loc)
        local n, dur = math.max(1, math.min(o.n, max and max > 0 and max or o.n)), DB.sellDur or 2
        SE.posting = { o = o, n = n, u = o.u, t = GetTime(), had = C_Item.GetItemCount(o.id) or 0 }
        SE.lock = GetTime() + 0.5
        local ok, need
        if com then
            ok, need = pcall(C_AuctionHouse.PostCommodity, loc, dur, n, o.u)
            if ok and need and C_AuctionHouse.ConfirmPostCommodity then ok, need = pcall(C_AuctionHouse.ConfirmPostCommodity, loc, dur, n, o.u) end
        else
            ok, need = pcall(C_AuctionHouse.PostItem, loc, dur, n, nil, o.u)
            if ok and need and C_AuctionHouse.ConfirmPostItem then ok, need = pcall(C_AuctionHouse.ConfirmPostItem, loc, dur, n, nil, o.u) end
        end
        Log(string.format("vente : %d x %s à %d l'unité, %s, %s", n, o.name, o.u, com and "marchandise" or "objet", ok and "envoyé" or "refusé : " .. tostring(need)))
        if not ok then SE.posting = nil; Chat("mise en vente refusée par le jeu (détail dans /ecm log)."); SE.Refresh(); return end
        local p = SE.posting
        C_Timer.After(5, function()
            if SE.posting ~= p then return end
            SE.Done((C_Item.GetItemCount(o.id) or 0) < p.had, "le jeu n'a pas confirmé la mise en vente de « " .. o.name .. " ».")
        end)
        SE.Refresh()
    end
    function SE.Done(ok, why)
        local p = SE.posting
        SE.posting = nil
        if not p then return end
        if ok then
            local P = SE.price[p.o.id] or { t = GetTime() }
            P.mine = math.min(P.mine or p.u, p.u); SE.price[p.o.id] = P
            SE.last = SE.last or {}; SE.last[p.o.id] = p.u   -- sert à relire le prix à l'unité de mes enchères
            SE.ownAsk = true
            SE.Fx(p.o)
            SE.sold = p.o.id; SE.soldT = GetTime()
        elseif why then Chat(why) end
        SE.Refresh()
    end
    function SE.Cancel(o)
        if GetTime() < SE.lock or SE.posting then return end
        if not Free() then Chat("attends la fin du scan."); return end
        local aid = o.aids[1]
        SE.lock = GetTime() + 0.8
        if C_AuctionHouse.CanCancelAuction and not C_AuctionHouse.CanCancelAuction(aid) then Chat("cette vente ne peut plus être annulée."); return end
        local ok, err = pcall(C_AuctionHouse.CancelAuction, aid)
        Log("vente, annulation " .. tostring(aid) .. " : " .. (ok and "envoyée" or tostring(err)))
        if ok then SE.ownAsk = true else Chat("annulation refusée par le jeu (détail dans /ecm log).") end
    end

    -- Mes enchères en cours, gardées pour le Bilan
    function SE.ReadOwned()
        local l = {}
        for i = 1, C_AuctionHouse.GetNumOwnedAuctions and C_AuctionHouse.GetNumOwnedAuctions() or 0 do
            local r = C_AuctionHouse.GetOwnedAuctionInfo(i)
            local id = r and r.itemKey and r.itemKey.itemID
            local p, n = r and (r.buyoutAmount or r.bidAmount), r and r.quantity or 1
            if id and p and p > 0 and (r.status or 0) == 0 then
                local ref = SE.last and SE.last[id] or GetAHPrice(id, "sell")   -- le montant est à l'unité ou pour le lot : on garde le plus plausible
                if n > 1 and ref and math.abs(p / n - ref) < math.abs(p - ref) then p = p / n end
                l[#l + 1] = { id = id, n = n, u = math.floor(p + 0.5), aid = r.auctionID, left = r.timeLeftSeconds and GetTime() + r.timeLeftSeconds or nil }
            end
        end
        DB.owned[Me()] = { t = time(), l = l }
    end
    function SE.Owned()
        local by, out = {}, {}
        local own = DB.owned[Me()]
        for _, x in ipairs(own and time() - own.t < 48 * 3600 and own.l or {}) do
            local k = x.id .. ":" .. x.u
            local o = by[k]
            if not o then
                local name, _, q = C_Item.GetItemInfo(x.id)
                o = { id = x.id, n = 0, u = x.u, aids = {}, name = name or ItemName(x.id), q = q or 1, icon = select(5, C_Item.GetItemInfoInstant(x.id)), left = x.left, rate = GetSoldPerDay(x.id) }
                by[k] = o; out[#out + 1] = o
            end
            o.n = o.n + x.n
            o.aids[#o.aids + 1] = x.aid
        end
        for _, o in ipairs(out) do
            local P = SE.price[o.id]
            o.low, o.net = P and P.low, math.floor(o.u * o.n * (1 - AHCut()) + 0.5)
            o.cut = o.low and o.low < o.u or false
        end
        table.sort(out, function(a, b) if a.cut ~= b.cut then return a.cut end if a.net ~= b.net then return a.net > b.net end return a.name < b.name end)
        return out
    end

    -----------------------------------------------------------------
    -- Affichage
    -----------------------------------------------------------------
    function SE.Fx(o)   -- mise en vente confirmée : la ligne part à droite en vert
        if DB.animations == false or not sv:IsShown() then return end
        local r
        for _, x in ipairs(SE.rows) do if x:IsShown() and x.o and x.o.id == o.id then r = x end end
        if not r then return end
        local g = SE.ghost
        if not g then
            g = CreateFrame("Frame", nil, sv.list); SE.ghost = g
            g:SetHeight(ROWH); g:SetFrameLevel(sv.list:GetFrameLevel() + 12)
            local bg = g:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0.11, 0.33, 0.20, 1)
            g.icon = g:CreateTexture(nil, "ARTWORK"); g.icon:SetSize(21, 21); g.icon:SetPoint("LEFT", 13, 0); g.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            g.name = Label(g, 13, C.text, "LEFT"); g.name:SetPoint("LEFT", 47, 0)
            g.ok = Label(g, 13, { 0.29, 0.87, 0.5, 1 }, "CENTER"); g.ok:SetPoint("RIGHT", -21, 0); g.ok:SetWidth(114); g.ok:SetText("En vente")
        end
        g.icon:SetTexture(o.icon); g.name:SetText(o.name)
        local y, w = -(r.i - 1) * ROWH, Hooks.Num(sv.list:GetWidth()) or 880
        g:Show()
        Hooks.Anim("sellghost", 0.45, function(_, k)
            g:SetPoint("TOPLEFT", w * k * k, y); g:SetPoint("TOPRIGHT", w * k * k, y); g:SetAlpha(1 - k * k)
        end, function() g:Hide() end)
    end
    function SE.Tip(r)
        local o, T = r.o, EtchebestCookMasterTip
        if not o then return end
        T:SetOwner(r, "ANCHOR_BOTTOMRIGHT")
        T:AddLine("|c" .. SE.Hex(o) .. o.name .. "|r")
        if SE.view == "s" then
            T:AddDoubleLine(o.low and "Le moins cher à l'HV" or o.fresh and "Personne d'autre n'en vend" or "Prix à l'HV", o.low and Money(o.low) or o.fresh and "—" or "pas encore relu", 0.7, 0.7, 0.7, 1, 1, 1)
            if o.u then T:AddDoubleLine("Ton prix à l'unité", Money(o.u), 0.7, 0.7, 0.7, 1, 1, 1) end
            if o.cost then T:AddDoubleLine("Ce que ça t'a coûté à l'unité", Money(math.floor(o.cost + 0.5)), 0.7, 0.7, 0.7, 1, 1, 1) end
            if o.net then T:AddDoubleLine("Tu reçois si tout part", Money(o.net), 0.7, 0.7, 0.7, 0.29, 0.87, 0.5) end
            if C_AuctionHouse and C_AuctionHouse.CalculateCommodityDeposit and Hooks.AHOpen() and o.mat then
                local ok, d = pcall(C_AuctionHouse.CalculateCommodityDeposit, o.id, DB.sellDur or 2, o.n)
                if ok and type(d) == "number" and d > 0 then T:AddDoubleLine("Dépôt, rendu si ça se vend", Money(d), 0.7, 0.7, 0.7, 1, 1, 1) end
            end
            if o.bad then T:AddLine("Quelqu'un vend bien en dessous du prix habituel. Attendre vaut sûrement mieux. Maj + clic pour vendre quand même.", 1, 0.7, 0.36, true)
            elseif o.loss then T:AddLine("À ce prix, tu ne rembourses pas ce que ça t'a coûté.", 1, 0.5, 0.45, true) end
            T:AddLine("« Vendre » met tout en vente d'un coup, sans confirmation.", 0.55, 0.57, 0.61, true)
        else
            T:AddDoubleLine("Ton prix à l'unité", Money(o.u), 0.7, 0.7, 0.7, 1, 1, 1)
            if o.low then T:AddDoubleLine("Le moins cher des autres", Money(o.low), 0.7, 0.7, 0.7, 1, 1, 1) end
            if o.cut then T:AddLine("« Annuler » retire une vente à la fois. L'objet revient dans ta boîte aux lettres et le dépôt est perdu. Récupère-le, puis remets-le en vente d'ici.", 1, 0.7, 0.36, true) end
        end
        T:Show()
    end
    function SE.Hex(o) return ({ [2] = "ff1eff00", [3] = "ff4aa3ff", [4] = "ffc77dff" })[o.q] or "ffffffff" end
    function SE.Row(i)
        local r = SE.rows[i]
        if r then return r end
        r = CreateFrame("Button", nil, sv.list); SE.rows[i] = r
        r.i = i
        r:SetHeight(ROWH); r:SetPoint("TOPLEFT", 0, -(i - 1) * ROWH); r:SetPoint("TOPRIGHT", 0, -(i - 1) * ROWH)
        r.bg = r:CreateTexture(nil, "BACKGROUND"); r.bg:SetAllPoints()
        r.hl = r:CreateTexture(nil, "BACKGROUND", nil, 1); r.hl:SetAllPoints(); r.hl:SetColorTexture(1, 1, 1, 0.05); r.hl:Hide()
        r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(21, 21); r.icon:SetPoint("LEFT", 13, 0); r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = Label(r, 13, C.text, "LEFT"); r.name:SetPoint("LEFT", 47, 0); r.name:SetPoint("RIGHT", -590, 0); r.name:SetWordWrap(false)
        r.f = {}
        for _, c in ipairs(COLS) do local f = Label(r, 13, C.text, "RIGHT"); f:SetPoint("RIGHT", -c[2], 0); f:SetWidth(c[3]); f:SetWordWrap(false); r.f[c[1]] = f end
        r.act = FlatButton(r, 114, 24, "Vendre"); r.act:SetPoint("RIGHT", -21, 0)
        r.act:SetScript("OnClick", function()
            local o = r.o
            if not o then return end
            if SE.view == "s" then SE.Post(o, IsShiftKeyDown()) elseif o.cut then SE.Cancel(o) end
        end)
        r:SetScript("OnEnter", function(self) self.hl:Show(); SE.Tip(self) end)
        r:SetScript("OnLeave", function(self) self.hl:Hide(); EtchebestCookMasterTip:Hide() end)
        r.act:HookScript("OnEnter", function() r.hl:Show(); SE.Tip(r) end)
        r.act:HookScript("OnLeave", function() r.hl:Hide(); EtchebestCookMasterTip:Hide() end)
        return r
    end
    function SE.Refresh()
        if not sv or not sv:IsShown() or not frame:IsShown() then return end
        NormalizeSource()
        local open, sell = Hooks.AHOpen(), SE.view == "s"
        local bags, own = SE.Bags(), SE.Owned()
        local nCut = 0
        for _, o in ipairs(own) do if o.cut then nCut = nCut + 1 end end
        sv.vs.text:SetText(string.format("À mettre en vente (%d)", #bags)); sv.vo.text:SetText(string.format("En vente (%d)", #own))
        sv.vs:SetActive(sell); sv.vo:SetActive(not sell)
        for i, b in ipairs(sv.dur) do b:SetActive((DB.sellDur or 2) == i); b:SetShown(sell) end
        sv.dl:SetShown(sell)
        local old = SE.list
        SE.list = sell and bags or own
        local list = SE.list
        local fit = math.max(1, math.floor((Hooks.Num(sv.list:GetHeight()) or 350) / ROWH))
        SE.maxTop = math.max(0, #list - fit)
        SE.top = math.max(0, math.min(SE.maxTop, SE.top))
        local sum = 0
        for _, o in ipairs(list) do sum = sum + (o.net or 0) end
        for i = 1, math.max(fit, #SE.rows) do
            local o = i <= fit and list[SE.top + i]
            if o then
                local r = SE.Row(i)
                r.o = o
                r:Show()
                r.bg:SetColorTexture(1, 1, 1, (SE.top + i) % 2 == 0 and 0.03 or 0)
                r.icon:SetTexture(o.icon)
                r.name:SetText("|c" .. SE.Hex(o) .. o.name .. "|r  " .. Grey("× " .. o.n))
                r.f.rate:SetText(o.rate and (o.rate < 0.05 and "< 0,1" or Num(o.rate)) or Grey("?"))
                r.f.low:SetText(o.low and Money(o.low) or Grey(SE.price[o.id] and "—" or "..."))
                r.f.price:SetText(o.u and ((o.cut or o.bad) and "|cffffb35c" or "|cffffffff") .. Money(o.u) .. "|r" or Grey("?"))
                r.f.net:SetText(o.net and "|cff4ade80+|r" .. Money(o.net) or Grey("—"))
                if sell then
                    r.f.cost:SetText(o.cost and (o.loss and "|cfff87171" or "|cffffffff") .. Money(math.floor(o.cost + 0.5)) .. "|r" or Grey("—"))
                    local busy = SE.posting and SE.posting.o.id == o.id
                    r.act.text:SetText(busy and "En cours..." or SE.want == o.id and "Vérif..." or o.bad and "Prix cassé" or "Vendre")
                    r.act:SetAlpha(open and 1 or 0.5)
                    r.act.sell = not o.bad and { 0.29, 0.87, 0.50 } or { 1, 0.70, 0.36 }
                else
                    local left = o.left and o.left - GetTime()
                    r.f.cost:SetText(left and left > 0 and (left >= 3600 and math.floor(left / 3600) .. " h" or math.ceil(left / 60) .. " min") or Grey("—"))
                    r.act.text:SetText(o.cut and "Annuler" or "En tête")
                    r.act:SetAlpha(o.cut and (open and 1 or 0.5) or 0.6)
                    r.act.sell = o.cut and { 0.97, 0.44, 0.44 } or { 0.55, 0.57, 0.61 }
                end
                local a = r.act.sell
                if not r.act.hov then r.act.text:SetTextColor(a[1], a[2], a[3]) end
            elseif SE.rows[i] then SE.rows[i]:Hide(); SE.rows[i].o = nil end
        end
        sv.hc:SetText(sell and "COÛT" or "TEMPS")
        sv.lines:SetShown(#list > 0)
        local t
        if not open then t = "Ouvre l'hôtel des ventes pour relire les prix et vendre."
        elseif #list == 0 then t = ""
        elseif #SE.Ids() > 0 then t = string.format("Lecture des prix : encore %d", #SE.Ids())
        elseif sell then t = "Si tout part : |cff4ade80+|r" .. Money(sum) .. ", commission déduite"
        else t = "Tu attends |cff4ade80+|r" .. Money(sum) .. (nCut > 0 and "   ·   |cfff87171" .. nCut .. " vente" .. (nCut > 1 and "s ne sont plus les moins chères" or " n'est plus la moins chère") .. "|r" or "   ·   |cff4ade80tu es le moins cher partout|r") end
        sv.info:SetText(t)
        sv.empty:SetShown(#list == 0)
        sv.empty:SetText(sell and "Rien à vendre : ni compo de désenchantement, ni objet que tu as fabriqué dans tes sacs." or "Aucune vente en cours connue.\nLa liste se met à jour quand l'hôtel des ventes est ouvert.")
    end
    Hooks.SellSoon = function()
        if SE.soon or not sv or not sv:IsShown() or not frame:IsShown() then return end
        SE.soon = true
        C_Timer.After(0.25, function() SE.soon = nil; SE.Refresh() end)
    end
    function SE.Build()
        sv = CreateFrame("Frame", nil, frame); frame.sv = sv
        sv:SetPoint("TOPLEFT", 21, -104); sv:SetPoint("BOTTOMRIGHT", -21, 13); sv:Hide()
        local function View(v) return function() SE.view, SE.top = v, 0; SE.ownAsk = true; FadeIn(sv.list); SE.Refresh() end end
        sv.vs = FlatButton(sv, 170, 24, ""); sv.vs:SetPoint("TOPLEFT", 0, 0); sv.vs:SetScript("OnClick", View("s"))
        sv.vo = FlatButton(sv, 110, 24, ""); sv.vo:SetPoint("LEFT", sv.vs, "RIGHT", 5, 0); sv.vo:SetScript("OnClick", View("o"))
        sv.dur = {}
        for i = 3, 1, -1 do
            local b = FlatButton(sv, 48, 24, DUR[i]); sv.dur[i] = b
            if i == 3 then b:SetPoint("TOPRIGHT", 0, 0) else b:SetPoint("RIGHT", sv.dur[i + 1], "LEFT", -5, 0) end
            b:SetScript("OnClick", function() DB.sellDur = i; SE.Refresh() end)
        end
        sv.dl = Label(sv, 11, C.text, "RIGHT"); sv.dl:SetPoint("RIGHT", sv.dur[1], "LEFT", -10, 0); sv.dl:SetText("Durée")
        sv.info = Label(sv, 11, C.muted, "LEFT"); sv.info:SetPoint("TOPLEFT", 2, -35)
        if ROUND then Hooks.FxPanel(sv, 0, -61, 0, 25) end
        local hd = CreateFrame("Frame", nil, sv); hd:SetPoint("TOPLEFT", 0, -66); hd:SetPoint("TOPRIGHT", 0, -66); hd:SetHeight(20)
        local hn = Label(hd, 10, C.chalk, "LEFT"); hn:SetPoint("LEFT", 47, 0); hn:SetText("OBJET")
        for _, c in ipairs(COLS) do
            local h = Label(hd, 10, C.chalk, "RIGHT"); h:SetPoint("RIGHT", -c[2], 0)
            h:SetText(({ net = "TU REÇOIS", price = "TON PRIX", low = "MOINS CHER", cost = "COÛT", rate = "VENTES/J" })[c[1]])
            if c[1] == "cost" then sv.hc = h end
        end
        sv.list = CreateFrame("Frame", nil, sv); sv.list:SetPoint("TOPLEFT", 0, -92); sv.list:SetPoint("BOTTOMRIGHT", 0, 30)
        sv.list:EnableMouseWheel(true)
        sv.list:SetScript("OnMouseWheel", function(_, d)
            local t = math.max(0, math.min(SE.maxTop or 0, SE.top - d))
            if t ~= SE.top then SE.top = t; SE.Refresh() end
        end)
        sv.list:SetScript("OnSizeChanged", function() SE.Refresh() end)
        local lines = CreateFrame("Frame", nil, sv); sv.lines = lines; lines:SetAllPoints(sv.list); lines:SetFrameLevel(sv.list:GetFrameLevel() + 3)
        for i, c in ipairs(COLS) do
            for _, x in ipairs(i == 1 and { c[2] - 9, c[2] + c[3] + 5 } or { c[2] + c[3] + 5 }) do
                local t = lines:CreateTexture(nil, "OVERLAY")
                t:SetColorTexture(C.chalk[1], C.chalk[2], C.chalk[3], 0.14); t:SetWidth(1); NoSnap(t)
                t:SetPoint("TOPRIGHT", -x, -8); t:SetPoint("BOTTOMRIGHT", -x, 8)
            end
        end
        sv.empty = Label(sv, 12, C.muted, "CENTER"); sv.empty:SetPoint("CENTER", 0, -10)
        local hint = Label(sv, 10, C.muted, "LEFT"); hint:SetPoint("BOTTOMLEFT", 2, 2)
        hint:SetText("« Vendre » : tout le lot, tout de suite   ·   Prix à l'unité, aligné sur le moins cher   ·   Survol : détail")
        sv:SetScript("OnShow", function() SE.ownAsk = true end)
        C_Timer.After(1, SE.Tick)
    end

    local ev = CreateFrame("Frame"); SE.ev = ev
    ev:SetScript("OnEvent", function(_, event, a1)
        if event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "ITEM_SEARCH_RESULTS_UPDATED" then
            local id = type(a1) == "table" and a1.itemID or a1
            if SE.asked and id == SE.cur then
                SE.asked = nil
                local ok, err = pcall(SE.Read, id)
                if not ok then Log("vente, prix illisible : " .. tostring(err)); SE.price[id] = { t = GetTime() } end
                SE.Refresh()
            end
        elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then SE.Done(true)
        elseif event == "AUCTION_HOUSE_SHOW_ERROR" and SE.posting then
            local why = tostring(a1)
            for k, v in pairs(Enum.AuctionHouseError or {}) do if v == a1 then why = k end end
            Log("vente refusée par l'HV : " .. why)
            SE.Done(false, "mise en vente refusée par l'HV (" .. why .. ").")
        elseif event == "OWNED_AUCTIONS_UPDATED" then
            local ok, err = pcall(SE.ReadOwned)
            if not ok then Log("mes ventes illisibles : " .. tostring(err)) end
            Hooks.SellSoon(); Hooks.DezSoon(); Hooks.JournalChanged()
        elseif event == "AUCTION_CANCELED" then SE.ownAsk = true
        elseif event == "AUCTION_HOUSE_SHOW" then SE.ownAsk = true; C_Timer.After(0.5, function() SE.Refresh() end)
        elseif event == "AUCTION_HOUSE_CLOSED" then SE.asked, SE.want, SE.posting = nil, nil, nil; C_Timer.After(0.3, function() SE.Refresh() end) end
    end)
    for _, n in ipairs({ "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED", "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_HOUSE_SHOW_ERROR", "OWNED_AUCTIONS_UPDATED", "AUCTION_CANCELED",
        "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }) do pcall(ev.RegisterEvent, ev, n) end
end
Hooks.InitSell()

---------------------------------------------------------------------
-- Onglet « Bilan » : résumé, toutes les ventes HV, achats, crafts et dez, sur une même période
---------------------------------------------------------------------
Hooks.InitBil = function()
    local B = { page = "vue", kind = {}, rows = {}, crow = {}, act = {}, strips = {}, lines = {}, top = 0, k = 1, q = "", wait = {}, sort = "g" }
    Hooks.Bil = B
    local BL, AS, bv = Hooks.DezBilan, Hooks.DezBuyState(), nil
    local ROWH = 34
    local PAGES = { { "vue", "Vue d'ensemble", 112 }, { "obj", "Par objet", 78 }, { "his", "Historique", 82 }, { "dez", "Dez", 48 }, { "cra", "Crafts", 60 } }
    local ACT = { { "dez", "Désenchantement" }, { "craft", "Crafts" }, { "compo", "Composants revendus" }, { "autre", "Autres objets" } }
    local QC = { [2] = "ff1eff00", [3] = "ff4aa3ff", [4] = "ffc77dff" }
    local function R(v) return math.floor(v + 0.5) end
    local function Grey(t) return "|cff8b919c" .. t .. "|r" end
    local RAW = { [2318] = true, [2319] = true, [4234] = true, [4304] = true, [8170] = true, [2934] = true }   -- cuirs bruts : dépecés ou revendus, pas des crafts
    function B.Dez() return DB and DB.tab == "journal" and B.page == "dez" and frame.dv ~= nil end
    function B.Name(id)   -- nom de l'objet, demandé au jeu s'il ne l'a pas encore
        local n = C_Item.GetItemInfo(id)
        if n then return n end
        n = C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
        if not B.wait[id] then B.wait[id] = true; if C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end end
        return n or ItemName(id)
    end

    -----------------------------------------------------------------
    -- Historique de TSM : ses ventes et achats HV, copiés une fois puis complétés à chaque session
    -----------------------------------------------------------------
    function B.Import()
        if B.done then return end
        B.done = true
        local db = type(TradeSkillMasterDB) == "table" and TradeSkillMasterDB
        if not db then return end
        local realm, all, mine, n = GetRealmName and GetRealmName() or "", {}, false, 0
        for k, v in pairs(db) do
            local r, w = tostring(k):match("^r@(.-)@internalData@csv(%a+)$")
            if r and (w == "Sales" or w == "Buys") and type(v) == "string" then all[#all + 1] = { r, w, v }; if r == realm then mine = true end end
        end
        for _, c in ipairs(all) do
            if not mine or c[1] == realm then
                local key = c[1] .. c[2]
                local from = DB.histT[key] or 0
                local last = from
                for id, q, pr, t, src in c[3]:gmatch("i:(%d+)[^,\n]*,%d+,(%d+),([%d%.]+),[^,\n]*,[^,\n]*,(%d+),(%a+)") do
                    t = tonumber(t)
                    if src == "Auction" and t > from then
                        DB.hist[#DB.hist + 1] = { t, c[2] == "Sales", tonumber(id), tonumber(q), R(tonumber(q) * tonumber(pr)) }
                        last, n = math.max(last, t), n + 1
                    end
                end
                DB.histT[key] = last
            end
        end
        B.ImportRec(db); B.ImportDez(db)
        if n > 0 then Log("bilan : " .. n .. " opérations reprises de TSM"); Chat("Bilan : " .. n .. " ventes et achats repris de TSM.") end
    end

    function B.ImportRec(db)   -- recettes apprises que TSM connaît déjà
        for k, v in pairs(db) do
            if type(v) == "table" and tostring(k):find("@internalData@crafts$") then
                for _, c in pairs(v) do
                    local id = type(c) == "table" and type(c.itemString) == "string" and tonumber(c.itemString:match("^i:(%d+)$"))
                    if id and not DB.rec[id] and type(c.mats) == "table" then
                        local m = {}
                        for a, q in pairs(c.mats) do local i = tonumber(tostring(a):match("^i:(%d+)")); if i and tonumber(q) then m[#m + 1] = i; m[#m + 1] = tonumber(q) end end
                        if #m > 0 then DB.rec[id] = { c.name, tonumber(c.numResult) or 1, m } end
                    end
                end
            end
        end
    end
    function B.ImportDez(db)   -- dez faits avec TSM avant que l'addon les note
        local all = db["g@ @internalData@destroyingHistory"]
        local l = type(all) == "table" and all[13262]
        if type(l) ~= "table" then return end
        local from, new, seen, buys = DB.histT.dez or 0, {}, {}, {}
        for _, x in ipairs(DB.deBuys) do if x.dt then seen[x.id] = seen[x.id] or {}; table.insert(seen[x.id], x.dt) end end
        for _, x in ipairs(DB.hist) do if not x[2] then buys[x[3]] = buys[x[3]] or {}; table.insert(buys[x[3]], { x[1], x[5] / x[4], x[4] }) end end
        for _, x in ipairs(DB.deBuys) do   -- achats déjà rattachés à un dez
            for _, y in ipairs(x.price and buys[x.id] or {}) do if y[3] > 0 and math.abs(y[2] - x.price) <= 1 then y[3] = y[3] - 1; break end end
        end
        for _, x in pairs(l) do
            local id, t = type(x) == "table" and tonumber(tostring(x.item):match("^i:(%d+)")), type(x) == "table" and tonumber(x.time)
            if id and t and t > from and type(x.result) == "table" then
                local dup
                for _, y in ipairs(seen[id] or {}) do if math.abs(y - t) < 10 then dup = true end end
                if not dup then new[#new + 1] = { id = id, t = t, r = x.result } end
                DB.histT.dez = math.max(DB.histT.dez or 0, t)
            end
        end
        table.sort(new, function(a, b) return a.t < b.t end)
        for i, x in ipairs(new) do
            local got, q = {}, 2
            for a, n in pairs(x.r) do
                local m = tonumber(tostring(a):match("^i:(%d+)"))
                if m and tonumber(n) then got[#got + 1] = { m, tonumber(n) }; q = m == 20725 and 4 or (({ [10978] = 1, [11084] = 1, [11138] = 1, [11139] = 1, [11177] = 1, [11178] = 1, [14343] = 1, [14344] = 1 })[m] and math.max(q, 3) or q) end
            end
            local e = { t = x.t, id = x.id, link = select(2, C_Item.GetItemInfo(x.id)), q = q, dt = x.t, got = got, val = BL.Value(got), tsm = true }
            for _, y in ipairs(buys[x.id] or {}) do if y[3] > 0 and y[1] <= x.t then y[3] = y[3] - 1; e.t, e.price = y[1], R(y[2]); break end end
            if #DB.deBuys < 2000 then table.insert(DB.deBuys, i, e) end
        end
        if #new > 0 then Chat("Bilan : " .. #new .. " désenchantements repris de TSM.") end
    end

    -----------------------------------------------------------------
    -- Toutes les opérations : { k = "v" | "a" | "d", c = famille, t, id, n, v, ... }
    -----------------------------------------------------------------
    function B.All()
        local buys = J().buys
        local sig = table.concat({ #DB.sales, #DB.deBuys, #buys, #DB.hist, B.ver or 0 }, ":")
        for i = #DB.deBuys, math.max(1, #DB.deBuys - 60), -1 do sig = sig .. (DB.deBuys[i].dt and "d" or "-") end
        if sig == B.sig then return B.ops end
        B.sig = sig
        local out, j, known, dezid, own = {}, J(), J().known, {}, {}
        for _, x in ipairs(DB.deBuys) do dezid[x.id] = true end
        local function Kind(id, buy)
            if BL.mat[id] or buy and dezid[id] then return "dez" end
            return id and (RAW[id] and "compo" or (j.prod[id] or DB.rec[id] or known[id]) and "craft") or "autre"
        end
        local function Mine(sell, id, unit, n, t) local k = (sell and "v" or "a") .. id; own[k] = own[k] or {}; table.insert(own[k], { unit, n, t, n }) end
        for _, x in ipairs(DB.sales) do
            out[#out + 1] = { k = "v", c = Kind(x.id), t = x.t, id = x.id, name = not x.id and x.name or nil, n = x.n, v = x.net, ref = x, from = DB.sales }
            if x.id then Mine(true, x.id, x.net / x.n, x.n, x.t) end
        end
        local sum, cnt = {}, {}
        local function Cost(id, v, n) sum[id] = (sum[id] or 0) + v; cnt[id] = (cnt[id] or 0) + n end
        for _, x in ipairs(DB.deBuys) do
            local nm = BL.Name(x.link)
            nm = nm ~= "" and nm or nil
            if x.price then
                out[#out + 1] = { k = "a", c = "dez", t = x.t, id = x.id, name = nm, q = x.q, n = 1, v = x.price, ref = x }
                Mine(false, x.id, x.price, 1, x.t); Cost(x.id, x.price, 1)
            end
            if x.dt then
                local g, top = nil, -1
                for _, y in ipairs(x.got or {}) do local v = (GetAHPrice(y[1], "sell") or 0) * y[2]; if v > top then g, top = y, v end end
                out[#out + 1] = { k = "d", c = "dez", t = x.dt, id = x.id, name = nm, q = x.q, n = 1, v = x.val or 0, p = x.price, g = g and g[1], gn = g and g[2], ref = x }
                if x.price and g and #x.got == 1 then Cost(g[1], x.price, g[2]) end
            end
        end
        local function Left(w, sell, id, unit, n, t)   -- ce que nous n'avons pas déjà noté nous-mêmes ; w = 4 journal, 2 TSM (chacun son décompte)
            for _, o in ipairs(own[(sell and "v" or "a") .. id] or {}) do
                if n <= 0 then break end
                if o[w] > 0 and math.abs(o[1] - unit) <= 1 and math.abs(o[3] - t) < 3 * 86400 then local m = math.min(n, o[w]); n, o[w] = n - m, o[w] - m end
            end
            return n
        end
        for _, x in ipairs(buys) do
            local n = Left(4, false, x.id, x.total / x.qty, x.qty, x.t)
            if n > 0 then
                out[#out + 1] = { k = "a", c = Kind(x.id, true), t = x.t, id = x.id, n = n, v = x.total * n / x.qty, ref = x, from = buys }
                Cost(x.id, x.total * n / x.qty, n); Mine(false, x.id, x.total / x.qty, n, x.t)
            end
        end
        for _, x in ipairs(DB.hist) do
            local t, sell, id, n, v = x[1], x[2], x[3], x[4], x[5]
            local m = Left(2, sell, id, v / n, n, t)
            if m > 0 then
                out[#out + 1] = { k = sell and "v" or "a", c = Kind(id, not sell), t = t, id = id, n = m, v = R(v * m / n), tsm = true }
                if not sell then Cost(id, v * m / n, m) end
            end
        end
        for i, o in ipairs(out) do o.o = i end
        table.sort(out, function(a, b) if a.t ~= b.t then return a.t > b.t end return a.o > b.o end)
        B.cost = {}
        local sold, got = {}, {}
        for _, o in ipairs(out) do
            if o.k == "v" and o.id then sold[o.id] = (sold[o.id] or 0) + o.n elseif o.k == "a" then got[o.id] = (got[o.id] or 0) + o.n end
        end
        for _, o in ipairs(out) do   -- composant surtout revendu : à part, pour ne pas fausser les crafts
            if o.c == "craft" and not j.prod[o.id] and not DB.rec[o.id] and (sold[o.id] or 0) * 2 >= (got[o.id] or 0) and sold[o.id] then o.c = "compo" end
        end
        for id, v in pairs(sum) do if cnt[id] * 4 >= (sold[id] or 0) then B.cost[id] = v / cnt[id] end end   -- trop peu d'achats connus : pas de coût moyen
        B.Products(out, sum, cnt)
        for id, p in pairs(B.prod) do if p.u then B.cost[id] = p.cu end end
        B.ops = out
        return out
    end
    -----------------------------------------------------------------
    -- Objets fabriqués : combien, avec quels composants, payés combien
    -----------------------------------------------------------------
    function B.Products(ops, sum, cnt)
        local j, P, first = J(), {}, {}
        B.prod = P
        for _, c in ipairs(j.crafts) do first[c.out] = math.min(first[c.out] or math.huge, c.t) end
        for id, p in pairs(j.prod) do P[id] = { id = id, name = p.name, noted = p.units or 0, sl = {}, bn = 0, bv = 0, sn = 0, before = 0, fb = (p.units or 0) > 0 and p.cost / p.units } end
        for _, o in ipairs(ops) do   -- de la plus récente à la plus ancienne
            local id = o.id
            if id and o.k ~= "d" and not RAW[id] and (P[id] or DB.rec[id]) then
                local p = P[id]
                if not p then p = { id = id, name = DB.rec[id][1], noted = 0, sl = {}, bn = 0, bv = 0, sn = 0, before = 0 }; P[id] = p end
                if o.k == "v" then p.sl[#p.sl + 1] = o; p.sn = p.sn + o.n; if o.t < (first[id] or math.huge) then p.before = p.before + o.n end
                else p.bn, p.bv = p.bn + o.n, p.bv + o.v end
            end
        end
        local use = {}
        for id, p in pairs(P) do
            p.made = math.max(0, p.before - p.bn) + math.max(p.noted, p.sn - p.before)
            if p.bn > 0 and p.noted == 0 then p.made = math.max(0, p.sn - p.bn) end
            p.rec = DB.rec[id]
            if p.made <= 0 or not (p.rec or p.fb) then P[id] = nil
            elseif p.rec then for i = 1, #p.rec[3], 2 do local m = p.rec[3][i]; use[m] = (use[m] or 0) + p.rec[3][i + 1] * p.made / p.rec[2] end end
        end
        for _, p in pairs(P) do
            if p.rec then
                p.m, p.u = {}, 0
                for i = 1, #p.rec[3], 2 do
                    local id, q = p.rec[3][i], p.rec[3][i + 1]
                    local now, _, ah, ven = GetReagentPrice(id)
                    local u, src
                    if ven and (not ah or ven <= ah) then u, src = ven, "prix marchand"
                    elseif (cnt[id] or 0) > 0 then
                        local cov = BL.mat[id] and 1 or math.min(1, cnt[id] / use[id])
                        u, src = sum[id] / cnt[id] * cov, BL.mat[id] and id ~= 20725 and "payé via tes dez" or cov < 1 and "en partie trouvés" or "payé à l'HV"
                    else u, src = now or 0, now and "estimé, prix actuel" or "prix inconnu" end
                    p.m[#p.m + 1] = { id, q, u, src }
                    p.u = p.u + q * u / p.rec[2]
                end
                table.sort(p.m, function(a, b) local x, y = a[2] * a[3], b[2] * b[3]; if x ~= y then return x > y end return a[1] < b[1] end)
            else p.u = p.fb end
            local sh = p.sn > 0 and math.min(p.sn, p.bn) / p.sn or 0   -- part revendue sans l'avoir fabriquée
            p.cu = p.u * (1 - sh) + (p.bn > 0 and p.bv / p.bn or 0) * sh
        end
    end
    function B.Age(id)   -- jours depuis le dernier prix vu (Auctionator)
        local A = DB.source ~= "TSM" and Auctionator and Auctionator.API and Auctionator.API.v1
        if not (A and A.GetAuctionAgeByItemID) then return 0 end
        local ok, v = pcall(A.GetAuctionAgeByItemID, ADDON, id)
        return ok and tonumber(v) or 0
    end
    function B.Crafts()   -- lignes de la page : ventes de la période, marge aux prix du jour, conseil
        local from, out = B.From(), {}
        for id, p in pairs(B.prod or {}) do
            if not DB.bilOff[id] then
                local n, v = 0, 0
                for _, o in ipairs(p.sl) do if o.t >= from then n, v = n + o.n, v + o.v end end
                if n > 0 or not B.per then
                    local x = { p = p, id = id, name = C_Item.GetItemInfo(id) and B.Name(id) or p.name or B.Name(id), n = n, s = v, u = p.cu, pm = n > 0 and v / n or nil, g = n > 0 and v - n * p.cu or nil }
                    local now, c = GetAHPrice(id, "sell"), p.rec and 0
                    x.age = B.Age(id)
                    for i = 1, p.rec and #p.rec[3] or 0, 2 do
                        local pr, src = GetReagentPrice(p.rec[3][i])
                        if src ~= "Marchand" then x.age = math.max(x.age, B.Age(p.rec[3][i])) end
                        c = pr and c and c + pr * p.rec[3][i + 1] / p.rec[2] or nil
                    end
                    if now and c and c > 0 then x.now, x.c, x.m = now, c, now * (1 - AHCut()) - c; x.r = x.m / c end
                    if not x.m then x.adv, x.col = "Pas de prix", { 0.24, 0.26, 0.29 }
                    elseif x.age > 3 then x.adv, x.col = "À rescanner", { 0.24, 0.26, 0.29 }
                    elseif x.r >= 0.1 then x.adv, x.col, x.a = "À refaire", { 0.11, 0.33, 0.20 }, x.r
                    elseif x.r >= 0 then x.adv, x.col, x.a = "Marge faible", { 0.36, 0.26, 0.09 }, x.r
                    else x.adv, x.col, x.a = "À éviter", { 0.38, 0.14, 0.16 }, x.r end
                    out[#out + 1] = x
                end
            end
        end
        local k, up = B.csort or "g", B.cup
        table.sort(out, function(a, b)
            local x, y = a[k], b[k]
            if x == nil or y == nil then if (x == nil) ~= (y == nil) then return y == nil end
            elseif x ~= y then if up then return x < y else return x > y end end
            if a.s ~= b.s then return a.s > b.s end
            return a.id < b.id
        end)
        return out
    end
    function B.From()   -- début de la période
        return B.per and BL.Day0(time()) - 43200 - (B.per - 1) * 86400 or 0
    end
    function B.Off(o) return o.id and DB.bilOff[o.id] or o.g and DB.bilOff[o.g] or false end
    function B.Load()
        local from, T = B.From(), { g = 0, o = 0, nv = 0, na = 0, k = {} }
        for _, c in ipairs(ACT) do T.k[c[1]] = { 0, 0 } end
        B.cur = {}
        local topV, topA, gain, first = {}, {}, {}, nil
        for _, o in ipairs(B.All()) do
            if o.t >= from and not B.Off(o) then
                B.cur[#B.cur + 1] = o
                if o.k ~= "d" then
                    first = o.t
                    local key = o.id or o.name
                    if o.k == "v" then
                        T.g, T.nv, T.k[o.c][1] = T.g + o.v, T.nv + 1, T.k[o.c][1] + o.v
                        topV[key] = (topV[key] or 0) + o.v
                        if o.id and B.cost[o.id] then gain[key] = (gain[key] or 0) + o.v - B.cost[o.id] * o.n end
                    else
                        T.o, T.na, T.k[o.c][2] = T.o + o.v, T.na + 1, T.k[o.c][2] + o.v
                        topA[key] = (topA[key] or 0) + o.v
                    end
                end
            end
        end
        local function Best(t) local k, v; for a, b in pairs(t) do if not v or b > v then k, v = a, b end end return k and (type(k) == "number" and B.Name(k) or k) or "aucun", v end
        T.bv, T.ba = Best(topV), Best(topA)
        local n, v = Best(gain); T.bg = v and v > 0 and n or "aucun"
        T.first = first or time()
        T.days = B.per or math.max(1, math.floor((BL.Day0(time()) - BL.Day0(T.first)) / 86400 + 0.5) + 1)
        local w = 0
        for _, c in pairs(DB.owned) do if time() - (c.t or 0) < 48 * 3600 then for _, x in ipairs(c.l or {}) do w = w + x.n * x.u * (1 - AHCut()) end end end
        local ok, bags = pcall(Hooks.Sell.Bags)
        for _, x in ipairs(ok and bags or {}) do w = w + (x.net or 0) end
        T.w = R(w)
        B.T = T
    end

    -----------------------------------------------------------------
    -- Page « Vue d'ensemble »
    -----------------------------------------------------------------
    function B.Cards(k)   -- k de 0 à 1 : les chiffres montent à l'ouverture
        local T = B.T
        local d = T.g - T.o
        for i, v in ipairs({ T.g, T.o, d }) do
            local c = bv.cards[i]
            c.v:SetText(i == 3 and BL.Sg(R(v * k)) or Money(R(v * k)))
            c.f[1]:SetText(i == 3 and BL.Sg(R(v / T.days)) or Money(R(v / T.days)))
        end
        bv.cards[1].f[2]:SetText(T.bv); bv.cards[1].f[3]:SetText(tostring(T.nv))
        bv.cards[2].f[2]:SetText(T.ba); bv.cards[2].f[3]:SetText(tostring(T.na))
        bv.cards[3].f[2]:SetText(T.bg); bv.cards[3].f[3]:SetText(Money(T.w))
    end
    function B.Curve()   -- B.pts : { label, encaissé, dépensé, total cumulé }
        local out, one = {}, B.per == 1
        local d0 = BL.Day0(B.per and time() - (B.per - 1) * 86400 or B.T.first) - 43200
        local step, n = one and 3600 or 86400, one and tonumber(date("%H")) + 1 or B.T.days
        for i = 1, n do out[i] = { one and (i - 1) .. " h" or date("%d/%m", d0 + (i - 1) * 86400 + 43200), 0, 0, 0 } end
        for _, o in ipairs(B.cur) do
            if o.k ~= "d" then
                local i = one and tonumber(date("%H", o.t)) + 1 or math.floor((BL.Day0(o.t) - 43200 - d0) / 86400 + 0.5) + 1
                local p = out[math.max(1, math.min(n, i))]
                if o.k == "v" then p[2] = p[2] + o.v else p[3] = p[3] + o.v end
            end
        end
        local c = 0
        for _, p in ipairs(out) do c = c + p[2] - p[3]; p[4] = c end
        B.pts = out
        return out
    end
    function B.Cap(p)
        if p then bv.cap:SetText("|cffffffff" .. p[1] .. "|r   |cffffffff" .. Money(R(p[2])) .. "|r" .. Grey(" encaissés, ") .. "|cffffffff" .. Money(R(p[3])) .. "|r" .. Grey(" dépensés, total ") .. BL.Sg(R(p[4])))
        else bv.cap:SetText("Ton bénéfice " .. (B.per == 1 and "heure par heure" or "jour après jour") .. " : " .. BL.Sg(R(B.T.g - B.T.o))) end
    end
    function B.PaintVue()
        if not Hooks.AnimOn("bilhead") then B.Cards(1) end
        local g, pts = bv.graph, B.Curve()
        local W, H, n = (Hooks.Num(g:GetWidth()) or 890) - 36, (Hooks.Num(g:GetHeight()) or 160) - 56, #pts
        local hi, lo = 1, 0
        for _, p in ipairs(pts) do hi, lo = math.max(hi, p[4]), math.min(lo, p[4]) end
        local function Y(v) return 22 + H * (v - lo) / (hi - lo) end
        local function At(x) local a = x * n; local i = math.floor(a); local u, v = i < 1 and 0 or pts[math.min(n, i)][4], pts[math.min(n, i + 1)][4]; return u + (v - u) * (a - i) end
        local z, bad, N = Y(0), pts[n][4] < 0, math.floor(W / 4)
        local col = bad and { 0.97, 0.44, 0.44 } or { 0.29, 0.87, 0.50 }
        for i = 1, math.max(N, #B.strips) do
            local t = B.strips[i]
            if i <= N then
                if not t then t = g:CreateTexture(nil, "ARTWORK"); t:SetTexture(FLAT); B.strips[i] = t end
                local y = z + (Y(At((i - 0.5) / N)) - z) * B.k
                t:ClearAllPoints(); t:SetPoint("BOTTOMLEFT", 18 + (i - 1) * 4, math.min(y, z)); t:SetSize(4, math.max(0.5, math.abs(y - z))); PaintTex(t, col[1], col[2], col[3], 0.20); t:Show()
            elseif t then t:Hide() end
        end
        for i = 1, math.max(n, #B.lines) do
            local l = B.lines[i]
            if i <= n then
                if not l and g.CreateLine then l = g:CreateLine(nil, "ARTWORK", nil, 2); B.lines[i] = l; if l then l:SetThickness(2) end end
                if l then
                    local a, b = i == 1 and 0 or pts[i - 1][4], pts[i][4]
                    l:SetStartPoint("BOTTOMLEFT", g, 18 + W * (i - 1) / n, z + (Y(a) - z) * B.k); l:SetEndPoint("BOTTOMLEFT", g, 18 + W * i / n, z + (Y(b) - z) * B.k)
                    l:SetColorTexture(col[1], col[2], col[3], 1); l:Show()
                end
            elseif l then l:Hide() end
        end
        bv.zero:ClearAllPoints(); bv.zero:SetPoint("BOTTOMLEFT", 18, z); bv.zero:SetPoint("BOTTOMRIGHT", -18, z)
        bv.xl:SetText(pts[1][1]); bv.xr:SetText(n > 1 and pts[n][1] or "")
        if not B.hover then B.Cap() end
        for i, c in ipairs(ACT) do
            local r, v = B.act[i], B.T.k[c[1]]
            r.f[1]:SetText(Money(R(v[2]))); r.f[2]:SetText(Money(R(v[1]))); r.f[3]:SetText(BL.Sg(R(v[1] - v[2])))
        end
    end
    function B.Go()
        if not B.T then return end
        if B.page == "vue" then
            Hooks.Anim("bilhead", 0.7, B.Cards)
            Hooks.Anim("bil", 0.6, function(q) B.k = q; if B.page == "vue" and bv.vue:IsShown() then B.PaintVue() end end)
        elseif B.page == "dez" then BL.Go() end
    end

    -----------------------------------------------------------------
    -- Pages « Par objet » et « Historique »
    -----------------------------------------------------------------
    local COLO = { { "g", 18, 92, "GAIN" }, { "pm", 124, 84, "PRIX MOYEN" }, { "s", 222, 140, "VENDU" }, { "u", 376, 84, "COÛT MOYEN" }, { "b", 474, 60, "ACHETÉ" } }
    local function Hit(name) return B.q == "" or (Hooks.Norm and Hooks.Norm(name) or name:lower()):find(Hooks.Norm and Hooks.Norm(B.q) or B.q:lower(), 1, true) end
    function B.Objects()
        local by, out, off, dz = {}, {}, B.kind.obj == "off", {}
        for _, o in ipairs(off and B.All() or B.cur) do
            if o.k == "d" then dz[o.id] = (dz[o.id] or 0) + 1 end
            if o.k ~= "d" and (not off or o.id and DB.bilOff[o.id]) and (off or not B.kind.obj or o.c == B.kind.obj) then
                local key = o.id or o.name
                local x = by[key]
                if not x then x = { id = o.id, name = o.id and B.Name(o.id) or o.name, q = o.q, bn = 0, bv = 0, sn = 0, sv = 0 }; by[key] = x; if Hit(x.name) then out[#out + 1] = x end end
                x.q = x.q or o.q
                if o.k == "a" then x.bn, x.bv = x.bn + o.n, x.bv + o.v else x.sn, x.sv = x.sn + o.n, x.sv + o.v end
            end
        end
        for _, x in ipairs(out) do
            x.u, x.dz = x.id and B.cost[x.id], x.id and dz[x.id]
            x.g = x.sn > 0 and x.u and x.sv - x.u * x.sn or nil
            x.pm = x.sn > 0 and x.sv / x.sn or nil
            x.s, x.b = x.sv, x.bn
        end
        local k, up = B.sort, B.up
        table.sort(out, function(a, b)
            local x, y = a[k], b[k]
            if x == nil or y == nil then if (x == nil) ~= (y == nil) then return y == nil end
            elseif x ~= y then if up then return x < y else return x > y end end
            if a.sv ~= b.sv then return a.sv > b.sv end
            return a.name < b.name
        end)
        return out
    end
    function B.History()   -- une ligne de titre par jour, puis les opérations du jour
        local out, day, head, k = {}, nil, nil, B.kind.his
        local today, yest = date("%d/%m/%Y"), date("%d/%m/%Y", time() - 86400)
        for _, o in ipairs(B.cur) do
            if not k or o.k == k then
                local name = o.name or o.id and B.Name(o.id) or "?"
                if Hit(name) or o.g and Hit(B.Name(o.g)) then
                    local d = date("%d/%m/%Y", o.t)
                    if d ~= day then day = d; head = { head = d == today and "Aujourd'hui" or d == yest and "Hier" or date("%d/%m/%Y", o.t), sum = 0, n = 0 }; out[#out + 1] = head end
                    head.n = head.n + 1
                    if o.k == "v" then head.sum = head.sum + o.v elseif o.k == "a" then head.sum = head.sum - o.v end
                    o.nm = name; out[#out + 1] = o
                end
            end
        end
        return out
    end
    function B.Row(i)
        local r = B.rows[i]
        if r then return r end
        r = CreateFrame("Button", nil, bv.list); B.rows[i] = r
        r:SetHeight(ROWH); r:SetPoint("TOPLEFT", 0, -(i - 1) * ROWH); r:SetPoint("TOPRIGHT", 0, -(i - 1) * ROWH)
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r.bg = r:CreateTexture(nil, "BACKGROUND"); r.bg:SetAllPoints()
        r.hl = r:CreateTexture(nil, "BACKGROUND", nil, 1); r.hl:SetAllPoints(); r.hl:SetColorTexture(1, 1, 1, 0.05); r.hl:Hide()
        r.tag = r:CreateTexture(nil, "ARTWORK"); r.tag:SetSize(52, 18); r.tag:SetPoint("LEFT", 13, 0)
        r.tagT = Label(r, 11, C.text, "CENTER"); r.tagT:SetPoint("CENTER", r.tag)
        r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(21, 21); r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = Label(r, 13, C.text, "LEFT"); r.name:SetWordWrap(false)
        r.f = {}
        for _, c in ipairs(COLO) do local f = Label(r, 13, C.text, "RIGHT"); f:SetPoint("RIGHT", -c[2], 0); f:SetWidth(c[3]); f:SetWordWrap(false); r.f[c[1]] = f end
        r.hour = Label(r, 12, C.muted, "RIGHT"); r.hour:SetPoint("RIGHT", -150, 0)
        r.amt = Label(r, 13, C.text, "RIGHT"); r.amt:SetPoint("RIGHT", -18, 0)
        r:SetScript("OnEnter", function(self) if self.o and not self.o.head then self.hl:Show(); B.Tip(self) end end)
        r:SetScript("OnLeave", function(self) self.hl:Hide(); EtchebestCookMasterTip:Hide() end)
        r:SetScript("OnClick", function(self, btn)
            local o = self.o
            if not o or o.head then return end
            if btn == "RightButton" then
                if IsShiftKeyDown() and o.from then   -- retire une ligne notée par l'addon
                    for i, x in ipairs(o.from) do if x == o.ref then table.remove(o.from, i); break end end
                elseif o.id then DB.bilOff[o.id] = not DB.bilOff[o.id] and true or nil end
                B.ver = (B.ver or 0) + 1
                EtchebestCookMasterTip:Hide(); B.Refresh()
            elseif B.page == "obj" and B.kind.obj ~= "off" then   -- tout l'historique de cet objet
                B.kind.his = nil; B.Page("his"); bv.eb:SetText(o.name)
            end
        end)
        return r
    end
    function B.Tip(r)
        local o, T = r.o, EtchebestCookMasterTip
        local name = o.nm or o.name or "?"
        T:SetOwner(r, "ANCHOR_BOTTOMRIGHT"); T:AddLine("|c" .. (QC[o.q] or "ffffffff") .. name .. "|r")
        if B.page == "obj" then
            local n = 0
            for _, x in ipairs(B.All()) do
                if n < 7 and (o.id and (x.id == o.id or x.g == o.id) or not o.id and x.name == o.name) then
                    n = n + 1
                    T:AddDoubleLine(date("%d/%m %H:%M", x.t) .. "   " .. (x.k == "v" and "|cff4ade80Vendu " .. x.n .. "|r" or x.k == "a" and "|cffffffffAcheté " .. x.n .. "|r" or "|cffffb35cReçu " .. (x.g == o.id and x.gn or 0) .. " en dez|r"),
                        x.k == "d" and (x.p and "payé " .. Money(x.p) or "objet trouvé") or Money(R(x.v)), 0.6, 0.62, 0.66, 1, 1, 1)
                end
            end
            if not o.u and o.sn > 0 then T:AddLine("Coût inconnu : objet trouvé, ou trop peu d'achats connus par rapport aux ventes. Le gain n'est pas calculé.", 1, 0.7, 0.36, true) end
            T:AddLine(B.kind.obj == "off" and "Clic droit : compter à nouveau cet objet." or "Clic : tout son historique   ·   Clic droit : ne pas compter cet objet", 0.55, 0.57, 0.61, true)
        else
            if o.k == "d" then
                for _, g in ipairs(o.ref.got or {}) do T:AddLine(g[2] .. " × " .. B.Name(g[1]), 1, 1, 1) end
                T:AddDoubleLine("Payé", o.p and Money(o.p) or "objet trouvé", 0.7, 0.7, 0.7, 1, 1, 1); T:AddDoubleLine("Valeur des compos ce jour-là", Money(o.v), 0.7, 0.7, 0.7, 1, 1, 1)
            elseif o.n > 1 then T:AddDoubleLine("L'unité", Money(R(o.v / o.n)), 0.7, 0.7, 0.7, 1, 1, 1) end
            if o.tsm then T:AddLine("Repris de l'historique de TSM.", 0.7, 0.7, 0.7) end
            T:AddLine("Clic droit : ne pas compter cet objet" .. (o.from and "   ·   Maj + clic droit : retirer cette ligne" or ""), 0.55, 0.57, 0.61, true)
        end
        T:Show()
    end
    function B.PaintList()
        local obj = B.page == "obj"
        local nOff = 0
        for _ in pairs(DB.bilOff) do nOff = nOff + 1 end
        if nOff == 0 and B.kind.obj == "off" then B.kind.obj = nil end
        local prev
        for i, b in ipairs(bv.kb) do
            local c = (obj and { { nil, "Tous", 54 }, { "dez", "Dez", 48 }, { "craft", "Crafts", 60 }, { "compo", "Composants", 88 }, { "autre", "Autres", 60 }, { "off", "Non comptés (" .. nOff .. ")", 118 } } or { { nil, "Tout", 54 }, { "v", "Ventes", 62 }, { "a", "Achats", 62 }, { "d", "Dez", 48 } })[i]
            b:SetShown(c and (c[1] ~= "off" or nOff > 0) and true or false)
            if c then b.k = c[1]; b:SetWidth(c[3]); b.text:SetText(c[2]); b:SetActive(B.kind[B.page] == c[1]) end
        end
        local list = obj and B.Objects() or B.History()
        bv.hr:SetShown(obj); bv.lines:SetShown(obj)
        for k, h in pairs(bv.hd) do h.fs:SetTextColor(unpack(B.sort == k and C.accent or C.chalk)) end
        bv.list:SetPoint("TOPLEFT", 0, obj and -66 or -42)
        bv.note:SetText(obj and "Gain : prix de vente moins coût moyen, sur ce qui est vendu. Pour une compo, le coût est le prix des objets désenchantés pour l'avoir."
            or "Dez : valeur des compos reçues moins le prix payé. Total du jour : encaissé moins dépensé.")
        local fit = math.max(1, math.floor((Hooks.Num(bv.list:GetHeight()) or 340) / ROWH))
        B.maxTop = math.max(0, #list - fit); B.top = math.max(0, math.min(B.maxTop, B.top))
        for i = 1, math.max(fit, #B.rows) do
            local o = i <= fit and list[B.top + i]
            if o then
                local r = B.Row(i)
                r.o = o
                for _, f in pairs(r.f) do f:SetShown(obj) end
                local op = not obj and not o.head
                r.tag:SetShown(op); r.tagT:SetShown(op); r.hour:SetShown(op); r.amt:SetShown(not obj); r.icon:SetShown(not o.head)
                r.name:ClearAllPoints()
                if o.head then
                    r.bg:SetColorTexture(1, 1, 1, 0.07)
                    r.name:SetPoint("LEFT", 13, 0); r.name:SetPoint("RIGHT", -160, 0); r.name:SetText("|cffc4c9d1" .. o.head .. "|r")
                    r.amt:SetText(B.kind.his == "d" and Grey(o.n .. " dez") or BL.Sg(R(o.sum)))
                else
                    r.bg:SetColorTexture(1, 1, 1, (B.top + i) % 2 == 0 and 0.03 or 0)
                    local id = not obj and o.k == "d" and o.g or o.id
                    r.icon:SetTexture(id and select(5, C_Item.GetItemInfoInstant(id)) or 134400)
                    local q = o.q or o.id and select(3, C_Item.GetItemInfo(o.id))
                    local nm = "|c" .. (QC[q] or "ffffffff") .. (o.nm or o.name or "?") .. "|r"
                    if obj then
                        r.icon:SetPoint("LEFT", 13, 0); r.name:SetPoint("LEFT", 47, 0); r.name:SetPoint("RIGHT", -545, 0); r.name:SetText(nm)
                        r.f.b:SetText(o.bn > 0 and tostring(o.bn) or Grey("—")); r.f.u:SetText(o.u and Money(R(o.u)) or Grey("inconnu"))
                        r.f.s:SetText(o.sn > 0 and o.sn .. Grey(" pour ") .. Money(R(o.sv)) or Grey(o.dz and "dez " .. o.dz .. " fois" or "pas encore")); r.f.pm:SetText(o.pm and Money(R(o.pm)) or Grey("—"))
                        r.f.g:SetText(o.g and BL.Sg(R(o.g)) or Grey("—"))
                    else
                        local c = o.k == "v" and { 0.11, 0.33, 0.20 } or o.k == "a" and { 0.24, 0.26, 0.29 } or { 0.38, 0.24, 0.11 }
                        r.tag:SetColorTexture(c[1], c[2], c[3], 1); r.tagT:SetText(o.k == "v" and "|cff8ff0b0Vente|r" or o.k == "a" and "Achat" or "|cffffc58fDez|r")
                        r.icon:SetPoint("LEFT", 76, 0); r.name:SetPoint("LEFT", 108, 0); r.name:SetPoint("RIGHT", -200, 0)
                        r.name:SetText(nm .. (o.n > 1 and "  " .. Grey("× " .. o.n) or "") .. (o.k == "d" and o.g and "  " .. Grey("a donné " .. (o.gn or 1) .. " " .. B.Name(o.g)) or ""))
                        r.hour:SetText(date("%H:%M", o.t))
                        r.amt:SetText(o.k == "v" and BL.Sg(R(o.v)) or o.k == "a" and "-" .. Money(R(o.v)) or o.p and BL.Sg(R(o.v - o.p)) or Money(o.v))
                    end
                end
                r:Show()
            elseif B.rows[i] then B.rows[i]:Hide(); B.rows[i].o = nil end
        end
        bv.none:SetShown(#list == 0)
        bv.none:SetText(B.q ~= "" and "Aucun objet ne correspond à ta recherche." or "Rien sur cette période.")
        bv.count:SetText(#list > fit and string.format("%d à %d sur %d", B.top + 1, math.min(#list, B.top + fit), #list) or "")
    end

    -----------------------------------------------------------------
    -- Page « Crafts »
    -----------------------------------------------------------------
    local CCOL = { { "a", 13, 104, "CONSEIL" }, { "m", 131, 90, "MARGE ACTUELLE" }, { "g", 235, 84, "GAIN" }, { "pm", 333, 74, "PRIX MOYEN" }, { "u", 421, 74, "COÛT RÉEL" }, { "s", 509, 128, "VENDU" } }
    function B.CRow(i)
        local r = B.crow[i]
        if r then return r end
        r = CreateFrame("Button", nil, bv.clist); B.crow[i] = r
        r:SetHeight(30); r:SetPoint("TOPLEFT", 0, -(i - 1) * 30); r:SetPoint("TOPRIGHT", 0, -(i - 1) * 30)
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r.bg = r:CreateTexture(nil, "BACKGROUND"); r.bg:SetAllPoints()
        r.hl = r:CreateTexture(nil, "BACKGROUND", nil, 1); r.hl:SetAllPoints(); r.hl:SetColorTexture(1, 1, 1, 0.05); r.hl:Hide()
        r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(21, 21); r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = Label(r, 13, C.text, "LEFT"); r.name:SetWordWrap(false)
        r.f = {}
        for _, c in ipairs(CCOL) do local f = Label(r, 13, C.text, "RIGHT"); f:SetPoint("RIGHT", -c[2], 0); f:SetWidth(c[3]); f:SetWordWrap(false); r.f[c[1]] = f end
        r.tag = r:CreateTexture(nil, "ARTWORK"); r.tag:SetSize(96, 18); r.tag:SetPoint("RIGHT", -13, 0)
        r.tagT = Label(r, 11, C.text, "CENTER"); r.tagT:SetPoint("CENTER", r.tag)
        r.src = Label(r, 11, C.muted, "RIGHT"); r.src:SetPoint("RIGHT", -18, 0)
        r.bar0 = r:CreateTexture(nil, "ARTWORK"); r.bar0:SetSize(110, 6); r.bar0:SetPoint("RIGHT", -509, 0); r.bar0:SetColorTexture(1, 1, 1, 0.10)
        r.bar = r:CreateTexture(nil, "ARTWORK", nil, 1); r.bar:SetTexture(FLAT); r.bar:SetHeight(6); r.bar:SetPoint("LEFT", r.bar0, "LEFT")
        r:SetScript("OnEnter", function(self)
            local o = self.o
            if not o or not o.p and not o.mat then return end
            self.hl:Show()
            local T = EtchebestCookMasterTip
            T:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
            if o.mat then
                T:AddLine(B.Name(o.mat[1]), 1, 1, 1); T:AddDoubleLine("Coût moyen à l'unité", Money(R(o.mat[3])), 0.7, 0.7, 0.7, 1, 1, 1)
                local pr = GetReagentPrice(o.mat[1]); T:AddDoubleLine("Prix actuel à l'unité", pr and Money(R(pr)) or "inconnu", 0.7, 0.7, 0.7, 1, 1, 1)
                if o.mat[4] == "en partie trouvés" then T:AddLine("Ceux que tu n'as pas achetés comptent pour 0.", 0.8, 0.8, 0.8, true) end
            else
                T:AddLine(o.name, 1, 1, 1)
                if o.now then T:AddDoubleLine("Prix actuel à l'HV", Money(R(o.now)), 0.7, 0.7, 0.7, 1, 1, 1); T:AddDoubleLine("Composants aux prix actuels", Money(R(o.c)), 0.7, 0.7, 0.7, 1, 1, 1); T:AddDoubleLine("Marge, commission déduite", BL.Sg(R(o.m)) .. string.format(" (%d %%)", R(o.r * 100)), 0.7, 0.7, 0.7, 1, 1, 1) end
                if o.age > 3 then T:AddLine("Un des prix a " .. o.age .. " jours : rescanne l'HV avant de décider.", 1, 0.7, 0.36, true) end
                T:AddLine("Clic : voir les composants   ·   Clic droit : ne pas compter cet objet", 0.55, 0.57, 0.61, true)
            end
            T:Show()
        end)
        r:SetScript("OnLeave", function(self) self.hl:Hide(); EtchebestCookMasterTip:Hide() end)
        r:SetScript("OnClick", function(self, btn)
            local o = self.o
            if not o or not o.p then return end
            EtchebestCookMasterTip:Hide()
            if btn == "RightButton" then DB.bilOff[o.id] = true; B.ver = (B.ver or 0) + 1; B.Refresh() return end
            B.open = B.open ~= o.id and o.id or nil
            B.PaintCra()
        end)
        return r
    end
    function B.Stock(id)   -- sacs, banque et annonces en cours
        local n = C_Item.GetItemCount and C_Item.GetItemCount(id, true) or 0
        for _, c in pairs(DB.owned) do if time() - (c.t or 0) < 48 * 3600 then for _, x in ipairs(c.l or {}) do if x.id == id then n = n + x.n end end end end
        return n
    end
    function B.PaintCra()
        bv.old:SetActive(B.old and true or false)
        if B.old then frame.RefreshJournal() return end
        local all = B.Crafts()
        local T = { n = 0, s = 0, c = 0, k = 0 }
        local best, worst
        for _, x in ipairs(all) do
            if x.n > 0 then
                T.n, T.s, T.c, T.k = T.n + x.n, T.s + x.s, T.c + x.n * x.u, T.k + 1
                if not best or x.g > best.g then best = x end
                if not worst or x.g < worst.g then worst = x end
            end
        end
        local c = bv.ccard
        c[1].v:SetText(Money(R(T.s))); c[1].f[1]:SetText(tostring(T.n)); c[1].f[2]:SetText(tostring(T.k))
        c[2].v:SetText(Money(R(T.c))); c[2].f[1]:SetText(T.s > 0 and R(T.c / T.s * 100) .. " % du prix de vente" or "aucun"); c[2].f[2]:SetText("comptés gratuits")
        c[3].v:SetText(BL.Sg(R(T.s - T.c))); c[3].f[1]:SetText(best and best.g > 0 and best.name or "aucun"); c[3].f[2]:SetText(worst and worst.g < 0 and worst.name or "aucun à perte")
        for k, h in pairs(bv.chd) do h.fs:SetTextColor(unpack((B.csort or "g") == k and C.accent or C.chalk)) end
        local list = {}
        for i, x in ipairs(all) do
            x.z = i % 2 == 0; list[#list + 1] = x
            if B.open == x.id then
                local p = x.p
                if p.m then
                    list[#list + 1] = { head = true }
                    local tot = 0
                    for _, m in ipairs(p.m) do tot = tot + m[2] * m[3] end
                    for _, m in ipairs(p.m) do list[#list + 1] = { mat = m, sh = tot > 0 and m[2] * m[3] / tot or 0 } end
                end
                local st = B.Stock(x.id)
                list[#list + 1] = { txt = Grey("Fabriqués : ") .. R(p.made) .. Grey(p.noted > 0 and (p.made - p.noted >= 1 and string.format(", dont %d notés par l'addon et %d retrouvés par tes ventes", R(p.noted), R(p.made - p.noted)) or ", notés par l'addon") or ", retrouvés par tes ventes") .. Grey("     En stock : ") .. st }
                local a = p.u > 0 and p.u / (1 - AHCut())
                if a then list[#list + 1] = { txt = Grey("Prix pour ne rien perdre : ") .. Money(R(a)) .. Grey("     Prix conseillé (+" .. (DB.logMargin or 10) .. " %) : ") .. Money(R(a * (1 + (DB.logMargin or 10) / 100))) } end
            end
        end
        local fit = math.max(1, math.floor((Hooks.Num(bv.clist:GetHeight()) or 300) / 30))
        B.cmax = math.max(0, #list - fit); B.ctop = math.max(0, math.min(B.cmax, B.ctop or 0))
        for i = 1, math.max(fit, #B.crow) do
            local o = i <= fit and list[B.ctop + i]
            if o then
                local r = B.CRow(i)
                r.o = o
                local main, mat = o.p ~= nil, o.mat
                r.bg:SetColorTexture(main and 1 or 0, main and 1 or 0, main and 1 or 0, main and (B.open == o.id and 0.08 or o.z and 0.03 or 0) or 0.22)
                r.icon:SetShown(main or mat and true or false); r.tag:SetShown(main); r.tagT:SetShown(main); r.bar0:SetShown(mat and true or false); r.bar:SetShown(mat and true or false); r.src:SetShown(mat or o.head or false)
                for _, f in pairs(r.f) do f:SetText("") end
                r.name:ClearAllPoints()
                if main then
                    r.icon:SetPoint("LEFT", 13, 0); r.icon:SetTexture(select(5, C_Item.GetItemInfoInstant(o.id)) or 134400)
                    r.name:SetPoint("LEFT", 47, 0); r.name:SetPoint("RIGHT", -645, 0)
                    local q = select(3, C_Item.GetItemInfo(o.id)); r.name:SetText("|c" .. (QC[q] or "ffffffff") .. o.name .. "|r")
                    r.f.s:SetText(o.n > 0 and R(o.n) .. Grey(" pour ") .. Money(R(o.s)) or Grey("rien")); r.f.u:SetText(Money(R(o.u))); r.f.pm:SetText(o.pm and Money(R(o.pm)) or Grey("—"))
                    r.f.g:SetText(o.g and BL.Sg(R(o.g)) or Grey("—")); r.f.m:SetText(o.m and BL.Sg(R(o.m)) or Grey("—"))
                    r.tag:SetColorTexture(o.col[1], o.col[2], o.col[3], 1); r.tagT:SetText(o.adv)
                elseif mat then
                    r.icon:SetPoint("LEFT", 47, 0); r.icon:SetTexture(select(5, C_Item.GetItemInfoInstant(mat[1])) or 134400)
                    r.name:SetPoint("LEFT", 79, 0); r.name:SetPoint("RIGHT", -645, 0); r.name:SetText(mat[2] .. Grey(" × ") .. B.Name(mat[1]))
                    PaintTex(r.bar, C.accent[1], C.accent[2], C.accent[3], 1); r.bar:SetWidth(math.max(1, 110 * o.sh))
                    local pr = GetReagentPrice(mat[1])
                    r.f.u:SetText(R(o.sh * 100) .. " %"); r.f.pm:SetText(Money(R(mat[2] * mat[3]))); r.f.g:SetText(pr and Money(R(mat[2] * pr)) or Grey("inconnu")); r.src:SetText(mat[4])
                elseif o.head then
                    r.name:SetPoint("LEFT", 47, 0); r.name:SetText(Grey("Composants")); r.f.u:SetText(Grey("Part")); r.f.pm:SetText(Grey("Payé")); r.f.g:SetText(Grey("Actuel")); r.src:SetText("D'où vient le coût")
                else r.name:SetPoint("LEFT", 47, 0); r.name:SetPoint("RIGHT", -18, 0); r.name:SetText(o.txt) end
                r:Show()
            elseif B.crow[i] then B.crow[i]:Hide(); B.crow[i].o = nil end
        end
        bv.cnone:SetShown(#all == 0)
    end

    -----------------------------------------------------------------
    function B.PaintDez()
        local T = { n = 0, p = 0, v = 0, w = 0, f = 0, fv = 0 }
        for _, o in ipairs(B.cur) do
            if o.k == "d" then
                if o.p then T.n, T.p, T.v = T.n + 1, T.p + o.p, T.v + o.v; if o.v > o.p then T.w = T.w + 1 end else T.f, T.fv = T.f + 1, T.fv + o.v end
            end
        end
        bv.eq[2].l:SetText("Payé pour " .. T.n .. " objets"); bv.eq[2].v:SetText(Money(T.p)); bv.eq[1].v:SetText(Money(T.v)); bv.eq[3].v:SetText(BL.Sg(T.v - T.p))
        bv.eq[4].v:SetText(T.w .. " sur " .. T.n)
        Hooks.RefreshDez()
        frame.dv.hint:SetText(T.f > 0 and string.format("Plus %d dez d'objets trouvés, non achetés : %s de compos.", T.f, Money(T.fv)) or "Valeur des compos au prix de l'HV le jour du dez, commission déduite.")
    end
    function B.Place()
        local on, pg, dv, jv = DB.tab == "journal", B.page, frame.dv, frame.jv
        bv.vue:SetShown(on and pg == "vue"); bv.lst:SetShown(on and (pg == "obj" or pg == "his")); bv.dez:SetShown(on and pg == "dez")
        bv.cra:SetShown(on and pg == "cra" and not B.old); bv.old:SetShown(on and pg == "cra")
        jv:SetShown(on and pg == "cra" and B.old and true or false); jv:SetPoint("TOPLEFT", 21, -138)
        if on and pg == "dez" then
            if dv.view ~= "log" then B.back = dv.view or false; dv.view = "log"; dv.ignView = nil; dv.sf:SetVerticalScroll(0) end
            dv:SetPoint("TOPLEFT", 21, -143); dv:SetPoint("BOTTOMRIGHT", -21, 13)   -- sa première rangée est vide ici
        else
            if B.back ~= nil then dv.view, B.back = B.back or nil, nil end
            dv:SetPoint("TOPLEFT", 21, -104); dv:SetPoint("BOTTOMRIGHT", -21, 13)
        end
        dv:SetShown(DB.tab == "de" or on and pg == "dez")
    end
    function B.Show(on)
        Hooks.AnimEnd("slide")
        if on then B.Import() end
        bv:SetShown(on)
        if B.page == "dez" and not Hooks.IsEnchanter() then B.page = "vue" end
        B.Place()
    end
    function B.Page(p)
        if p == B.page then return end
        B.page, B.top = p, 0
        if B.q ~= "" then B.q = ""; bv.eb:SetText("") end
        B.Place(); B.Refresh(); B.Go()
        FadeIn(p == "vue" and bv.vue or p == "cra" and (B.old and frame.jv or bv.cra) or p == "dez" and frame.dv or bv.lst)
    end
    function B.Refresh()
        if not bv or not frame:IsShown() or DB.tab ~= "journal" then return end
        NormalizeSource()
        for _, b in ipairs(bv.per) do b:SetActive(b.per == B.per); b:SetShown(not (B.page == "cra" and B.old)) end
        for _, b in ipairs(bv.pg) do b:SetActive(b.page == B.page); if b.page == "dez" then b:SetShown(Hooks.IsEnchanter()) end end
        frame.dv.per = B.per
        B.Load()
        if B.page == "vue" then B.PaintVue()
        elseif B.page == "cra" then B.PaintCra()
        elseif B.page == "dez" then B.PaintDez()
        else B.PaintList() end
    end
    function B.Build()
        bv = CreateFrame("Frame", nil, frame); frame.bv = bv
        bv:SetPoint("TOPLEFT", 21, -104); bv:SetPoint("BOTTOMRIGHT", -21, 13); bv:Hide()
        B.per = 7
        bv.pg, bv.per = {}, {}
        for i, c in ipairs(PAGES) do
            local b = FlatButton(bv, c[3], 24, c[2]); bv.pg[i] = b
            if i == 1 then b:SetPoint("TOPLEFT", 0, 0) else b:SetPoint("LEFT", bv.pg[i - 1], "RIGHT", 5, 0) end
            b.page = c[1]
            b:SetScript("OnClick", function() B.Page(c[1]) end)
        end
        for i, c in ipairs({ { "Tout", 50 }, { "30 jours", 68, 30 }, { "7 jours", 62, 7 }, { "Aujourd'hui", 86, 1 } }) do
            local b = FlatButton(bv, c[2], 24, c[1]); bv.per[i] = b
            if i == 1 then b:SetPoint("TOPRIGHT", 0, 0) else b:SetPoint("RIGHT", bv.per[i - 1], "LEFT", -5, 0) end
            b.per = c[3]
            b:SetScript("OnClick", function() B.per, B.top = c[3], 0; frame.dv.sf:SetVerticalScroll(0); B.Refresh(); B.Go() end)
        end
        local function Panel(p, y, h)
            local f = CreateFrame("Frame", nil, p); f:SetPoint("TOPLEFT", 0, -y); f:SetPoint("TOPRIGHT", 0, -y); if h then f:SetHeight(h) end
            if ROUND then Hooks.FxPanel(f, 0, 0, 0, 0) end
            return f
        end
        -- vue d'ensemble
        local p = CreateFrame("Frame", nil, bv); bv.vue = p; p:SetPoint("TOPLEFT", 0, -34); p:SetPoint("BOTTOMRIGHT")
        bv.cards = {}
        local L = { { "Encaissé", "Meilleur objet", "Ventes" }, { "Dépensé", "Plus grosse dépense", "Achats" }, { "Bénéfice", "Plus rentable", "Stock à vendre" } }
        for i = 1, 3 do
            local f = CreateFrame("Frame", nil, p); f:SetHeight(104); bv.cards[i] = f
            if ROUND then Hooks.FxPanel(f, 0, 0, 0, 0) end
            local t = Label(f, 11, C.muted, "LEFT"); t:SetPoint("TOPLEFT", 14, -9); t:SetText(L[i][1])
            f.v = Label(f, 22, C.text, "LEFT"); f.v:SetPoint("TOPLEFT", 14, -23)
            f.f = {}
            for j, x in ipairs({ "Par jour", L[i][2], L[i][3] }) do
                local a = Label(f, 11, C.muted, "LEFT"); a:SetPoint("TOPLEFT", 14, -37 - j * 16); a:SetText(x)
                f.f[j] = Label(f, 11, C.text, "RIGHT"); f.f[j]:SetPoint("TOPRIGHT", -14, -37 - j * 16); f.f[j]:SetWidth(155); f.f[j]:SetWordWrap(false)
            end
        end
        local function Fit() local w = ((Hooks.Num(p:GetWidth()) or 909) - 16) / 3; for i, f in ipairs(bv.cards) do f:SetPoint("TOPLEFT", (i - 1) * (w + 8), 0); f:SetWidth(w) end end
        Fit()
        local g = Panel(p, 112); bv.graph = g; g:SetPoint("BOTTOMRIGHT", 0, 168)
        bv.cap = Label(g, 13, C.text, "LEFT"); bv.cap:SetPoint("TOPLEFT", 18, -10)
        bv.zero = g:CreateTexture(nil, "ARTWORK", nil, 1); bv.zero:SetColorTexture(1, 1, 1, 0.25); bv.zero:SetHeight(1); NoSnap(bv.zero)
        bv.cur = g:CreateTexture(nil, "OVERLAY"); bv.cur:SetColorTexture(1, 1, 1, 0.5); bv.cur:SetWidth(1); bv.cur:Hide()
        bv.xl = Label(g, 10, C.muted, "LEFT"); bv.xl:SetPoint("BOTTOMLEFT", 18, 6)
        bv.xr = Label(g, 10, C.muted, "RIGHT"); bv.xr:SetPoint("BOTTOMRIGHT", -18, 6)
        g:EnableMouse(true)
        g:SetScript("OnEnter", function() B.hover = true end)
        g:SetScript("OnLeave", function() B.hover = nil; bv.cur:Hide(); if B.T then B.Cap() end end)
        g:SetScript("OnUpdate", function(self)
            if not B.hover or not B.pts or not GetCursorPosition then return end
            local x, l = GetCursorPosition(), Hooks.Num(self:GetLeft())
            local s, W = Hooks.Num(self:GetEffectiveScale()) or 1, (Hooks.Num(self:GetWidth()) or 890) - 36
            if not (Hooks.Num(x) and l) then return end
            local n = #B.pts
            local i = math.max(1, math.min(n, math.ceil((x / s - l - 18) / W * n)))
            bv.cur:ClearAllPoints(); bv.cur:SetPoint("BOTTOMLEFT", 18 + W * i / n, 22); bv.cur:SetPoint("TOPLEFT", 18 + W * i / n, -32); bv.cur:Show()
            B.Cap(B.pts[i])
        end)
        local t = Panel(p, 0, 144); t:ClearAllPoints(); t:SetPoint("BOTTOMLEFT", 0, 18); t:SetPoint("BOTTOMRIGHT", 0, 18)
        local nt = Label(p, 10, C.muted, "LEFT"); nt:SetPoint("BOTTOMLEFT", 2, 1); nt:SetText("Un objet acheté et pas encore revendu compte comme une dépense. Clic sur une activité : voir ses objets.")
        local h0 = Label(t, 10, C.chalk, "LEFT"); h0:SetPoint("TOPLEFT", 14, -8); h0:SetText("ACTIVITÉ")
        for i, x in ipairs({ "DÉPENSÉ", "ENCAISSÉ", "BÉNÉFICE" }) do local h = Label(t, 10, C.chalk, "RIGHT"); h:SetPoint("TOPRIGHT", -18 - (3 - i) * 170, -8); h:SetText(x) end
        for i, c in ipairs(ACT) do
            local r = CreateFrame("Button", nil, t); B.act[i] = r; r:SetHeight(29); r:SetPoint("TOPLEFT", 0, -25 - (i - 1) * 29); r:SetPoint("TOPRIGHT", 0, -25 - (i - 1) * 29)
            local bg = r:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(1, 1, 1, i % 2 == 1 and 0.03 or 0)
            local hl = r:CreateTexture(nil, "BACKGROUND", nil, 1); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.06); hl:Hide()
            local n = Label(r, 13, C.text, "LEFT"); n:SetPoint("LEFT", 14, 0); n:SetText(c[2])
            r.f = {}
            for j = 1, 3 do r.f[j] = Label(r, 13, C.text, "RIGHT"); r.f[j]:SetPoint("RIGHT", -18 - (3 - j) * 170, 0) end
            r:SetScript("OnEnter", function(self)
                hl:Show()
                local T = EtchebestCookMasterTip
                T:SetOwner(self, "ANCHOR_TOP"); T:AddLine(c[2], 1, 1, 1)
                T:AddLine(c[1] == "dez" and "Dépensé : les objets achetés pour le dez et les compos. Encaissé : les compos vendues." or c[1] == "craft" and "Ce que tu fabriques, et les composants achetés pour ça." or c[1] == "compo" and "Composants surtout revendus tels quels, et cuirs bruts." or "Tout le reste : achat-revente, objets trouvés, achats pour toi.", 0.8, 0.8, 0.8, true)
                T:AddLine("Ce que tu n'as pas encore revendu compte comme une dépense. Clic : voir les objets.", 1, 0.7, 0.36, true); T:Show()
            end)
            r:SetScript("OnLeave", function() hl:Hide(); EtchebestCookMasterTip:Hide() end)
            r:SetScript("OnClick", function() B.kind.obj = c[1]; EtchebestCookMasterTip:Hide(); B.Page("obj") end)
        end
        p:SetScript("OnSizeChanged", function() Fit(); if p:IsShown() and B.T then B.PaintVue() end end)
        -- par objet et historique
        local q = CreateFrame("Frame", nil, bv); bv.lst = q; q:SetPoint("TOPLEFT", 0, -34); q:SetPoint("BOTTOMRIGHT", 0, 16)
        if ROUND then Hooks.FxPanel(q, 0, 0, 0, 0) end
        bv.kb = {}
        for i = 1, 6 do
            local b = FlatButton(q, 54, 20, ""); bv.kb[i] = b
            if i == 1 then b:SetPoint("TOPLEFT", 13, -11) else b:SetPoint("LEFT", bv.kb[i - 1], "RIGHT", 5, 0) end
            b:SetScript("OnClick", function() B.kind[B.page] = b.k; B.top = 0; B.Refresh() end)
        end
        local eb = CreateFrame("EditBox", nil, q, "BackdropTemplate"); bv.eb = eb
        eb:SetSize(190, 20); eb:SetPoint("TOPRIGHT", -13, -11); eb:SetAutoFocus(false); eb:SetMaxLetters(60)
        SetFontSafe(eb, 12); eb:SetTextColor(unpack(C.text)); eb:SetTextInsets(10, 10, 0, 0); Skin(eb, C.panel, C.border)
        local ph = Label(eb, 11, C.muted, "LEFT"); ph:SetPoint("LEFT", 10, 0); ph:SetText("Chercher un objet")
        eb:SetScript("OnTextChanged", function(self)
            B.q = self:GetText() or ""
            ph:SetShown(B.q == "" and not self:HasFocus()); B.top = 0
            if B.T and DB.tab == "journal" and q:IsShown() then B.PaintList() end
        end)
        eb:SetScript("OnEditFocusGained", function(self) ph:Hide(); self:SetBackdropBorderColor(unpack(C.accent)) end)
        eb:SetScript("OnEditFocusLost", function(self) ph:SetShown(B.q == ""); self:SetBackdropBorderColor(unpack(C.border)) end)
        eb:SetScript("OnEnterPressed", eb.ClearFocus)
        eb:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
        bv.count = Label(q, 10, C.muted, "RIGHT"); bv.count:SetPoint("RIGHT", eb, "LEFT", -12, 0)
        local hr = CreateFrame("Frame", nil, q); bv.hr = hr; hr:SetPoint("TOPLEFT", 0, -44); hr:SetPoint("TOPRIGHT", 0, -44); hr:SetHeight(18)
        local hn = Label(hr, 10, C.chalk, "LEFT"); hn:SetPoint("LEFT", 47, 0); hn:SetText("OBJET")
        bv.hd = {}
        for _, c in ipairs(COLO) do
            local h = CreateFrame("Button", nil, hr); h:SetSize(c[3], 18); h:SetPoint("RIGHT", -c[2], 0); bv.hd[c[1]] = h
            h.fs = Label(h, 10, C.chalk, "RIGHT"); h.fs:SetPoint("RIGHT", 0, 0); h.fs:SetText(c[4])
            h:SetScript("OnClick", function() if B.sort == c[1] then B.up = not B.up else B.sort, B.up = c[1], nil end B.top = 0; B.PaintList() end)
        end
        bv.list = CreateFrame("Frame", nil, q); bv.list:SetPoint("TOPLEFT", 0, -66); bv.list:SetPoint("BOTTOMRIGHT", 0, 4)
        bv.list:EnableMouseWheel(true)
        bv.list:SetScript("OnMouseWheel", function(_, d)
            local n = math.max(0, math.min(B.maxTop or 0, B.top - d * 3))
            if n ~= B.top then B.top = n; B.PaintList() end
        end)
        bv.list:SetScript("OnSizeChanged", function() if q:IsShown() and B.T then B.PaintList() end end)
        local lines = CreateFrame("Frame", nil, q); bv.lines = lines; lines:SetAllPoints(bv.list); lines:SetFrameLevel(bv.list:GetFrameLevel() + 3)
        for _, c in ipairs(COLO) do
            local x = lines:CreateTexture(nil, "OVERLAY"); x:SetColorTexture(C.chalk[1], C.chalk[2], C.chalk[3], 0.14); x:SetWidth(1); NoSnap(x)
            x:SetPoint("TOPRIGHT", -(c[2] + c[3] + 7), -8); x:SetPoint("BOTTOMRIGHT", -(c[2] + c[3] + 7), 8)
        end
        bv.none = Label(q, 12, C.muted, "CENTER"); bv.none:SetPoint("CENTER", 0, -10)
        bv.note = Label(q, 10, C.muted, "LEFT"); bv.note:SetPoint("TOPLEFT", q, "BOTTOMLEFT", 2, -3)
        -- crafts
        local k = CreateFrame("Frame", nil, bv); bv.cra = k; k:SetPoint("TOPLEFT", 0, -34); k:SetPoint("BOTTOMRIGHT")
        bv.old = FlatButton(bv, 104, 24, "Derniers crafts"); bv.old:SetPoint("LEFT", bv.pg[#PAGES], "RIGHT", 13, 0)
        bv.old:SetScript("OnClick", function() B.old = not B.old or nil; B.Place(); B.Refresh() end)
        bv.ccard = {}
        local cw = ((Hooks.Num(k:GetWidth()) or 909) - 16) / 3
        for i, x in ipairs({ { "Encaissé", "Objets vendus", "Recettes différentes" }, { "Coût de ces objets", "Payé en moyenne", "Composants trouvés" }, { "Gain des crafts", "Le plus rentable", "Le moins rentable" } }) do
            local f = CreateFrame("Frame", nil, k); f:SetHeight(86); bv.ccard[i] = f
            if ROUND then Hooks.FxPanel(f, 0, 0, 0, 0) end
            local t = Label(f, 11, C.muted, "LEFT"); t:SetPoint("TOPLEFT", 14, -8); t:SetText(x[1])
            f.v = Label(f, 22, C.text, "LEFT"); f.v:SetPoint("TOPLEFT", 14, -21); f.f = {}
            for j = 1, 2 do
                local a = Label(f, 11, C.muted, "LEFT"); a:SetPoint("TOPLEFT", 14, -34 - j * 16); a:SetText(x[j + 1])
                f.f[j] = Label(f, 11, C.text, "RIGHT"); f.f[j]:SetPoint("TOPRIGHT", -14, -34 - j * 16); f.f[j]:SetWidth(160); f.f[j]:SetWordWrap(false)
            end
        end
        local function CFit() cw = ((Hooks.Num(k:GetWidth()) or 909) - 16) / 3; for i, f in ipairs(bv.ccard) do f:SetPoint("TOPLEFT", (i - 1) * (cw + 8), 0); f:SetWidth(cw) end end
        CFit()
        local z = Panel(k, 94); z:SetPoint("BOTTOMRIGHT", 0, 16)
        local zn = Label(z, 10, C.chalk, "LEFT"); zn:SetPoint("TOPLEFT", 47, -10); zn:SetText("OBJET FABRIQUÉ")
        bv.chd = {}
        for _, c in ipairs(CCOL) do
            local h = CreateFrame("Button", nil, z); h:SetSize(c[3], 18); h:SetPoint("TOPRIGHT", -c[2], -6); bv.chd[c[1]] = h
            h.fs = Label(h, 10, C.chalk, c[1] == "a" and "CENTER" or "RIGHT"); h.fs:SetPoint(c[1] == "a" and "CENTER" or "RIGHT", c[1] == "a" and 4 or 0, 0); h.fs:SetText(c[4])
            h:SetScript("OnClick", function() if (B.csort or "g") == c[1] then B.cup = not B.cup else B.csort, B.cup = c[1], nil end B.ctop = 0; B.PaintCra() end)
        end
        bv.clist = CreateFrame("Frame", nil, z); bv.clist:SetPoint("TOPLEFT", 0, -28); bv.clist:SetPoint("BOTTOMRIGHT", 0, 3)
        bv.clist:EnableMouseWheel(true)
        bv.clist:SetScript("OnMouseWheel", function(_, d)
            local n = math.max(0, math.min(B.cmax or 0, (B.ctop or 0) - d * 3))
            if n ~= B.ctop then B.ctop = n; B.PaintCra() end
        end)
        k:SetScript("OnSizeChanged", function() CFit(); if k:IsShown() and B.T and not B.old then B.PaintCra() end end)
        bv.cnone = Label(z, 12, C.muted, "CENTER"); bv.cnone:SetPoint("CENTER", 0, 0); bv.cnone:SetText("Aucun craft vendu sur cette période.")
        local kn = Label(k, 10, C.muted, "LEFT"); kn:SetPoint("BOTTOMLEFT", 2, 1); kn:SetText("Gain : vente moins prix payé des composants. Conseil : aux prix actuels de l'HV, « à refaire » à partir de 10 % de marge. Clic sur un objet : ses composants.")
        -- dez : payé, reçu, gain
        local e = Panel(bv, 34, 58); bv.dez = e; bv.eq = {}
        for i, x in ipairs({ { "Valeur des compos reçues", 18 }, { "", 232 }, { "Gain des dez", 480 }, { "Dez gagnants", 700 } }) do
            local l = Label(e, 11, C.muted, "LEFT"); l:SetPoint("TOPLEFT", x[2], -9); l:SetText(x[1])
            local v = Label(e, 19, C.text, "LEFT"); v:SetPoint("TOPLEFT", x[2], -25)
            bv.eq[i] = { l = l, v = v }
        end
        for i, x in ipairs({ "—", "=" }) do local l = Label(e, 19, C.muted, "LEFT"); l:SetPoint("TOPLEFT", i == 1 and 200 or 448, -25); l:SetText(x) end
    end
end
Hooks.InitBil()

-- Champ de recherche de l'onglet Recettes
Hooks.BuildSearch = function()
    local f = CreateFrame("EditBox", nil, frame, "BackdropTemplate")
    f:SetSize(233, 22); f:SetPoint("TOPLEFT", 21, -136)
    f:SetAutoFocus(false); f:SetMaxLetters(60)
    SetFontSafe(f, 11); f:SetJustifyH("LEFT"); f:SetTextColor(unpack(C.text)); f:SetTextInsets(10, 24, 0, 0)
    Skin(f, C.panel, C.border)
    f.ph = Label(f, 11, C.muted, "LEFT"); f.ph:SetPoint("LEFT", 10, 0); f.ph:SetText("Rechercher : recette ou composant")
    local x = CreateFrame("Button", nil, f)
    x:SetSize(20, 20); x:SetPoint("RIGHT", -2, 0); x:Hide()
    x.t = Label(x, 15, C.muted, "CENTER"); x.t:SetPoint("CENTER"); x.t:SetText("×")
    x.aCur, x.aTarget = 0, 0
    x.aApply = function(self, t) self.t:SetTextColor(Mix(C.muted, { 1, 1, 1, 1 }, t)) end
    x:SetScript("OnEnter", function(self) AnimTo(self, 1) end)
    x:SetScript("OnLeave", function(self) AnimTo(self, 0) end)
    local function Apply()
        local q = Hooks.Norm(f:GetText()):gsub("^%s+", ""):gsub("%s+$", "")
        q = q ~= "" and q or nil
        if q == state.search then return end
        state.search, state.searchTry = q, 0
        if frame.scroll then frame.scroll:SetVerticalScroll(0) end
        Refresh()
    end
    -- quiet : appelé pendant un calcul, la liste est déjà en train de se refaire
    Hooks.ClearSearch = function(quiet)
        f:SetText(""); f.ph:Show(); x:Hide()
        if quiet then state.search, state.searchProf = nil, nil else Apply() end
    end
    x:SetScript("OnClick", function() Hooks.ClearSearch(); f:ClearFocus() end)
    f:SetScript("OnTextChanged", function(self, user)
        local empty = self:GetText() == ""
        self.ph:SetShown(empty); x:SetShown(not empty)
        if not user then return end
        self.n = (self.n or 0) + 1
        local n = self.n
        C_Timer.After(0.15, function() if self.n == n then Apply() end end)   -- attend la fin de la frappe
    end)
    f:SetScript("OnEnterPressed", f.ClearFocus)
    f:SetScript("OnEscapePressed", function(self) Hooks.ClearSearch(); self:ClearFocus() end)
    f:SetScript("OnEditFocusGained", function(self) self:SetBackdropBorderColor(unpack(C.accent)); self:HighlightText() end)
    f:SetScript("OnEditFocusLost", function(self) self:SetBackdropBorderColor(unpack(C.border)); self:HighlightText(0, 0) end)
    f:SetScript("OnEnter", function(self)
        EtchebestCookMasterTip:SetOwner(self, "ANCHOR_BOTTOM")
        EtchebestCookMasterTip:AddLine("Rechercher dans le métier affiché", 1, 1, 1)
        EtchebestCookMasterTip:AddLine("Nom de la recette, de l'objet fabriqué ou d'un composant. Les accents ne comptent pas. Échap : tout réafficher.", 0.8, 0.8, 0.8, true)
        EtchebestCookMasterTip:Show()
    end)
    f:SetScript("OnLeave", function() EtchebestCookMasterTip:Hide() end)
    frame.search = f
end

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
        title:ClearAllPoints(); title:SetPoint("TOPLEFT", 21, -13)
        title:SetText(Hooks.fx and ("Etchebest |cff" .. AccentHex() .. "CookMaster|r") or "Etchebest CookMaster")
    end
    local sub = Label(frame, 10, C.muted, "LEFT")
    frame.sub = sub
    sub:SetPoint("TOPLEFT", 21, -39)
    sub:SetText("la rentabilité à la carte")

    local close = FlatButton(frame, 26, 26, "×")
    if ROUND then close:SetSize(24, 24) end
    if ROUND then close:SetPoint("TOPRIGHT", -21, -13) else close:SetPoint("TOPRIGHT", -10, -10) end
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
            EtchebestCookMasterTip:SetOwner(self, "ANCHOR_BOTTOM"); EtchebestCookMasterTip:AddLine(c[1], 1, 1, 1); EtchebestCookMasterTip:Show()
        end)
        b:SetScript("OnLeave", function(self) AnimTo(self, 0); EtchebestCookMasterTip:Hide() end)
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
    if Hooks.fx then tx = 21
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
    for _, t in ipairs({ { "list", "Recettes" }, { "de", "Désenchantement" }, { "sell", "Vendre" }, { "journal", "Bilan" }, { "options", "Options" } }) do
        local tb = MakeTab(frame, t[2])
        tb:SetPoint("TOPLEFT", tx, Hooks.fx and -61 or -58); tb.px = tx
        if ROUND then local tw = t[1] == "de" and 128 or 84; tb:SetWidth(tw); tx = tx + tw + 2 else tx = tx + tb:GetWidth() + 6 end
        local key = t[1]
        frame.tabOrder[#frame.tabOrder + 1] = key
        tb:SetScript("OnClick", function() SetTab(key, true) end)
        frame.tabs[key] = tb
    end

    if Hooks.fx then
        local ln = frame:CreateTexture(nil, "OVERLAY"); ln:SetTexture(FLAT); ln:SetHeight(2); frame.tabLine = ln
        local function P() local a = frame.tabs[DB.tab] and AccFor(frame.tabs[DB.tab]) or C.accent; PaintTex(ln, a[1], a[2], a[3], 1) end
        P(); OnAccent(P)
    end

    -- Barre d'outils
    local btnTSM = FlatButton(frame, 60, 24, "TSM")
    btnTSM:SetPoint("TOPLEFT", 21, -104)
    btnTSM:SetScript("OnClick", function() DB.source = "TSM"; Refresh() end)
    local btnAuc = FlatButton(frame, 90, 24, "Auctionator")
    btnAuc:SetPoint("LEFT", btnTSM, "RIGHT", 5, 0)
    btnAuc:SetScript("OnClick", function() DB.source = "Auctionator"; Refresh() end)
    frame.btnTSM, frame.btnAuc = btnTSM, btnAuc
    -- Aucun addon de prix : liens pour les télécharger
    local dlAuc = FlatButton(frame, 150, 24, "Obtenir Auctionator")
    dlAuc:SetPoint("TOPLEFT", 21, -104)
    dlAuc:SetScript("OnClick", function() Hooks.ShowURL("Auctionator", "https://www.curseforge.com/wow/addons/auctionator") end)
    local dlTSM = FlatButton(frame, 130, 24, "Obtenir TSM")
    dlTSM:SetPoint("LEFT", dlAuc, "RIGHT", 5, 0)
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
        frame.btnTSM:ClearAllPoints(); frame.btnTSM:SetPoint("TOPLEFT", 21, -104)
        frame.btnAuc:ClearAllPoints()
        if t then frame.btnAuc:SetPoint("LEFT", frame.btnTSM, "RIGHT", 5, 0)
        else frame.btnAuc:SetPoint("TOPLEFT", 21, -104) end
        local last = none and frame.dlTSM or (a and frame.btnAuc or frame.btnTSM)
        frame.lastSrcBtn = last
        frame.chkProc:ClearAllPoints(); frame.chkProc:SetPoint("LEFT", last, "RIGHT", 21, 0)
        frame.btnTSM:SetActive(DB.source == "TSM")
        frame.btnAuc:SetActive(DB.source ~= "TSM")
    end

    local chk = Checkbox(frame, "Proc Cordon bleu (x1.50)")
    chk:SetPoint("LEFT", btnAuc, "RIGHT", 21, 0)
    chk:SetScript("OnClick", function() DB.cordon = not DB.cordon; Refresh() end)
    frame.chkProc = chk

    local chkU = Checkbox(frame, "Recettes non apprises")
    chkU:SetPoint("TOPRIGHT", -21, -58)
    chkU:SetScript("OnClick", function() DB.showUnlearned = not DB.showUnlearned; Refresh() end)
    frame.chkUnl = chkU

    local chkS = Checkbox(frame, "Liste de courses")
    chkS:SetPoint("TOPRIGHT", chkU, "TOPLEFT", -21, 0)
    chkS:SetScript("OnClick", function() DB.showShop = not (DB.showShop ~= false); Hooks.ShopApply(); Refresh() end)
    frame.chkShop = chkS

    local lbl = Label(frame, 11, C.text, "LEFT")
    lbl:SetPoint("LEFT", chk, "RIGHT", 13, 0)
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
    lbl2:SetPoint("LEFT", eb, "RIGHT", 13, 0)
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
        EtchebestCookMasterTip:SetOwner(self, "ANCHOR_BOTTOM")
        EtchebestCookMasterTip:AddLine("Taux de vente minimum", 1, 1, 1)
        EtchebestCookMasterTip:AddLine("Cache les objets vendus moins de X fois par jour (moyenne région TSM). 0 = pas de filtre.", 0.8, 0.8, 0.8, true)
        EtchebestCookMasterTip:AddLine("Ce chiffre vient toujours de TSM, même avec les prix d'Auctionator, qui ne le donne pas. Il faut l'application TSM sur l'ordinateur pour le tenir à jour.", 1, 0.7, 0.36, true)
        EtchebestCookMasterTip:Show()
    end)
    eb2:HookScript("OnLeave", function() EtchebestCookMasterTip:Hide() end)
    frame.minSold = eb2

    local btnRef = FlatButton(frame, 80, 24, "Actualiser")
    btnRef:SetPoint("TOPRIGHT", -21, -104)
    frame.stamp = Label(frame, 10, C.muted, "RIGHT")
    frame.stamp:SetPoint("TOPRIGHT", -21, -142)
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
        EtchebestCookMasterTip:SetOwner(self, "ANCHOR_BOTTOM")
        EtchebestCookMasterTip:AddLine("Scanner les objets et leurs composants", 1, 1, 1)
        EtchebestCookMasterTip:AddLine("Lance dans Auctionator la recherche des objets fabriqués par les recettes affichées et de tous leurs composants, pour mettre leurs prix à jour, puis relit les prix.", 0.75, 0.75, 0.75, true)
        EtchebestCookMasterTip:Show()
    end)
    scanBtn:SetScript("OnLeave", function() EtchebestCookMasterTip:Hide() end)
    scanBtn:Hide()
    frame.scanBtn = scanBtn
    frame.info = Label(frame, 10, C.muted, "LEFT")
    Hooks.BuildSearch()
    frame.info:SetPoint("TOPLEFT", 267, -142)
    frame.info:SetPoint("RIGHT", frame.stamp, "LEFT", -12, 0)
    frame.info:SetWordWrap(false)
    local infoHit = CreateFrame("Frame", nil, frame)
    infoHit:SetPoint("TOPLEFT", frame.info, "TOPLEFT", 0, 2)
    infoHit:SetPoint("BOTTOMRIGHT", frame.info, "BOTTOMRIGHT", 0, -2)
    infoHit:EnableMouse(true)
    infoHit:SetScript("OnEnter", function(self)
        EtchebestCookMasterTip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        EtchebestCookMasterTip:AddLine("Détail du calcul", AR())
        local N = math.max(1, DB.crafts or 1)
        EtchebestCookMasterTip:AddDoubleLine("Crafts", tostring(N), 0.7, 0.7, 0.7, 1, 1, 1)
        EtchebestCookMasterTip:AddDoubleLine("Commission HV", string.format("%d %%", (DB.ahCut or 5)), 0.7, 0.7, 0.7, 1, 1, 1)
        if DB.minSold > 0 then
            EtchebestCookMasterTip:AddDoubleLine("Filtre ventes/jour", "min. " .. DB.minSold, 0.7, 0.7, 0.7, 1, 1, 1)
        end
        local parts = state.infoParts or {}
        if #parts > 0 then
            EtchebestCookMasterTip:AddLine(" ")
            EtchebestCookMasterTip:AddLine("Postes de travail", AR())
            for _, st in ipairs(parts) do
                EtchebestCookMasterTip:AddDoubleLine(st.name,
                    st.price and (Money(st.price) .. " (" .. st.src .. ")") or "prix introuvable",
                    1, 1, 1, 0.9, 0.9, 0.9)
            end
            EtchebestCookMasterTip:AddLine("Le prix de chaque poste est ajouté une seule fois au coût, quel que soit le nombre de crafts.", 0.6, 0.7, 0.85, true)
        end
        EtchebestCookMasterTip:Show()
    end)
    infoHit:SetScript("OnLeave", function() EtchebestCookMasterTip:Hide() end)

    -- En-têtes
    local head = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    head:SetPoint("TOPLEFT", 21, -176)
    head:SetPoint("TOPRIGHT", -39, -176)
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
            EtchebestCookMasterTip:SetOwner(self, "ANCHOR_TOP")
            EtchebestCookMasterTip:AddLine("Cliquer pour trier (re-clic : sens inverse)", 0.8, 0.8, 0.8)
            EtchebestCookMasterTip:Show()
        end)
        hit:SetScript("OnLeave", function(self) AnimTo(self, 0); EtchebestCookMasterTip:Hide() end)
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
                EtchebestCookMasterTip:SetOwner(self, "ANCHOR_TOP")
                EtchebestCookMasterTip:AddLine("Redimensionner les colonnes", 1, 1, 1)
                EtchebestCookMasterTip:AddLine("Glisser le trait · clic droit : largeur par défaut", 0.7, 0.7, 0.7)
                EtchebestCookMasterTip:Show()
            end)
            h:SetScript("OnLeave", function(self) if not self.drag then AnimTo(self, 0) end; EtchebestCookMasterTip:Hide() end)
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
        card:SetPoint("TOPLEFT", 21, -200)
        card:SetPoint("BOTTOMRIGHT", -39, 47)
        if not Hooks.fx then Skin(card, C.bg, C.bg, "s") end   -- invisible : les cartes sont par ligne
    end
    local sf = CreateFrame("ScrollFrame", nil, frame)
    sf:SetPoint("TOPLEFT", 21, -205)
    sf:SetPoint("BOTTOMRIGHT", -39, 52)
    frame.hint = Label(frame, 10, C.muted, "LEFT")
    frame.hint:SetPoint("BOTTOMLEFT", 21, 13)
    frame.hint:SetText("Clic : ouvrir la recette   ·   Maj + clic : lien de l'objet   ·   Clic droit : liste de courses")
    local content = CreateFrame("Frame", nil, sf)
    content:SetSize((DB.width or 810) - 60, 1)
    sf:SetScript("OnSizeChanged", function(_, w)
        Hooks.LayoutScan()
        content:SetWidth(math.max(1, w))
        if frame.bar then UpdateScrollbar() end
    end)
    sf:SetScrollChild(content)
    frame.scroll, frame.content = sf, content

    local bar = CreateFrame("Slider", nil, frame, "BackdropTemplate")
    bar:SetOrientation("VERTICAL")
    bar:SetPoint("TOPRIGHT", -21, -205)
    bar:SetPoint("BOTTOMRIGHT", ROUND and -18 or -14, ROUND and 16 or 14)
    bar:SetWidth(ROUND and 8 or 4)
    Skin(bar, { 1, 1, 1, 0.04 }, { 0, 0, 0, 0 }, "flat")
    bar:SetThumbTexture(FLAT)
    local thumb = bar:GetThumbTexture()
    if Hooks.fx then bar:SetWidth(5); bar:SetPoint("BOTTOMRIGHT", -21, 52) end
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
        if DB.tab == "journal" and Hooks.Bil.page == "dez" then
            local o = frame.dv.sf
            o:SetVerticalScroll(math.max(0, math.min(math.max(0, frame.dv.content:GetHeight() - o:GetHeight()), o:GetVerticalScroll() - delta * 76)))
            return
        end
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
    frame.listWidgets = { frame.hint, frame.search, frame.dlAuc, frame.dlTSM, frame.profBtn, lines, card or btnTSM, btnTSM, btnAuc, chk, lbl, eb, lbl2, eb2, btnRef, frame.stamp, frame.info, infoHit, head, sf, bar, frame.empty }
    if Hooks.fx then
        local w = frame.listWidgets
        w[#w + 1] = Hooks.FxPanel(frame, 21, -171, -34, 47)
        local foot = frame:CreateTexture(nil, "BACKGROUND", nil, -3)
        foot:SetTexture(FLAT); PaintTex(foot, 1, 1, 1, 0.08); NoSnap(foot)
        foot:SetPoint("BOTTOMLEFT", 1, 34); foot:SetPoint("BOTTOMRIGHT", -1, 34); foot:SetHeight(1)
        w[#w + 1] = foot
    end
    BuildOptions()
    BuildJournal()
    Hooks.BuildDez()
    Hooks.Sell.Build()
    Hooks.Bil.Build()
    ApplyAppearance()
    SetTab(DB.tab)

    frame.aCur, frame.aTarget = 1, 1
    frame.aApply = function(self, t)
        self:SetAlpha(t)
        self:SetScale(math.max(60, math.min(160, tonumber(DB.scale) or 100)) / 100 * (0.95 + 0.05 * t))
    end
    frame:SetScript("OnShow", function(self)
        Hooks.FontCheck(true)
        if Hooks.MiniOff then Hooks.MiniOff() end   -- la grande fenêtre remplace la mini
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
        EtchebestCookMasterTip:SetOwner(self, "ANCHOR_BOTTOM")
        EtchebestCookMasterTip:AddLine("Etchebest CookMaster", AR())
        EtchebestCookMasterTip:AddLine("Ouvrir / fermer l'addon et la liste de courses", 1, 1, 1)
        EtchebestCookMasterTip:Show()
    end)
    b:SetScript("OnLeave", function(self) AnimTo(self, 0); EtchebestCookMasterTip:Hide() end)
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
local ROW_H, HEAD_H = 34, 26
local SHOP_W = 322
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
    Hooks.live = nil   -- Auctionator va relire ces prix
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
    l.icon:SetSize(21, 21); l.icon:SetPoint("LEFT", 5, 0)
    l.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    l.name = Label(l, 13, C.text, "LEFT")
    l.name:SetPoint("TOPLEFT", 34, -3); l.name:SetPoint("RIGHT", l, "RIGHT", -80, 0)
    l.name:SetWordWrap(false)
    l.sub = Label(l, 9, C.muted, "LEFT")
    l.sub:SetPoint("TOPLEFT", 34, -20); l.sub:SetPoint("RIGHT", l, "RIGHT", -4, 0)
    l.sub:SetWordWrap(false)
    l.cost = Label(l, 13, C.text, "RIGHT")
    l.cost:SetPoint("TOPRIGHT", -5, -3)

    l.head = Label(l, 13, C.accent, "LEFT")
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
        EtchebestCookMasterTip:SetOwner(self, "ANCHOR_RIGHT")
        EtchebestCookMasterTip:AddLine("Retirer cette recette de la liste", 1, 1, 1)
        EtchebestCookMasterTip:Show()
    end)
    l.del:SetScript("OnLeave", function(self) AnimTo(self, 0); EtchebestCookMasterTip:Hide() end)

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
        EtchebestCookMasterTip:SetOwner(self, "ANCHOR_LEFT")
        EtchebestCookMasterTip:AddLine(ItemName(self.itemID), 1, 1, 1)
        EtchebestCookMasterTip:AddDoubleLine("Nécessaire", tostring(self.need), 0.7, 0.7, 0.7, 1, 1, 1)
        EtchebestCookMasterTip:AddDoubleLine("Déjà possédé (sacs + banque)", tostring(self.have), 0.7, 0.7, 0.7, 1, 1, 1)
        EtchebestCookMasterTip:AddDoubleLine("Reste à acheter", tostring(self.remaining), 0.7, 0.7, 0.7, 0.4, 1, 0.4)
        EtchebestCookMasterTip:AddLine(" ")
        EtchebestCookMasterTip:AddLine("Clic : chercher " .. self.buyQty .. " dans Auctionator", 0.6, 0.6, 0.66)
        EtchebestCookMasterTip:AddLine("Maj+clic : lier l'objet", 0.6, 0.6, 0.66)
        EtchebestCookMasterTip:Show()
    end)
    l:SetScript("OnLeave", function() EtchebestCookMasterTip:Hide() end)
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
        title:ClearAllPoints(); title:SetPoint("TOPLEFT", 13, -11)
        title:SetText(Hooks.fx and ("Etchebest |cff" .. AccentHex() .. "CookMaster|r") or "Etchebest CookMaster")
        sub:ClearAllPoints(); sub:SetPoint("TOPLEFT", 13, -34)
        sub:SetText("la liste de courses")
    end

    local closeX = FlatButton(f, 20, 18, "×")
    closeX:SetPoint("TOPRIGHT", -8, -9)
    if ROUND then closeX:SetSize(24, 24); closeX:ClearAllPoints(); closeX:SetPoint("TOPRIGHT", -13, -11) end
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
        EtchebestCookMasterTip:SetOwner(self, "ANCHOR_LEFT")
        EtchebestCookMasterTip:AddLine("Fermer la liste de courses", 1, 1, 1)
        EtchebestCookMasterTip:AddLine("Pour la rouvrir : case « Liste de courses » de l'en-tête.", 0.75, 0.75, 0.75, true)
        EtchebestCookMasterTip:Show()
    end)
    closeX:SetScript("OnLeave", function() EtchebestCookMasterTip:Hide() end)
    f:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then DB.showShop = false; Hooks.ShopApply(); if frame and frame.chkShop then frame.chkShop:SetChecked(false) end end
    end)
    local clear = FlatButton(f, 46, 18, "Vider")
    clear:SetPoint("RIGHT", closeX, "LEFT", -5, 0)
    if ROUND then clear:SetHeight(24) end
    SetFontSafe(clear.text, 10)
    clear:SetScript("OnClick", function() wipe(DB.shopping); ShopRefresh() end)

    shop.progress = Label(f, 10, C.text, "LEFT")
    shop.progress:SetPoint("TOPLEFT", 13, -62)
    shop.progress:SetPoint("RIGHT", f, "RIGHT", -13, 0)
    shop.progress:SetWordWrap(false)

    local barBg = f:CreateTexture(nil, "ARTWORK")
    barBg:SetColorTexture(1, 1, 1, 0.07)
    barBg:SetPoint("TOPLEFT", 13, -81); barBg:SetPoint("TOPRIGHT", -13, -81); barBg:SetHeight(3)
    shop.barFill = f:CreateTexture(nil, "OVERLAY")
    shop.barFill:SetColorTexture(AR())
    OnAccent(function()
        mark:SetColorTexture(AR()); shop.barFill:SetColorTexture(AR())
        if Hooks.fx or not ROUND then title:SetText("Etchebest |cff" .. AccentHex() .. "CookMaster|r") end
    end)
    shop.barFill:SetPoint("TOPLEFT", 13, -81); shop.barFill:SetHeight(3)
    shop.barFill:Hide()

    local sf = CreateFrame("ScrollFrame", nil, f)
    sf:SetPoint("TOPLEFT", 8, -92)
    sf:SetPoint("BOTTOMRIGHT", -8, 8)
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
        EtchebestCookMasterTip:SetOwner(self, "ANCHOR_LEFT")
        EtchebestCookMasterTip:AddLine("Etchebest CookMaster", AR())
        EtchebestCookMasterTip:AddLine("Clic gauche : ouvrir / fermer", 1, 1, 1)
        EtchebestCookMasterTip:AddLine("Clic droit : options", 1, 1, 1)
        EtchebestCookMasterTip:AddLine("Glisser : déplacer le bouton", 0.6, 0.6, 0.65)
        EtchebestCookMasterTip:Show()
    end)
    b:SetScript("OnLeave", function(self) AnimTo(self, 0); EtchebestCookMasterTip:Hide() end)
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
            if DB.theme == "systeme" then   -- retour de la 7.40.0 : l'ancien skin et sa couleur
                local o = type(DB.accBy) == "table" and DB.accBy.fojji or {}
                DB.theme, DB.accent, DB.accentPreset = "fojji", o[1], o[2]
            end
            DB.sysV1 = nil
            ApplyTheme(DB.theme)
            if ROUND then Hooks.SetRowH(34, 47) end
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
        if event == "GET_ITEM_INFO_RECEIVED" and Hooks.rareWait[arg1] then   -- fiche arrivée : couleur du nom à jour
            Hooks.rareWait[arg1] = false
            if not state.rareSoon then state.rareSoon = true; C_Timer.After(0.5, function() state.rareSoon = nil; Refresh(); Hooks.TipAgain() end) end
        end
        if event == "GET_ITEM_INFO_RECEIVED" and Hooks.Bil.wait[arg1] then Hooks.Bil.wait[arg1] = nil; Hooks.JournalChanged() end
        if event == "BAG_UPDATE_DELAYED" or state.dePending then Hooks.DezSoon() end
        if event == "BAG_UPDATE_DELAYED" then Hooks.SellSoon() end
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
