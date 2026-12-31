local _, ns = ...

local Print, GetUI, GetColumns = ns.Print, ns.GetUI, ns.GetColumns
local SigAt, IsLocked = ns.SigAt, ns.IsLocked
local BagAPI, GuildAPI = ns.BagAPI, ns.GuildAPI
local ScanBags, ScanGuildTab = ns.ScanBags, ns.ScanGuildTab
local InventoryBagIds, BankBagIds = ns.InventoryBagIds, ns.BankBagIds
local IsBankOpen, IsGuildBankOpen = ns.IsBankOpen, ns.IsGuildBankOpen
local BuildMoves, BuildMerges = ns.BuildMoves, ns.BuildMerges
local SingleWindowLayout, SeparateWindowsLayout = ns.SingleWindowLayout, ns.SeparateWindowsLayout
local PlayerBusy = ns.PlayerBusy
local BuildDeposits, ItemID = ns.BuildDeposits, ns.ItemID
local GBANK_COLUMN_H = ns.GBANK_COLUMN_H
local SOUL_SHARD_ID  = 6265

-- Execution tuning
local TICK    = 0.05       -- seconds between steps
local TIMEOUT = 8          -- seconds to wait for the server before giving up

local function InCombat() return InCombatLockdown() or UnitAffectingCombat("player") end

local frame = CreateFrame("Frame")   -- drives the running job's OnUpdate
local job

-- Progress dialog: a click-through box centered at 2/3 screen height with a
-- title and a progress bar while sorting; when the run ends it shows the final
-- report for a few seconds, then fades out. Skinned to match ElvUI if loaded.
local DIALOG_WIDTH = 300
local DIALOG_HOLD  = 2.5   -- seconds the final report stays up
local DIALOG_FADE  = 0.5
local dialog

local function SkinDialog(d)
    local E = ElvUI and unpack(ElvUI)
    if E and d.SetTemplate and E.media and E.media.normTex then
        d:SetTemplate("Transparent")
        d.bar:CreateBackdrop("Transparent")
        d.bar:SetStatusBarTexture(E.media.normTex)
        if E.RegisterStatusBar then E:RegisterStatusBar(d.bar) end
        for _, fs in ipairs({ d.title, d.barText, d.report }) do
            if fs.FontTemplate then fs:FontTemplate() end
        end
        return
    end
    d:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    d:SetBackdropColor(0, 0, 0, 0.85)
    d.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    local bg = d.bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetTexture(0, 0, 0, 0.5)
end

local function GetDialog()
    if dialog then return dialog end
    local d = CreateFrame("Frame", "ArrangeOMaticProgress", UIParent)
    d:SetWidth(DIALOG_WIDTH)
    d:EnableMouse(false)   -- click-through
    d:Hide()

    d.title = d:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    d.title:SetPoint("TOP", 0, -10)

    d.bar = CreateFrame("StatusBar", nil, d)
    d.bar:SetPoint("TOPLEFT", 12, -30)
    d.bar:SetPoint("TOPRIGHT", -12, -30)
    d.bar:SetHeight(14)
    d.bar:EnableMouse(false)
    d.barText = d.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    d.barText:SetPoint("CENTER")

    d.report = d:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    d.report:SetPoint("TOP", 0, -30)
    d.report:SetJustifyH("CENTER")

    SkinDialog(d)
    d.bar:SetStatusBarColor(0.2, 1, 0.6)

    d:SetScript("OnUpdate", function(self, elapsed)
        if not self.hold then return end
        self.hold = self.hold - elapsed
        if self.hold > 0 then return end
        if self.hold <= -DIALOG_FADE then
            self.hold = nil
            self:SetAlpha(1)
            return self:Hide()
        end
        self:SetAlpha(1 + self.hold / DIALOG_FADE)
    end)
    dialog = d
    return d
end

