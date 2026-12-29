--[[
    Utils.lua
    Small helpers used by more than one file. Loaded before the core file, so
    it must not depend on anything except ns.

    Also holds the tracked-listing store shared by the tabs that price a fixed list
    of items (Waylaid Crates, Craftsman's Writs): each tab registers its item IDs
    with ns.TrackItem at load, Scanner.lua offers every auction to
    ns.AddTrackedListing, and each tab prices its items from the kept auctions with
    ns.SortListings and ns.GetFillCost.
]]

local _, ns = ...

local SECONDS_PER_MINUTE = 60
-- Values per auction in listings[itemID] (ns.AddTrackedListing): count, buyout.
local LISTING_STRIDE = 2

-- Item IDs whose auctions are kept during a scan, set by ns.TrackItem at load.
local trackedItems = {}

--- Formats a number of seconds as a countdown, e.g. 754 -> "12:34".
--- Rounds down to whole seconds. Used for the scan cooldown in chat (Scanner.lua)
--- and on the Scan button (ResultsWindow.lua).
---@param seconds number Time left, in seconds (0 or more)
---@return string countdown Minutes and zero-padded seconds, "m:ss"
function ns.FormatCountdown(seconds)
    seconds = math.floor(seconds)
    return ("%d:%02d"):format(math.floor(seconds / SECONDS_PER_MINUTE), seconds % SECONDS_PER_MINUTE)
end

--- Compares the unit prices of two auctions exactly, without dividing.
--- Cross-multiplies: (buyoutA / countA) - (buyoutB / countB) has the same sign as
--- buyoutA * countB - buyoutB * countA, because counts are positive. Stacks priced in
--- fractions of a copper per unit (7 for 1s) therefore compare exactly. Used once per
--- auction by BelowVendor.lua and Undercuts.lua, so both cache it as a local, and by
--- ns.SortListings below.
---@param buyoutA number Buyout of auction A, in copper
---@param countA number Units in auction A (more than 0)
---@param buyoutB number Buyout of auction B, in copper
---@param countB number Units in auction B (more than 0)
---@return number sign Negative if A is cheaper per unit, 0 if equal, positive if dearer
function ns.CompareUnitPrice(buyoutA, countA, buyoutB, countB)
    return buyoutA * countB - buyoutB * countA
end

--- Marks an item whose auctions are kept during a scan (see ns.AddTrackedListing).
--- Called at load by WaylaidCrates.lua (crates and fill items) and CraftsmansWrits.lua
--- (writs and delivery items), before any scan. Tracking an item twice is harmless:
--- Unstable Trigger fills a crate and is asked for by a writ, and both tabs read the
--- same kept auctions.
---@param itemID number
function ns.TrackItem(itemID)
    trackedItems[itemID] = true
end

--- Keeps one auction if its item is tracked (ns.TrackItem), and ignores everything else.
--- Auctions are stored flat, LISTING_STRIDE values each, so no table is built per
--- auction. Scanner.lua calls this for every auction with a buyout, before the item
--- cache is checked: only the item ID is needed, so these auctions are never held for
--- item data. Moved from WaylaidCrates.lua (ns.AddCrateListing) in 0.7.0.
---@param listings table Auctions being kept, listings[itemID] = { count, buyout, ... } (modified in place)
---@param itemID number
---@param count number Units in the auction (more than 0)
---@param buyout number Buyout for the whole auction, in copper (more than 0)
function ns.AddTrackedListing(listings, itemID, count, buyout)
    if not trackedItems[itemID] then
        return
    end
    local kept = listings[itemID]
    if not kept then
        kept = {}
        listings[itemID] = kept
    end
    kept[#kept + 1] = count
    kept[#kept + 1] = buyout
end

--- table.sort comparator: whether listing a is cheaper per unit than listing b.
---@return boolean
local function isCheaper(a, b)
    return ns.CompareUnitPrice(a.buyout, a.count, b.buyout, b.count) < 0
end

--- Turns an item's flat auction list into { count, buyout } listings, cheapest per unit first.
--- Runs once per priced item when results are saved, not per auction.
---@param flat table|nil The item's auctions from ns.AddTrackedListing, nil if none were listed
---@return table listings Sorted, empty if none were listed
function ns.SortListings(flat)
    local listings = {}
    if flat then
        for i = 1, #flat, LISTING_STRIDE do
            listings[#listings + 1] = { count = flat[i], buyout = flat[i + 1] }
        end
        table.sort(listings, isCheaper)
    end
    return listings
end

--- Works out what buying `quantity` units from the cheapest listings costs.
--- Walks the listings cheapest first, taking whole listings and then part of the last
--- one at its unit price (stackable items are sold by quantity; for items that don't
--- stack every listing is 1 unit, so nothing is split). The cost can have a fraction
--- of a copper; the window rounds it.
---@param listings table From ns.SortListings
---@param quantity number Units needed
---@return number|nil cost Copper, nil if fewer than `quantity` units are listed
---@return number short Units missing, 0 when there are enough
function ns.GetFillCost(listings, quantity)
    local remaining, cost = quantity, 0
    for _, listing in ipairs(listings) do
        local take = math.min(listing.count, remaining)
        cost = cost + listing.buyout * take / listing.count
        remaining = remaining - take
        if remaining == 0 then
            return cost, 0
        end
    end
    return nil, remaining
end
