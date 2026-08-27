-- Offline test for MinimapPlacement.lua. Run from the project root:
--   luajit tests/minimapplacement_test.lua
-- Exits 1 if any expectation fails.
local MinimapPlacement = dofile("MinimapPlacement.lua")

local checkCount = 0
local failureCount = 0

-- Offsets are floating point, so compare within a hair rather than exactly.
local TOLERANCE = 0.01

local function expectOffset(label, angleDegrees, shape, width, height, wantX, wantY)
    checkCount = checkCount + 1
    local gotX, gotY = MinimapPlacement.Evaluate(angleDegrees, shape, width, height)
    if math.abs(gotX - wantX) > TOLERANCE or math.abs(gotY - wantY) > TOLERANCE then
        failureCount = failureCount + 1
        print(string.format("FAIL: %s\n  want x=%.2f y=%.2f\n  got  x=%.2f y=%.2f",
            label, wantX, wantY, gotX, gotY))
    end
end

local function expectTrue(label, condition)
    checkCount = checkCount + 1
    if not condition then
        failureCount = failureCount + 1
        print("FAIL: " .. label)
    end
end

-- The seller's ElvUI minimap is 238x238, so its edge sits 119 from centre and
-- the button rides 5 beyond that.
local ELV_HALF = 238 / 2 + 5   -- 124

-- Round minimaps orbit.
expectOffset("round, 0 degrees, sits on the right edge",
    0, "ROUND", 238, 238, ELV_HALF, 0)
expectOffset("round, 90 degrees, sits on the top edge",
    90, "ROUND", 238, 238, 0, ELV_HALF)
expectOffset("round, 180 degrees, sits on the left edge",
    180, "ROUND", 238, 238, -ELV_HALF, 0)

-- Square minimaps clamp to the box, which is the reported bug.
expectOffset("square, 0 degrees, lands exactly on the right edge",
    0, "SQUARE", 238, 238, ELV_HALF, 0)
expectOffset("square, 90 degrees, lands exactly on the top edge",
    90, "SQUARE", 238, 238, 0, ELV_HALF)
expectOffset("square, 270 degrees, lands exactly on the bottom edge",
    270, "SQUARE", 238, 238, 0, -ELV_HALF)

-- At 45 degrees a square minimap should be near its corner: both axes equal,
-- and neither beyond the edge.
local diagonalX, diagonalY = MinimapPlacement.Evaluate(45, "SQUARE", 238, 238)
expectTrue("square, 45 degrees, x and y are equal and off-centre",
    math.abs(diagonalX - diagonalY) < TOLERANCE and diagonalX > 0)
expectTrue("square, 45 degrees, stays inside the box",
    diagonalX <= ELV_HALF + TOLERANCE and diagonalX > 0)

-- Width and height must be used independently, or a non-square frame is wrong
-- on one axis.
expectOffset("rectangle, 0 degrees, uses the width",
    0, "SQUARE", 300, 150, 155, 0)
expectOffset("rectangle, 90 degrees, uses the height",
    90, "SQUARE", 300, 150, 0, 80)

-- The regression that caused this work: the radius must come from the actual
-- minimap size, not a constant. A default 140 minimap and a 238 one must not
-- place the button at the same distance.
expectOffset("default 140 minimap derives its own radius",
    0, "ROUND", 140, 140, 75, 0)
expectTrue("a 238 minimap places further out than a 140 one",
    select(1, MinimapPlacement.Evaluate(0, "ROUND", 238, 238))
    > select(1, MinimapPlacement.Evaluate(0, "ROUND", 140, 140)))

-- An unrecognised shape is treated as square: tracing the flat sides is much
-- closer to right for the corner and side variants than orbiting would be.
expectOffset("unknown shape falls back to square edges",
    0, "CORNER-TOPLEFT", 238, 238, ELV_HALF, 0)

print(string.format("%d checks, %d failures", checkCount, failureCount))
os.exit(failureCount == 0 and 0 or 1)
