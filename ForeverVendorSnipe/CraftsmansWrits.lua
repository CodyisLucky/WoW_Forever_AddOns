--[[
    CraftsmansWrits.lua
    Builds the "Craftsman's Writs" results: for every writ in ns.WRITS (WritData.lua),
    the cheapest writ on the AH and what its delivery item costs, plus one row for
    the Forged Delivery Receipt (ns.FORGED_RECEIPT).

    A writ's price is the cheapest writ plus the cheapest units of the item it asks
    for (ns.GetFillCost, the same walk over the cheapest listings as a crate bundle),
    minus a low estimate of the coin pouch it pays (see WritData.lua). So it's a net
    price, and negative when the pouch should pay back more than everything costs.
    Price per reputation divides that by the writ's reputation.

    Each writ can be turned in once per character. ns.IsWritCompleted asks the game
    whether this character has, so nothing about it is saved.

    The receipt isn't sold on the AH. Its price is worked out from the Waylaid Crates
    results when the window draws: the cheapest empty crate, plus the receipt's
    Merchant's Favor valued at the lowest Total / Favor on the crates tab.

    Every writ and delivery item is registered with ns.TrackItem at load, so
    Scanner.lua keeps their auctions in its tracked listings (Utils.lua). Scanner.lua
    calls ns.BuildWritRows when the scan's results are saved. The window reads
    ns.GetWritCosts, ns.GetWritPlace and ns.IsWritCompleted. This file knows nothing about scans, saving
    or the window.
]]

local _, ns = ...

-- Writs don't stack (Wowhead shows no Max Stack), so each is bought one listing at
-- a time and keeps its quality color.
local WRIT_IS_BULK = false
local WRIT_QUALITY = Enum.ItemQuality.Rare

-- ns.WRITS entries by writ item ID, for the quest, reputation, pouch and hand-in place.
-- Built once at load, which also tracks every writ and delivery item's auctions.
local writsByID = {}
for _, writ in ipairs(ns.WRITS) do
    writsByID[writ.itemID] = writ
    ns.TrackItem(writ.itemID)
    ns.TrackItem(writ.deliver.itemID)
end

--- Builds one writ's saved row: its cheapest listing and the delivery item's cost.
---@param writ table An entry from ns.WRITS
---@param listings table All tracked auctions, from ns.AddTrackedListing
---@return table row See ns.BuildWritRows
local function buildWritRow(writ, listings)
    local cheapest = ns.SortListings(listings[writ.itemID])[1]
    local deliver = writ.deliver
    local cost, short = ns.GetFillCost(ns.SortListings(listings[deliver.itemID]), deliver.quantity)
    return {
        itemID = writ.itemID,
        name = writ.name,
        quality = WRIT_QUALITY,
        bulk = WRIT_IS_BULK,
        lowestBuyout = cheapest and cheapest.buyout, -- cheapest writ auction, both nil if
        lowestCount = cheapest and cheapest.count,   --   none are listed
        deliver = {
            itemID = deliver.itemID,
            name = deliver.name,
            quantity = deliver.quantity,
            cost = cost,    -- copper for all `quantity` units, nil if short
            short = short,  -- units missing on the AH, 0 if there are enough
        },
    }
end

--- Builds the Forged Delivery Receipt's saved row. It has no auctions of its own (the
--- receipt is bought with Favor), so the row only names it and is flagged `receipt`;
--- ns.GetWritCosts prices it from the crate rows when the window draws.
---@return table row { itemID, name, quality, bulk, receipt }
local function buildReceiptRow()
    local receipt = ns.FORGED_RECEIPT
    return {
        itemID = receipt.itemID,
        name = receipt.name,
        quality = receipt.quality,
        bulk = false, -- not bought on the AH, so never shown as bulk
        receipt = true,
    }
end

