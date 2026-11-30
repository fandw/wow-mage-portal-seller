-- Records completed trades with group members as tips in the session.
-- WoW glue, so it carries no offline tests -- the arithmetic lives in
-- Session.RecordTrade, which has them. Verified in the live client
-- (2026-11-30): both trade amounts read 0 from TRADE_CLOSED on and the
-- partner is nil after close, so both are captured while the trade is open;
-- a completed trade ends with UI_INFO_MESSAGE carrying ERR_TRADE_COMPLETE,
-- a cancelled one with "Trade canceled.".
local _, MagePortalSeller = ...
local Session = MagePortalSeller.Session

-- GUID of the player in the open trade, from TRADE_SHOW. UnitName("NPC")
-- is not used: on Forever its first return is only the first name, and
-- first names repeat.
local tradePartnerGuid = nil
-- Latest copper each side has put in. Any change to the money clears both
-- accepts, so the last capture before completion is the final amount.
local partnerOfferedCopper = 0
local sellerOfferedCopper = 0

-- True when this GUID is a member of the seller's current group.
local function IsGroupMember(guid)
    for _, member in ipairs(MagePortalSeller.GatherRoster()) do
        if member.guid == guid then return true end
    end
    return false
end

local function ForgetTrade()
    tradePartnerGuid = nil
    partnerOfferedCopper = 0
    sellerOfferedCopper = 0
end

local tradeFrame = CreateFrame("Frame")
tradeFrame:RegisterEvent("TRADE_SHOW")
tradeFrame:RegisterEvent("TRADE_MONEY_CHANGED")
tradeFrame:RegisterEvent("TRADE_ACCEPT_UPDATE")
tradeFrame:RegisterEvent("UI_INFO_MESSAGE")
tradeFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "TRADE_SHOW" then
        ForgetTrade()
        tradePartnerGuid = UnitGUID("NPC")
    elseif event == "TRADE_MONEY_CHANGED" or event == "TRADE_ACCEPT_UPDATE" then
        -- No event fires for the seller's own money (seen in game), but
        -- TRADE_ACCEPT_UPDATE carries it.
        partnerOfferedCopper = GetTargetTradeMoney()
        sellerOfferedCopper = GetPlayerTradeMoney()
    elseif event == "UI_INFO_MESSAGE" then
        local _, message = ...
        if message ~= ERR_TRADE_COMPLETE or not tradePartnerGuid then return end
        local netCopper = partnerOfferedCopper - sellerOfferedCopper
        if netCopper ~= 0 and IsGroupMember(tradePartnerGuid) then
            Session.RecordTrade(MagePortalSellerSession, tradePartnerGuid, netCopper)
            MagePortalSeller.RefreshWindows()
        end
        ForgetTrade()
    end
end)