local function DialogStart(total, title)
    local d = GetDialog()
    d.hold = nil
    d:SetAlpha(1)
    d.title:SetText("Arrange-o-Matic: " .. (title or "Sorting"))
    d.report:Hide()
    d.bar:SetMinMaxValues(0, total)
    d.bar:Show()
    -- Centered horizontally, at 2/3 of the screen height from the bottom
    -- (re-anchored each run in case the UI scale changed).
    d:ClearAllPoints()
    d:SetPoint("CENTER", UIParent, "BOTTOM", 0, UIParent:GetHeight() * 2 / 3)
    d:SetWidth(DIALOG_WIDTH)
    d:SetHeight(54)
    d:Show()
    ns.FollowBags(d, 1)
end

local function DialogProgress(done, total)
    if not dialog then return end
    dialog.bar:SetValue(done)
    dialog.barText:SetText(done .. " / " .. total)
end

local function DialogReport(title, msg)
    local d = GetDialog()
    d.title:SetText("Arrange-o-Matic: " .. title)
    d.bar:Hide()
    d.report:SetText(msg)
    d.report:Show()
    -- One line per fact; grow the box rather than let a long line wrap.
    d:SetWidth(math.max(DIALOG_WIDTH, d.report:GetStringWidth() + 24))
    d:SetHeight(42 + d.report:GetStringHeight())
    d:SetAlpha(1)
    d:Show()
    ns.FollowBags(d, 1)
    d.hold = DIALOG_HOLD
end

-- Chained runs (quick stack, all guild tabs): job.chain holds the steps still to
-- run, plus the mode and check of the pause between them.
local Wait

-- Run the remaining steps: after the run that was just started, else after a
-- pause, which is a job of its own so /aom stop works and nothing else can start.
local function Continue(steps)
    if not (steps and steps[1]) then return end
    if job then
        job.chain = steps
        return
    end
    job = { mode = steps.mode, check = steps.check, chain = steps, waited = 0 }
    frame:SetScript("OnUpdate", Wait)
end

-- Drop the current (waiting) job, run fn, then go on with the chain.
local function RunThen(steps, fn, arg)
    frame:SetScript("OnUpdate", nil)
    job = nil
    fn(arg)
    Continue(steps)
end

-- ElvUI redraws its bags on every BAG_UPDATE, which stutters. Do what its own
-- sort does: stop listening while moving, then redraw once.
local function ElvBags()
    local E = ElvUI and unpack(ElvUI)
    local B = E and E:GetModule("Bags", true)
    if B and B.BagFrames and B.SortingFadeBags and B.RegisterUpdateDelayed then return B end
end

local function FreezeBags()
    local B = ElvBags()
    if not B then return end
    for _, f in pairs(B.BagFrames) do
        f:UnregisterAllEvents()
        if not f.registerUpdate then B:SortingFadeBags(f, true) end
    end
end

local function ThawBags()
    local B = ElvBags()
    if B then B:RegisterUpdateDelayed() end   -- no-op for frames that aren't frozen
end

local function Finish(title, msg)
    ThawBags()
    local nextChain = job and job.chain
    frame:SetScript("OnUpdate", nil)
    job = nil
    if title then DialogReport(title, msg) end
    Continue(nextChain)
end