--- Builds a saved row for every writ in ns.WRITS, listed or not, in ns.WRITS order,
--- then the Forged Delivery Receipt's row last. Called by Scanner.lua when it saves a
--- scan's results.
---@param listings table All tracked auctions, from ns.AddTrackedListing
---@return table rows Array of writ rows { itemID, name, quality, bulk, lowestBuyout, lowestCount, deliver }, then the receipt row
function ns.BuildWritRows(listings)
    local rows = {}
    for index, writ in ipairs(ns.WRITS) do
        rows[index] = buildWritRow(writ, listings)
    end
    rows[#rows + 1] = buildReceiptRow()
    return rows
end

--- Works out the Forged Delivery Receipt's price from the crate results.
--- Price = cheapest empty crate + receipt Favor x the lowest Total / Favor on the crates
--- tab (ns.GetCrateBests). Both parts are returned for the tooltip; price and
--- pricePerRep are nil when either part is missing.
---@param crateRows table Saved crate rows (ns.GetCrateRows)
---@return table costs { reputation, favor, emptyCrate, favorCrate, favorCost, price, pricePerRep }
local function getReceiptCosts(crateRows)
    local receipt = ns.FORGED_RECEIPT
    local emptyCrate, favorCrate = ns.GetCrateBests(crateRows)
    local costs = {
        reputation = receipt.reputation,
        favor = receipt.favor,
        emptyCrate = emptyCrate,  -- { name, price } or nil
        favorCrate = favorCrate,  -- { name, totalPerFavor } or nil
    }
    if favorCrate then
        costs.favorCost = receipt.favor * favorCrate.totalPerFavor
        if emptyCrate then
            costs.price = emptyCrate.price + costs.favorCost
            costs.pricePerRep = costs.price / receipt.reputation
        end
    end
    return costs
end

--- Works out a row's reputation, price and price per reputation for the window's
--- columns, tooltip and default sort, so they always agree. For a writ, price = cheapest
--- writ + delivery cost - estimated coin pouch, which can be negative; reputation and
--- pouch come from ns.WRITS, not the saved row, so a corrected value shows without a new
--- scan. Values that can't be worked out (writ not listed, delivery item short, writ no
--- longer in ns.WRITS) are nil. The receipt row is priced by getReceiptCosts instead.
---@param row table A saved writ row (or the receipt row)
---@param crateRows table Saved crate rows (ns.GetCrateRows), only read for the receipt row
---@return table costs Writ: { reputation, pouch, writUnit, deliver, price, pricePerRep }. Receipt: see getReceiptCosts
function ns.GetWritCosts(row, crateRows)
    if row.receipt then
        return getReceiptCosts(crateRows)
    end
    local writ = writsByID[row.itemID]
    local reputation = writ and writ.tier.reputation
    local writUnit = row.lowestBuyout and row.lowestBuyout / row.lowestCount
    local costs = {
        reputation = reputation,
        pouch = writ and writ.tier.pouch,
        writUnit = writUnit,
        deliver = row.deliver,
    }
    if reputation and writUnit and row.deliver.cost then
        costs.price = writUnit + row.deliver.cost - costs.pouch
        costs.pricePerRep = costs.price / reputation
    end
    return costs
end

--- Returns whether this character has already turned in a row's writ. Each writ is a
--- one-time quest per character, so this asks the game for the writ's quest
--- (C_QuestLog.IsQuestFlaggedCompleted). The Forged Delivery Receipt can be used any
--- number of times, so its row is never completed, and neither is a saved row whose
--- writ is no longer in ns.WRITS.
---@param row table A saved writ row (or the receipt row)
---@return boolean completed
function ns.IsWritCompleted(row)
    local writ = writsByID[row.itemID]
    return writ ~= nil and C_QuestLog.IsQuestFlaggedCompleted(writ.questID)
end

--- Returns where a row is turned in. Writs use their hand-in NPC and zone from
--- ns.WRITS (nil if the writ is no longer in it). The receipt row has no single
--- NPC name in the data, so its npc is nil and the window labels it; its zone is the
--- player's faction camp (UnitFactionGroup), and the scribe who sells it is returned
--- for the tooltip.
---@param row table A saved writ row (or the receipt row)
---@return string|nil npc Hand-in NPC
---@return string|nil zone Hand-in zone
---@return string|nil scribe Receipt row only: the NPC who sells the receipt
function ns.GetWritPlace(row)
    if row.receipt then
        local receipt = ns.FORGED_RECEIPT
        local faction = UnitFactionGroup("player")
        return nil, receipt.zone[faction], receipt.scribe[faction]
    end
    local writ = writsByID[row.itemID]
    if not writ then
        return nil, nil
    end
    return writ.npc, writ.zone
end
