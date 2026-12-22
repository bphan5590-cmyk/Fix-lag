-- LocalScript: Xóa 100% đồ họa + X-Ray
-- Đặt trong StarterPlayer > StarterPlayerScripts

local Players = game:GetService("Players")
local player = Players.LocalPlayer
local Lighting = game:GetService("Lighting")
local Terrain = workspace:FindFirstChildOfClass("Terrain")

-- ========== Cấu hình ==========
local REMOVE_PERCENT = 1.0      -- 1.0 = xóa 100%
local XRAY_TRANSPARENCY = 0.7   -- Độ trong suốt X-Ray
local XRAY_ENABLED = true       -- Bật/tắt X-Ray

-- ========== Bước 1: Tối ưu ánh sáng ==========
local function optimizeLighting()
    Lighting.GlobalShadows = false
    Lighting.FogEnd = 9e9
    Lighting.Brightness = 1

    for _, effect in pairs(Lighting:GetChildren()) do
        if effect:IsA("PostProcessEffect")
           or effect:IsA("BloomEffect")
           or effect:IsA("SunRaysEffect") then
            effect.Enabled = false
        end
    end
end

-- ========== Bước 2: Tối ưu Terrain ==========
local function optimizeTerrain()
    if Terrain then
        Terrain.Decoration = false
        Terrain.WaterWaveSize = 0
        Terrain.WaterWaveSpeed = 0
        Terrain.WaterReflectance = 0
        Terrain.WaterTransparency = 0
    end
end

-- ========== Bước 3: Thu thập BasePart (bỏ qua nhân vật người chơi) ==========
local function collectParts()
    local parts = {}
    for _, obj in ipairs(workspace:GetDescendants()) do
        if obj:IsA("BasePart") then
            -- Bỏ qua nhân vật của chính mình
            if player.Character and obj:IsDescendantOf(player.Character) then
                continue
            end
            -- Bỏ qua nhân vật người chơi khác
            local model = obj:FindFirstAncestorOfClass("Model")
            if model and Players:GetPlayerFromCharacter(model) then
                continue
            end
            table.insert(parts, obj)
        end
    end
    return parts
end

-- ========== Bước 4: Xóa 100% đồ họa ==========
local function removeAllGraphics(parts)
    local total = #parts
    local removeCount = math.floor(total * REMOVE_PERCENT)

    -- Xáo trộn ngẫu nhiên (vẫn giữ để nếu sau này đổi % thì vẫn hoạt động)
    for i = total, 2, -1 do
        local j = math.random(1, i)
        parts[i], parts[j] = parts[j], parts[i]
    end

    for i = 1, removeCount do
        parts[i]:Destroy()
    end

    print(string.format("[Xóa đồ họa] Đã xóa %d / %d đối tượng (%.0f%%)",
        removeCount, total, REMOVE_PERCENT * 100))

    local remaining = {}
    for i = removeCount + 1, total do
        table.insert(remaining, parts[i])
    end
    return remaining
end

-- ========== Bước 5: Áp dụng X-Ray cho phần còn lại ==========
local function applyXRay(parts)
    if not XRAY_ENABLED then return end
    if #parts == 0 then
        print("[X-Ray] Không còn đối tượng nào để áp dụng X-Ray")
        return
    end

    for _, part in ipairs(parts) do
        part.LocalTransparencyModifier = XRAY_TRANSPARENCY
        part.CastShadow = false
        part.Material = Enum.Material.Plastic
    end

    print(string.format("[X-Ray] Đã áp dụng hiệu ứng xuyên thấu cho %d đối tượng còn lại", #parts))
end

-- ========== Thực thi ==========
local function main()
    optimizeLighting()
    optimizeTerrain()

    local allParts = collectParts()
    print(string.format("[Tổng quan] Tìm thấy %d BasePart có thể xử lý", #allParts))

    if #allParts == 0 then
        warn("Không tìm thấy BasePart nào để xử lý")
        return
    end

    local remainingParts = removeAllGraphics(allParts)
    applyXRay(remainingParts)

    print("[Hoàn tất] Đã xóa 100% đồ họa" .. (XRAY_ENABLED and " và áp dụng X-Ray" or ""))
end

main()