local function Abort(reason)
    if CursorHasItem() then ClearCursor() end   -- never wipe a spell/macro the player picked up
    if job and job.auto then ns.Retry() end   -- try again once idle
    local done = job and job.moves and job.idx - 1 or 0
    local progress = done > 0 and string.format("\n%d of %d moves were done.", done, #job.moves) or ""
    local what = job and job.mode == "stack" and "Quick stack" or "Sorting"
    Print(what .. " stopped. " .. reason)   -- also keep it in chat
    if job then job.chain = nil end
    Finish("|cffff5555" .. what .. " stopped|r", reason .. progress)
end

-- A move timed out: say in chat which slots and what they hold, then stop.
local function Unconfirmed(m)
    local function slot(v, pre, post)
        local at = job.slots[v]
        local where = job.mode == "gbank" and "guild tab " or "bag "
        return string.format("%s%d slot %d: was [%s]%s, is [%s]%s", where, at.bag, at.slot,
            pre, post and (", want [" .. post .. "]") or "", SigAt(job.api, at),
            IsLocked(job.api, at) and ", locked" or "")
    end
    Print(slot(m.a, m.preA, m.postA))
    if not m.deposit then Print(slot(m.b, m.preB, m.postB)) end
    if CursorHasItem() then Print("The cursor still holds an item.") end
    return Abort("The server did not confirm a move (lag or missing permission). Run it again.")
end

-- Why the run can't go on right now (nil = fine).
local function Guard()
    if UnitIsDeadOrGhost("player") then return "You died." end
    if InCombat() then return "You entered combat." end
    if job.check then return job.check() end
end

-- Half a second between chained steps, so the client catches up with the server.
local CHAIN_PAUSE = 0.5
Wait = function(self, elapsed)
    local problem = Guard()
    if problem then return Abort(problem) end
    job.waited = job.waited + elapsed
    if job.waited < CHAIN_PAUSE then return end
    return RunThen(job.chain, table.remove(job.chain, 1))
end

-- A quick stack deposit is a right-click on the bag item: the server picks the
-- slot (and merges stacks), so only the bag side is planned and checked.
-- UseContainerItem would use or equip the item with no bank open; Guard(), run
-- right before every issue, is what prevents that.
-- Are the slots as the plan expects before a move?
local function AsPlanned(api, m, A, B)
    local atA = SigAt(api, A)
    if not m.deposit then return atA == m.preA and SigAt(api, B) == m.preB end
    if ItemID(atA) ~= ItemID(m.preA) then return false end   -- never use another item
    m.preA = atA   -- what Arrived compares against
    return true
end

local function Issue(api, m, A, B)
    if m.deposit then return UseContainerItem(A.bag, A.slot) end
    api.pickup(A)
    api.pickup(B)
end

local function Arrived(api, m, A, B)
    if m.deposit then return SigAt(api, A) ~= m.preA end
    return SigAt(api, A) == m.postA and SigAt(api, B) == m.postB
end

local function Step(self, elapsed)
    job.acc = job.acc + elapsed
    if job.acc < TICK then return end
    local dt = job.acc
    job.acc = 0

    local api = job.api
    local problem = Guard()
    if problem then return Abort(problem) end

    local m = job.moves[job.idx]
    if not m then
        if job.next then return job.next() end   -- quick stack: on to the next tab
        return Finish(job.title, job.report)
    end
    local A, B = job.slots[m.a], job.slots[m.b]

    if job.phase == "issue" then
        -- The player grabbed a spell/macro/item: picking up a bag item would
        -- replace it, so stop and leave the cursor alone (Abort only clears items).
        if GetCursorInfo() then return Abort("You picked something up with the mouse.") end
        if IsLocked(api, A) or IsLocked(api, B) then
            job.waited = job.waited + dt
            if job.waited > TIMEOUT then return Abort("An item stayed locked for too long. The server may be lagging.") end
            return
        end
        if not AsPlanned(api, m, A, B) then
            return Abort("Your items changed while sorting (something was looted, used or moved). Run it again.")
        end
        Issue(api, m, A, B)
        job.phase, job.waited, job.dropped = "settle", 0, false
    else
        job.waited = job.waited + dt
        if job.waited > TIMEOUT then
            return Unconfirmed(m)
        end

        if CursorHasItem() then
            -- Safety net: if the displaced item ended up on the cursor, put it back.
            if not job.dropped then
                api.pickup(A)
                job.dropped = true
            end
            return
        end
        if IsLocked(api, A) or IsLocked(api, B) then return end
        -- The client can lag behind the server (the guild bank especially), so a
        -- mismatch here just means "not updated yet": keep polling until TIMEOUT.
        if not Arrived(api, m, A, B) then return end
        job.idx, job.phase, job.waited = job.idx + 1, "issue", 0
        DialogProgress(job.idx - 1, #job.moves)
    end
end

-- Bags and bank: no per-step throttle, and moves that touch disjoint slots are
-- issued together (several in flight at once). A move only starts when neither
-- of its slots is part of an unfinished earlier move, so the result is the same
-- as running them one by one. The swap's third click (dropping the displaced
-- item back) is done in the same frame. Only PER_FRAME moves start in one frame:
-- each one makes the bag UI redraw, and a burst of them is a lag spike.
local MAX_FLIGHT, LOOKAHEAD, PER_FRAME = 10, 24, 1

local function StepFast(self, elapsed)
    local problem = Guard()
    if problem then return Abort(problem) end
    if GetCursorInfo() then return Abort("You picked something up with the mouse.") end

    local api, slots, moves = job.api, job.slots, job.moves
    local now = GetTime()

    -- Retire finished moves.
    local flight, busy, i = job.flight, job.busy, 1
    while i <= #flight do
        local f = flight[i]
        local m = moves[f.n]
        local A, B = slots[m.a], slots[m.b]
        if not IsLocked(api, A) and not IsLocked(api, B)
           and Arrived(api, m, A, B) then
            busy[m.a], busy[m.b] = nil, nil
            table.remove(flight, i)
            job.done = job.done + 1
            job.idx = job.done + 1
            DialogProgress(job.done, #moves)
        else
            if now - f.t > TIMEOUT then
                return Unconfirmed(m)
            end
            i = i + 1
        end
    end

    if job.done >= #moves then return Finish(job.title, job.report) end

    -- Issue every move that is independent of what is still in flight.
    local pending, held, seen, issued = job.pending, job.held, 0, 0
    for key in pairs(held) do held[key] = nil end   -- reused every frame, not reallocated
    local k = 1
    while k <= #pending and #flight < MAX_FLIGHT and seen < LOOKAHEAD and issued < PER_FRAME do
        local n = pending[k]
        local m = moves[n]
        seen = seen + 1
        if busy[m.a] or busy[m.b] or held[m.a] or held[m.b] then
            held[m.a], held[m.b] = true, true
            k = k + 1
        else
            local A, B = slots[m.a], slots[m.b]
            if IsLocked(api, A) or IsLocked(api, B) then
                held[m.a], held[m.b] = true, true
                k = k + 1
            else
                if not AsPlanned(api, m, A, B) then
                    return Abort("Your items changed while sorting (something was looted, used or moved). Run it again.")
                end
                Issue(api, m, A, B)
                if CursorHasItem() then api.pickup(A) end   -- put the displaced item back
                busy[m.a], busy[m.b] = true, true
                flight[#flight + 1] = { n = n, t = now }
                table.remove(pending, k)
                issued = issued + 1
            end
        end
    end
end

-- Hand the planned job to StepFast (bags, bank) or Step (guild bank).
local function Run(slow)
    job.idx, job.phase, job.acc, job.waited = 1, "issue", 0, 0
    if not slow then
        job.done, job.flight, job.busy, job.pending, job.held = 0, {}, {}, {}, {}
        for n = 1, #job.moves do job.pending[n] = n end
    end
    DialogStart(#job.moves, job.running)
    DialogProgress(0, #job.moves)
    if not slow then FreezeBags() end
    frame:SetScript("OnUpdate", slow and Step or StepFast)
end

-- Quick stack: move bag items into the open bank or guild bank, but only those
-- it already holds (favorites only if the setting says so). Bag
-- and guild bank slots (s.guild) mix in one run, and the links are cut down to
-- the item id, as the two APIs may word them differently.
local function ApiFor(s) return s.guild and GuildAPI or BagAPI end
local StackAPI = {
    link   = function(s) local link = ApiFor(s).link(s); return link and link:match("item:%d+") end,
    info   = function(s) return ApiFor(s).info(s) end,
    pickup = function(s) ApiFor(s).pickup(s) end,
}

-- The guild bank refuses these, and a soulbound copy can share its id with one
-- that is stored there, so the tooltip has to tell them apart.
local scanTip
local function IsBound(s)
    scanTip = scanTip or CreateFrame("GameTooltip", "ArrangeOMaticScanTip", nil, "GameTooltipTemplate")
    scanTip:SetOwner(UIParent, "ANCHOR_NONE")
    scanTip:ClearLines()
    scanTip:SetBagItem(s.bag, s.slot)
    for i = 2, math.min(6, scanTip:NumLines()) do
        local text = _G["ArrangeOMaticScanTipTextLeft" .. i]:GetText()
        if text and (text == ITEM_SOULBOUND or text == ITEM_BIND_QUEST or text == ITEM_CONJURED
                     or text == ITEM_ACCOUNTBOUND or text == ITEM_BIND_TO_ACCOUNT) then
            return true
        end
    end
    return false
end

-- Fill job.slots and job.moves with the deposits into one scanned target.
local function PlanDeposits(targetSlots, target, guild)
    -- shortcut: specialised bags on either side are skipped (ScanBags), so their
    -- contents don't count; include them if bag-family checks are ever added.
    local slots, items = ScanBags(InventoryBagIds())
    local n = #slots
    local keep = not ArrangeOMaticDB.stackFavs and ArrangeOMaticCharDB.favs   -- ids to keep in the bags
    local function skip(i, it)
        return (keep and keep[it.id]) or (guild and IsBound(slots[i]))
    end
    local moves, rest = BuildDeposits(items, n, target, #targetSlots, skip)
    for i = 1, #targetSlots do slots[n + i] = targetSlots[i] end
    for i, left in pairs(rest) do job.noRoom[i] = left > 0 or nil end
    for i = 1, #moves do job.stacked[moves[i].a] = true end
    job.slots, job.moves = slots, moves
end

local function StackReport()
    local stacked, noRoom = 0, 0
    for _ in pairs(job.stacked) do stacked = stacked + 1 end
    for _ in pairs(job.noRoom) do noRoom = noRoom + 1 end
    local msg = stacked == 0 and "Nothing to deposit." or string.format("Stacks deposited: %d.", stacked)
    if noRoom > 0 then msg = msg .. string.format("\n|cffffd100Stacks that did not fit: %d.|r", noRoom) end
    return msg
end

local function ShowTab(tab)
    SetCurrentGuildBankTab(tab)
    if GuildBankFrame_UpdateTabs then GuildBankFrame_UpdateTabs() end
    QueryGuildBankTab(tab)
end

local NextTab

-- A tab can only be read after the server has sent it: wait for the update
-- event and then for half a second without another one.
local TAB_QUIET = 0.5
local function LoadTab(self, elapsed)
    local problem = Guard()
    if problem then return Abort(problem) end
    job.waited = job.waited + elapsed
    if job.waited <= TIMEOUT then
        if not job.changed or GetTime() - job.changed < TAB_QUIET then return end
    elseif not job.changed then
        return Abort("The server did not send the guild bank tab. Run it again.")
    end

    return job.loaded()
end

local function WaitForTab(tab)
    job.tab, job.changed, job.waited = tab, nil, 0
    job.moves = nil   -- nothing planned yet
    ShowTab(tab)
    DialogStart(1, "Checking tab " .. tab)
    DialogProgress(0, 1)
    frame:SetScript("OnUpdate", LoadTab)
end

-- Checks of a run at the (guild) bank; job.tab is the tab it works on, if any.
local function GuildCheck()
    if not IsGuildBankOpen() then return "You closed the guild bank." end
    if job.tab and GetCurrentGuildBankTab() ~= job.tab then return "You switched guild bank tab." end
end

local function BankCheck()
    if not IsBankOpen() then return "You closed the bank." end
end

local function ArrangeLoaded()
    return RunThen(job.chain, ns.Start, "gbank")
end

-- Chain step: show a guild bank tab, then arrange it like /aom gbank.
local function ArrangeTab(tab)
    return function()
        job = { mode = "gbank", check = GuildCheck, loaded = ArrangeLoaded }
        WaitForTab(tab)
    end
end

-- Arrange the tab that just took deposits, then resume the quick stack.
local function ArrangeThenNext()
    local stack, tab = job, job.tab
    job = nil
    Continue({ mode = "stack", check = GuildCheck, ArrangeTab(tab), function() job = stack; NextTab() end })
end

local function DepositTab()
    local targetSlots, target = ScanGuildTab(job.tab)
    for i = 1, #targetSlots do
        targetSlots[i].guild = true
        -- Occupied but the link isn't known yet: not an empty slot.
        if not target[i] and GetGuildBankItemInfo(job.tab, i) then target[i] = false end
    end
    PlanDeposits(targetSlots, target, true)
    if #job.moves == 0 then return NextTab() end
    local what = ArrangeOMaticDB.stackArrange
    job.next = (what == "bank" or what == "both") and ArrangeThenNext or NextTab
    Run(true)
end

-- The steps that follow a quick stack, per /aom stackarrange (nil = none).
-- firstTab: the guild bank tab to return to (nil for the character bank). Guild
-- tabs are not arranged here but each right after its deposits.
local function ArrangeChain(check, summary, firstTab)
    local what = ArrangeOMaticDB.stackArrange
    if what == "none" or not next(job.stacked) then return end
    local steps = { mode = "stack", check = check }
    if not firstTab and (what == "bank" or what == "both") then
        steps[#steps + 1] = function() ns.Start("bank") end
    end
    if what == "bags" or what == "both" then steps[#steps + 1] = function() ns.Start("bags") end end
    steps[#steps + 1] = function()
        if firstTab then ShowTab(firstTab) end
        DialogReport("Quick stack done", summary)
    end
    return steps
end

NextTab = function()
    job.tabIndex = job.tabIndex + 1
    local tab = job.tabs[job.tabIndex]
    if not tab then
        local msg = StackReport()
        job.chain = ArrangeChain(GuildCheck, msg, job.firstTab)
        if not job.chain then ShowTab(job.firstTab) end
        return Finish(job.title, msg)
    end
    WaitForTab(tab)
end

frame:RegisterEvent("GUILDBANKBAGSLOTS_CHANGED")
frame:SetScript("OnEvent", function()
    if job then job.changed = GetTime() end
end)

-- The guild bank tabs we may move items on.
local function MovableTabs()
    local tabs = {}
    for tab = 1, GetNumGuildBankTabs() do
        local _, _, isViewable, canDeposit = GetGuildBankTabInfo(tab)
        if isViewable and canDeposit then tabs[#tabs + 1] = tab end
    end
    return tabs
end

-- Arrange every guild bank tab we may move items on, one after the other.
local function StartGuildAll()
    if not IsGuildBankOpen() then return Print("Open your guild bank first.") end
    local first = GetCurrentGuildBankTab()
    local steps = MovableTabs()
    local n = #steps
    if n == 0 then return Print("You can't move items on any guild bank tab.") end
    for i = 1, n do steps[i] = ArrangeTab(steps[i]) end
    steps.mode, steps.check = "gbank", GuildCheck
    steps[n + 1] = function()
        ShowTab(first)
        DialogReport("Guild bank sorted", string.format("Tabs checked: %d.", n))
    end
    Continue(steps)
end

local function StartStack()
    local guild = IsGuildBankOpen()
    if not guild and not IsBankOpen() then return Print("Open your bank or guild bank first.") end
    local new = { mode = "stack", api = StackAPI, title = "Quick stack done", running = "Quick stacking",
                  stacked = {}, noRoom = {}, loaded = DepositTab }

    if guild then
        local tabs = MovableTabs()
        if #tabs == 0 then return Print("You can't deposit into any guild bank tab.") end
        new.tabs, new.tabIndex, new.firstTab, new.next = tabs, 0, GetCurrentGuildBankTab(), NextTab
        new.check = GuildCheck
        job = new
        return NextTab()
    end

    new.check = BankCheck
    job = new
    local targetSlots, target = ScanBags(BankBagIds())
    PlanDeposits(targetSlots, target)
    if #job.moves == 0 then
        local msg = StackReport()
        job = nil
        return Print((msg:gsub("\n", " ")))
    end
    job.report = StackReport()
    job.chain = ArrangeChain(job.check, job.report)
    Run()
end

-- mode: "bags" (default), "bank", "gbank", "gbankall" or "stack" (quick stack)
-- auto: started by auto mode - stop if the player gets busy, and say nothing
-- if there is nothing to do (the bags change all the time).
local function Start(mode, auto)
    if job then return Print("Already running (/aom stop to cancel).") end
    if UnitIsDeadOrGhost("player") then return Print("You can't move items while dead.") end
    if InCombat() then return Print("You can't sort items in combat.") end
    if GetCursorInfo() then return Print("Empty your cursor first.") end
    if mode == "stack" then return StartStack() end
    if mode == "gbankall" then return StartGuildAll() end

    local api, slots, items, groups, soulFree, layout, pin, check, label, shape, tab
    local separate = (GetUI() == "default")
    if mode == "bank" then
        if not IsBankOpen() then return Print("Open your bank first.") end
        api, label = BagAPI, "bank"
        slots, items, groups, soulFree = ScanBags(BankBagIds())
        check = BankCheck
    elseif mode == "gbank" then
        if not IsGuildBankOpen() then return Print("Open your guild bank first.") end
        tab = GetCurrentGuildBankTab()
        if not tab or tab < 1 then return Print("Select a guild bank tab first.") end
        local name, _, isViewable, canDeposit = GetGuildBankTabInfo(tab)
        if not isViewable then return Print("You can't view this tab.") end
        if not canDeposit then Print("Warning: you may lack deposit rights on this tab; moves can fail.") end
        api, label = GuildAPI, "guild bank tab " .. tab .. (name and (" (" .. name .. ")") or "")
        slots, items = ScanGuildTab(tab)
        separate = false   -- the guild bank is one Blizzard window either way
        layout = SingleWindowLayout(#slots, GBANK_COLUMN_H)
        shape = GBANK_COLUMN_H .. " columns"
        check = GuildCheck
    else
        api, label, pin = BagAPI, "bags", true
        slots, items, groups, soulFree = ScanBags(InventoryBagIds())
    end

    local S = #slots
    if S == 0 then return Print("No usable slots found.") end
    if next(items) == nil then return Print("Nothing to arrange.") end
    if auto then
        -- Item info not cached yet (e.g. right after login): grouping would be
        -- wrong, so wait for the next idle check instead.
        for v = 1, S do
            if items[v] and not items[v].stack then ns.Retry(); return end
        end
        check = function() return PlayerBusy(true) end
    end

    if not layout then   -- bags and bank
        if separate then
            layout = SeparateWindowsLayout(groups, true)
            shape = #layout .. " bag windows"
        else
            local N = math.min(GetColumns(), math.max(S, 1))
            layout = SingleWindowLayout(S, N)
            shape = N .. " columns"
        end
    end

    -- Soul Shards go into free soul bag slots first. Those slots are appended
    -- after slot S so the executor can address them; planning only sees 1..S.
    local soulMoves = {}
    for v = 1, S do
        if not soulFree or #soulFree == 0 then break end
        local it = items[v]
        if it and it.id == SOUL_SHARD_ID then
            slots[#slots + 1] = table.remove(soulFree, 1)
            soulMoves[#soulMoves + 1] = { a = v, b = #slots,
                preA = it.sig, preB = "", postA = "", postB = it.sig }
            items[v] = nil
        end
    end

    -- Pack first (combine partial stacks), then arrange what is left.
    local merges = {}
    if ArrangeOMaticDB.pack ~= false then
        merges = BuildMerges(items, S)
    end

    local sinkTrash = pin and ArrangeOMaticDB.trash ~= false
    local favs = ArrangeOMaticCharDB.favs
    if not next(favs) then favs = nil end
    local moves, nClusters, stats = BuildMoves(S, items, layout, pin, sinkTrash, favs)
    local nMerges, nSoul = #merges, #soulMoves
    for i = 1, #merges do soulMoves[#soulMoves + 1] = merges[i] end
    for i = 1, #moves do soulMoves[#soulMoves + 1] = moves[i] end
    moves = soulMoves
    if auto and #moves == 0 then return end
    local split = stats.pure + stats.flood
    local note = split > 0
        and string.format("\n|cffffd100%d groups could not stay in one block:\nnot enough free room.|r", split) or ""
    if #moves == 0 then return Print(label .. " already arranged." .. note:gsub("\n", " ")) end

    local title = (mode == "gbank" and ("Guild bank tab " .. tab)
                   or mode == "bank" and "Bank" or "Bags") .. " sorted"
    local report = string.format("Done in %d moves.", #moves)
    if nMerges > 0 then report = report .. string.format("\n%d partial stacks combined.", nMerges) end
    if nSoul > 0 then report = report .. string.format("\n%d soul shards moved to soul bags.", nSoul) end
    report = report .. note
    job = { mode = mode, api = api, slots = slots, moves = moves, check = check, tab = tab, auto = auto,
            title = title, report = report }
    Run(mode == "gbank")
end

function ns.GetJob() return job end
ns.Start, ns.Abort = Start, Abort
