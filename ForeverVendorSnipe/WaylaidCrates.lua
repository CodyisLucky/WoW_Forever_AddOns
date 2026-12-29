--[[
    WaylaidCrates.lua
    Builds the "Waylaid Crates" results: for every crate in ns.CRATES (CrateData.lua),
    the cheapest crate on the AH and what each of its fill bundles costs.

    A bundle's cost is what buying its quantity from the cheapest listings would
    cost: 5 bars at 8s and 15 at 10s for a 20-bar bundle. Every fill item stacks, so
    the AH sells it by quantity and part of a listing can be bought. A bundle with
    too few units listed has no cost, only how many units it's short.

    Every crate and fill item is registered with ns.TrackItem at load, so Scanner.lua
    keeps their auctions in its tracked listings (Utils.lua). Scanner.lua calls
    ns.BuildCrateRows when the scan's results are saved. The window works out the
    cheapest bundle and the costs per Merchant's Favor with ns.GetCrateCosts, and
    CraftsmansWrits.lua prices the Forged Delivery Receipt with ns.GetCrateBests.
    This file knows nothing about scans, saving or the window.
]]

local _, ns = ...

-- Every crate stacks to 5, so the window shows it as a bulk item (light-blue name),
-- like other items bought by quantity.
local CRATE_IS_BULK = true

-- ns.CRATES entries by crate item ID, for the turn-in rewards (ns.GetCrateCosts).
-- Built once at load, which also tracks every crate and fill item's auctions.
local cratesByID = {}
for _, crate in ipairs(ns.CRATES) do
    cratesByID[crate.itemID] = crate
    ns.TrackItem(crate.itemID)
    for _, bundle in ipairs(crate.bundles) do
        ns.TrackItem(bundle.itemID)
    end
end

--- Builds one crate's saved row: its cheapest listing and each bundle's cost.
---@param crate table An entry from ns.CRATES
---@param listings table All tracked auctions, from ns.AddTrackedListing
---@return table row See ns.BuildCrateRows
local function buildCrateRow(crate, listings)
    local cheapest = ns.SortListings(listings[crate.itemID])[1]
    local bundles = {}
    for index, bundle in ipairs(crate.bundles) do
        local cost, short = ns.GetFillCost(ns.SortListings(listings[bundle.itemID]), bundle.quantity)
        bundles[index] = {
            itemID = bundle.itemID,
            name = bundle.name,
            quantity = bundle.quantity,
            cost = cost,    -- copper for the whole bundle, nil if short
            short = short,  -- units missing on the AH, 0 if there are enough
        }
    end
    return {
        itemID = crate.itemID,
        name = crate.name,
        level = crate.level,
        quality = crate.quality,
        bulk = CRATE_IS_BULK,
        lowestBuyout = cheapest and cheapest.buyout, -- cheapest crate auction, both nil if
        lowestCount = cheapest and cheapest.count,   --   none are listed
        bundles = bundles,
    }
end

--- Builds a saved row for every crate in ns.CRATES, listed or not, in ns.CRATES order.
--- Called by Scanner.lua when it saves a scan's results.
---@param listings table All tracked auctions, from ns.AddTrackedListing
---@return table rows Array of { itemID, name, level, quality, bulk, lowestBuyout, lowestCount, bundles }
function ns.BuildCrateRows(listings)
    local rows = {}
    for index, crate in ipairs(ns.CRATES) do
        rows[index] = buildCrateRow(crate, listings)
    end
    return rows
end

--- Works out a crate row's crate price, cheapest bundle, and costs per Merchant's Favor.
--- Used by the window for its columns, tooltip and default sort, so they always agree.
--- The Favor and money come from ns.CRATES, not the saved row: they're fixed data, so a
--- corrected value shows without a new scan. Fill cost per Favor is the cheapest
--- bundle's cost / Favor. Total per Favor is (crate price + bundle cost - turn-in money)
--- / Favor, so the money only lowers the total. Values that can't be worked out (no
--- crate listed, no bundle with enough units, crate no longer in ns.CRATES) are nil.
---@param row table A saved crate row
---@return table costs { crateUnit, bestBundle, favor, money, fillPerFavor, totalPerFavor }, each possibly nil
function ns.GetCrateCosts(row)
    local crate = cratesByID[row.itemID]
    local favor, money = crate and crate.favor, crate and crate.money
    local crateUnit = row.lowestBuyout and row.lowestBuyout / row.lowestCount
    local bestBundle
    for _, bundle in ipairs(row.bundles) do
        if bundle.cost and (not bestBundle or bundle.cost < bestBundle.cost) then
            bestBundle = bundle
        end
    end

    local costs = { crateUnit = crateUnit, bestBundle = bestBundle, favor = favor, money = money }
    if favor and bestBundle then
        costs.fillPerFavor = bestBundle.cost / favor
        if crateUnit then
            costs.totalPerFavor = (crateUnit + bestBundle.cost - money) / favor
        end
    end
    return costs
end

--- Finds the cheapest crate listed and the crate with the lowest Total / Favor.
--- Used by CraftsmansWrits.lua to price the Forged Delivery Receipt, which goes on an
--- empty crate of any kind and costs Merchant's Favor. Works from ns.GetCrateCosts, so
--- the numbers match the Waylaid Crates tab. Ties keep the first crate in ns.CRATES order.
---@param rows table Saved crate rows (ns.GetCrateRows)
---@return table|nil cheapest { name, price } of the cheapest crate listed (price per crate), nil if none is
---@return table|nil bestFavor { name, totalPerFavor } of the crate with the lowest Total / Favor, nil if no crate has one
function ns.GetCrateBests(rows)
    local cheapest, bestFavor
    for _, row in ipairs(rows) do
        local costs = ns.GetCrateCosts(row)
        if costs.crateUnit and (not cheapest or costs.crateUnit < cheapest.price) then
            cheapest = { name = row.name, price = costs.crateUnit }
        end
        if costs.totalPerFavor and (not bestFavor or costs.totalPerFavor < bestFavor.totalPerFavor) then
            bestFavor = { name = row.name, totalPerFavor = costs.totalPerFavor }
        end
    end
    return cheapest, bestFavor
end
