-- Pure geometry for placing the minimap button on the minimap's edge.
-- MUST NOT reference any WoW global: Minimap.lua reads the live shape and
-- size and hands them in, so the arithmetic is testable outside the game.
local _, MagePortalSeller = ...
MagePortalSeller = MagePortalSeller or {}

local MinimapPlacement = {}
MagePortalSeller.MinimapPlacement = MinimapPlacement

-- How far outside the minimap's own edge the button rides.
local EDGE_PADDING = 5

-- How far in from the exact corner a square minimap's diagonal sits, so a
-- button dragged to 45 degrees does not perch on the corner point itself.
local CORNER_INSET = 10

-- Returns the x, y offset from the minimap's centre for one angle.
--
-- shape comes from the community GetMinimapShape() convention, which ElvUI
-- and the other minimap replacements implement. Only "ROUND" orbits; every
-- other value traces the box, because the corner and side variants are mostly
-- flat edges and clamping is far closer to correct for them than orbiting.
--
-- The radius is derived from minimapWidth/minimapHeight rather than assumed:
-- a hardcoded radius is what left the button stranded in the middle of a
-- resized minimap.
function MinimapPlacement.Evaluate(angleDegrees, shape, minimapWidth, minimapHeight)
    local angleRadians = math.rad(angleDegrees)
    local unitX, unitY = math.cos(angleRadians), math.sin(angleRadians)
    local halfWidth = minimapWidth / 2 + EDGE_PADDING
    local halfHeight = minimapHeight / 2 + EDGE_PADDING

    if shape == "ROUND" then
        return unitX * halfWidth, unitY * halfHeight
    end

    -- Push the vector out along the diagonal, then clamp each axis to the
    -- box. Straight up, down, left or right that lands exactly on an edge;
    -- in between it slides along the flat side, which is the behaviour the
    -- other minimap addons show.
    local diagonalReachX = math.sqrt(2 * halfWidth * halfWidth) - CORNER_INSET
    local diagonalReachY = math.sqrt(2 * halfHeight * halfHeight) - CORNER_INSET
    return
        math.max(-halfWidth, math.min(unitX * diagonalReachX, halfWidth)),
        math.max(-halfHeight, math.min(unitY * diagonalReachY, halfHeight))
end

return MinimapPlacement
