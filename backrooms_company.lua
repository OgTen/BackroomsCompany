local CONFIG = {
    UPDATE_THROTTLE = 3,
    ITEM_COLOR = Color3.fromRGB(0, 200, 255),
    ENTITY_COLOR = Color3.fromRGB(255, 0, 0),
    ENTITY_BOX_COLOR = Color3.fromRGB(255, 50, 50),
    ENTITY_SCAN_INTERVAL = 180,
    ITEM_DOT_SIZE = 8,
    ENTITY_BOX_PADDING = 15,
    ENTITY_BOX_THICKNESS = 2,
    POSITION_CACHE_INTERVAL = 5,
    MAX_PARTS_PER_ENTITY = 15,
}

local COLOR_FILE = "backrooms_tracker_colors.json"

local function LoadColors()
    local colors = {
        ITEM = CONFIG.ITEM_COLOR,
        ENTITY = CONFIG.ENTITY_COLOR,
        ENTITY_BOX = CONFIG.ENTITY_BOX_COLOR
    }
    
    if isfile and isfile(COLOR_FILE) then
        local success, data = pcall(readfile, COLOR_FILE)
        if success and data then
            local parsed = game:GetService("HttpService"):JSONDecode(data)
            if parsed then
                if parsed.ITEM then 
                    colors.ITEM = Color3.fromRGB(parsed.ITEM[1]*255, parsed.ITEM[2]*255, parsed.ITEM[3]*255) 
                end
                if parsed.ENTITY then 
                    colors.ENTITY = Color3.fromRGB(parsed.ENTITY[1]*255, parsed.ENTITY[2]*255, parsed.ENTITY[3]*255) 
                end
                if parsed.ENTITY_BOX then 
                    colors.ENTITY_BOX = Color3.fromRGB(parsed.ENTITY_BOX[1]*255, parsed.ENTITY_BOX[2]*255, parsed.ENTITY_BOX[3]*255) 
                end
            end
        end
    end
    return colors
end

local function SaveColors(colors)
    local data = game:GetService("HttpService"):JSONEncode({
        ITEM = {colors.ITEM.R, colors.ITEM.G, colors.ITEM.B},
        ENTITY = {colors.ENTITY.R, colors.ENTITY.G, colors.ENTITY.B},
        ENTITY_BOX = {colors.ENTITY_BOX.R, colors.ENTITY_BOX.G, colors.ENTITY_BOX.B}
    })
    if writefile then
        writefile(COLOR_FILE, data)
    end
end

local COLORS = LoadColors()
CONFIG.ITEM_COLOR = COLORS.ITEM
CONFIG.ENTITY_COLOR = COLORS.ENTITY
CONFIG.ENTITY_BOX_COLOR = COLORS.ENTITY_BOX

local tracker = {
    items = {},
    entities = {},
    itemDrawings = {},
    itemLabels = {},
    entityBoxes = {},
    entityLabels = {},
    entityCache = {},
    itemEnabled = false,
    entityEnabled = false,
    hasScannedItems = false,
    foundItems = 0,
    foundEntities = 0,
    frameCounter = 0,
    isScanning = false,
    entityNames = {},
    entityIdCounter = 0,
    lastEntityScanTime = 0,
    hasNotifiedInitialEntities = false,
    showItemDots = true,
    showEntityBoxes = true,
}

local function IsValidTarget(obj)
    if not obj then return false end
    
    if obj:IsA("Model") then
        if obj.PrimaryPart and obj.PrimaryPart:IsA("BasePart") then
            return true
        end
        for _, child in ipairs(obj:GetChildren()) do
            if child:IsA("BasePart") then
                return true
            end
        end
        return false
    end
    
    if obj:IsA("MeshPart") then
        return true
    end
    
    return false
end

local function GetTargetPosition(obj)
    if not obj then return nil end
    
    if obj:IsA("BasePart") then
        return obj.Position
    end
    
    if obj:IsA("Model") then
        if obj.PrimaryPart and obj.PrimaryPart:IsA("BasePart") then
            return obj.PrimaryPart.Position
        end
        for _, child in ipairs(obj:GetChildren()) do
            if child:IsA("BasePart") then
                return child.Position
            end
        end
    end
    
    return nil
end

local function GetEntityParts(entity)
    local parts = {}
    if not entity then return parts end
    
    local count = 0
    for _, child in ipairs(entity:GetDescendants()) do
        if child:IsA("BasePart") then
            table.insert(parts, child)
            count = count + 1
            if count >= CONFIG.MAX_PARTS_PER_ENTITY then
                break
            end
        end
    end
    
    return parts
end

local function CalculateBoundingBox(parts)
    local minX, maxX, minY, maxY = math.huge, -math.huge, math.huge, -math.huge
    local validPoints = 0
    
    for _, part in ipairs(parts) do
        if part and part.Parent then
            local pos = part.Position
            if pos then
                local s, on = WorldToScreen(pos)
                if on then
                    if s.X < minX then minX = s.X end
                    if s.X > maxX then maxX = s.X end
                    if s.Y < minY then minY = s.Y end
                    if s.Y > maxY then maxY = s.Y end
                    validPoints = validPoints + 1
                end
            end
        end
    end
    
    if validPoints >= 2 then
        return {
            minX = minX,
            maxX = maxX,
            minY = minY,
            maxY = maxY,
            centerX = (minX + maxX) / 2,
            centerY = (minY + maxY) / 2,
            valid = true
        }
    end
    
    return { valid = false }
end

local function GetEntityCenter(entity)
    if not entity then return nil end
    
    if entity.PrimaryPart then
        return entity.PrimaryPart.Position
    end
    
    for _, child in ipairs(entity:GetChildren()) do
        if child:IsA("BasePart") then
            return child.Position
        end
    end
    
    return nil
end

local function FindValidTargets(obj, currentDepth)
    currentDepth = currentDepth or 0
    local results = {}
    
    local function ScanForTargets(container, depth, path)
        depth = depth or 0
        path = path or ""
        
        if container.Name == "IndicatorGui" then
            return
        end
        
        for _, child in ipairs(container:GetChildren()) do
            local childPath = path .. "." .. child.Name
            local childDepth = depth + 1
            
            if child.Name ~= "IndicatorGui" then
                if IsValidTarget(child) then
                    local pos = GetTargetPosition(child)
                    if pos then
                        table.insert(results, {
                            target = child,
                            name = child.Name or "Unnamed",
                            path = childPath,
                            type = child.ClassName or "Unknown",
                            depth = childDepth,
                            position = pos
                        })
                    end
                end
                
                if child:IsA("Model") or child:IsA("Folder") or child:IsA("Tool") or child:IsA("BasePart") then
                    if child.Name ~= "IndicatorGui" then
                        ScanForTargets(child, childDepth, childPath)
                    end
                end
            end
        end
    end
    
    ScanForTargets(obj, currentDepth, obj.Name)
    
    table.sort(results, function(a, b)
        return a.depth > b.depth
    end)
    
    return results
end

local function GetAllItems()
    local results = {}
    local itemsFolder = workspace:FindFirstChild("GameTriggers")
    if not itemsFolder then
        return results
    end
    
    itemsFolder = itemsFolder:FindFirstChild("Items")
    if not itemsFolder then
        return results
    end
    
    local itemRoots = {}
    for _, child in ipairs(itemsFolder:GetChildren()) do
        if child:IsA("Model") or child:IsA("Tool") or child:IsA("BasePart") then
            table.insert(itemRoots, child)
        end
    end
    
    for _, rootItem in ipairs(itemRoots) do
        local name = rootItem.Name or "Unnamed"
        local targets = FindValidTargets(rootItem, 0)
        
        if #targets > 0 then
            local best = targets[1]
            
            local displayName = name
            local count = 0
            for _, existing in ipairs(results) do
                if existing.name == name then
                    count = count + 1
                end
            end
            if count > 0 then
                displayName = name .. " #" .. (count + 1)
            end
            
            table.insert(results, {
                item = rootItem,
                target = best.target,
                name = name,
                displayName = displayName,
                targetPath = best.path,
                targetType = best.type,
                depth = best.depth,
                position = best.position
            })
        end
    end
    
    return results
end

local function GetEntities()
    local entities = {}
    local spawnedFolder = workspace:FindFirstChild("GameTriggers")
    if not spawnedFolder then return entities end
    
    spawnedFolder = spawnedFolder:FindFirstChild("SpawnedEntities")
    if not spawnedFolder then return entities end
    
    for _, child in ipairs(spawnedFolder:GetChildren()) do
        if child:IsA("Model") then
            local isEntity = false
            
            if child:FindFirstChild("Humanoid") then
                isEntity = true
            elseif child:FindFirstChild("PrimaryPart") then
                isEntity = true
            elseif child.Name:find("NPC") or 
                   child.Name:find("Spider") or 
                   child.Name:find("Zombie") or 
                   child.Name:find("Monster") or 
                   child.Name:find("Entity") or
                   child.Name:find("Creature") or
                   child.Name:find("Enemy") or
                   child.Name:find("Dog") or
                   child.Name:find("Hound") or
                   child.Name:find("Skeleton") or
                   child.Name:find("Demon") or
                   child.Name:find("Guard") or
                   child.Name:find("Mimic") or
                   child.Name:find("Smiler") or
                   child.Name:find("Clump") or
                   child.Name:find("Skinstealer") then
                isEntity = true
            elseif child:FindFirstChild("Head") and child:FindFirstChild("Torso") then
                isEntity = true
            elseif child:FindFirstChildOfClass("Humanoid") then
                isEntity = true
            end
            
            if isEntity then
                table.insert(entities, child)
            end
        end
    end
    
    return entities
end

local function CreateItemESP(index)
    local dot = Drawing.new("Circle")
    dot.Radius = CONFIG.ITEM_DOT_SIZE
    dot.Color = CONFIG.ITEM_COLOR
    dot.Thickness = 0
    dot.Filled = true
    dot.ZIndex = 999
    dot.Visible = false
    dot.Transparency = 1

    local label = Drawing.new("Text")
    label.Font = Drawing.Fonts.UI
    label.Size = 11
    label.Color = Color3.fromRGB(255, 255, 255)
    label.Outline = true
    label.Center = true
    label.ZIndex = 999
    label.Visible = false
    
    tracker.itemDrawings[index] = dot
    tracker.itemLabels[index] = label
end

local function CreateEntityESP(index)
    local box = Drawing.new("Square")
    box.Color = CONFIG.ENTITY_BOX_COLOR
    box.Transparency = 1
    box.Filled = false
    box.Thickness = CONFIG.ENTITY_BOX_THICKNESS
    box.ZIndex = 999
    box.Visible = false
    
    local label = Drawing.new("Text")
    label.Font = Drawing.Fonts.UI
    label.Size = 12
    label.Color = Color3.fromRGB(255, 255, 255)
    label.Outline = true
    label.Center = true
    label.ZIndex = 999
    label.Visible = false
    
    tracker.entityBoxes[index] = box
    tracker.entityLabels[index] = label
    tracker.entityCache[index] = {
        parts = {},
        bbox = { valid = false },
        center = nil,
        lastUpdate = 0
    }
end

local function ScanItems()
    for _, drawing in ipairs(tracker.itemDrawings) do
        if drawing then pcall(function() drawing:Remove() end) end
    end
    for _, label in ipairs(tracker.itemLabels) do
        if label then pcall(function() label:Remove() end) end
    end
    tracker.itemDrawings = {}
    tracker.itemLabels = {}
    tracker.items = {}
    
    local items = GetAllItems()
    
    for i, itemData in ipairs(items) do
        table.insert(tracker.items, itemData)
        CreateItemESP(i)
    end
    
    tracker.foundItems = #items
    tracker.hasScannedItems = true
    
    if tracker.itemEnabled then
        notify("Items found: " .. tracker.foundItems, "Backrooms Company", 3)
    end
end

local function ForceRescanItems()
    tracker.hasScannedItems = false
    ScanItems()
    notify("Items rescanned. Found: " .. tracker.foundItems, "Backrooms Company", 2)
end

local function ScanEntities()
    if not tracker.entityEnabled then
        return
    end
    
    if tracker.isScanning then return end
    tracker.isScanning = true
    
    local success, err = pcall(function()
        local currentEntities = GetEntities()
        
        local currentSet = {}
        for _, entity in ipairs(currentEntities) do
            currentSet[entity] = true
        end
        
        local stillExists = {}
        for _, entity in ipairs(tracker.entities) do
            if currentSet[entity] then
                table.insert(stillExists, entity)
            end
        end
        
        local newEntities = {}
        for _, entity in ipairs(currentEntities) do
            local found = false
            for _, existing in ipairs(tracker.entities) do
                if existing == entity then
                    found = true
                    break
                end
            end
            if not found then
                table.insert(newEntities, entity)
            end
        end
        
        local hasChanges = (#stillExists ~= #tracker.entities) or (#newEntities > 0)
        
        if hasChanges then
            for _, box in ipairs(tracker.entityBoxes) do
                if box then pcall(function() box:Remove() end) end
            end
            for _, label in ipairs(tracker.entityLabels) do
                if label then pcall(function() label:Remove() end) end
            end
            
            tracker.entityBoxes = {}
            tracker.entityLabels = {}
            tracker.entityCache = {}
            tracker.entities = {}
            
            for _, entity in ipairs(currentEntities) do
                table.insert(tracker.entities, entity)
                local index = #tracker.entities
                CreateEntityESP(index)
                local parts = GetEntityParts(entity)
                tracker.entityCache[index] = {
                    parts = parts,
                    bbox = { valid = false },
                    center = GetEntityCenter(entity),
                    lastUpdate = 0
                }
            end
            
            tracker.foundEntities = #tracker.entities
            
            if #tracker.entities > 0 and not tracker.hasNotifiedInitialEntities then
                tracker.hasNotifiedInitialEntities = true
                notify("Entities found: " .. #tracker.entities, "Backrooms Company", 3)
            end
        else
            for i, entity in ipairs(tracker.entities) do
                if entity and entity.Parent then
                    local cache = tracker.entityCache[i]
                    if cache then
                        cache.parts = GetEntityParts(entity)
                        cache.center = GetEntityCenter(entity)
                    end
                end
            end
        end
    end)
    
    if not success then end
    
    tracker.isScanning = false
    tracker.lastEntityScanTime = tick()
end

local function ForceRescanEntities()
    for _, box in ipairs(tracker.entityBoxes) do
        if box then pcall(function() box:Remove() end) end
    end
    for _, label in ipairs(tracker.entityLabels) do
        if label then pcall(function() label:Remove() end) end
    end
    
    tracker.entityBoxes = {}
    tracker.entityLabels = {}
    tracker.entityCache = {}
    tracker.entities = {}
    tracker.entityNames = {}
    tracker.foundEntities = 0
    tracker.entityIdCounter = 0
    tracker.hasNotifiedInitialEntities = false
    
    notify("Scanning for entities...", "Backrooms Company", 2)
    ScanEntities()
end

local function UpdateItems(camPos, showLabels, showDistance)
    if not tracker.itemEnabled then
        for _, drawing in ipairs(tracker.itemDrawings) do
            if drawing then drawing.Visible = false end
        end
        for _, label in ipairs(tracker.itemLabels) do
            if label then label.Visible = false end
        end
        return
    end
    
    for i, itemData in ipairs(tracker.items) do
        local dot = tracker.itemDrawings[i]
        local label = tracker.itemLabels[i]
        
        if dot and itemData and itemData.target then
            if not itemData.target.Parent or not IsValidTarget(itemData.target) then
                dot.Visible = false
                if label then label.Visible = false end
            else
                local pos = GetTargetPosition(itemData.target)
                if pos then
                    local s, on = WorldToScreen(pos)
                    
                    if on then
                        if tracker.showItemDots then
                            dot.Position = s
                            dot.Visible = true
                        else
                            dot.Visible = false
                        end
                        
                        if label then
                            local dist = (pos - camPos).Magnitude
                            local name = itemData.displayName or itemData.name or "Item"
                            
                            local displayName = name
                            if dist > 150 and #displayName > 8 then
                                displayName = string.sub(displayName, 1, 6) .. ".."
                            end
                            
                            if showLabels and showDistance then
                                label.Text = string.format("%s %.0fm", displayName, dist)
                            elseif showLabels then
                                label.Text = displayName
                            elseif showDistance then
                                label.Text = string.format("%.0fm", dist)
                            else
                                label.Text = ""
                            end
                            label.Position = s - Vector2.new(0, CONFIG.ITEM_DOT_SIZE + 14)
                            label.Visible = true
                        end
                    else
                        dot.Visible = false
                        if label then label.Visible = false end
                    end
                else
                    dot.Visible = false
                    if label then label.Visible = false end
                end
            end
        end
    end
end

local function UpdateEntities(camPos, showLabels, showDistance)
    if not tracker.entityEnabled then
        for _, box in ipairs(tracker.entityBoxes) do
            if box then box.Visible = false end
        end
        for _, label in ipairs(tracker.entityLabels) do
            if label then label.Visible = false end
        end
        return
    end
    
    local shouldRecalculate = (tracker.frameCounter % CONFIG.POSITION_CACHE_INTERVAL == 0)
    
    for i, entity in ipairs(tracker.entities) do
        local box = tracker.entityBoxes[i]
        local label = tracker.entityLabels[i]
        local cache = tracker.entityCache[i]
        
        if box and entity and entity.Parent and cache then
            if shouldRecalculate or not cache.bbox.valid then
                cache.bbox = CalculateBoundingBox(cache.parts)
                cache.center = GetEntityCenter(entity)
            end
            
            local bbox = cache.bbox
            
            if bbox.valid then
                local padding = CONFIG.ENTITY_BOX_PADDING
                
                if tracker.showEntityBoxes then
                    box.Position = Vector2.new(bbox.minX - padding, bbox.minY - padding)
                    box.Size = Vector2.new((bbox.maxX - bbox.minX) + padding * 2, (bbox.maxY - bbox.minY) + padding * 2)
                    box.Visible = true
                else
                    box.Visible = false
                end
                
                if label and showLabels then
                    local centerPos = cache.center
                    if centerPos then
                        local dist = (centerPos - camPos).Magnitude
                        local name = entity.Name or "Entity"
                        local displayName = name
                        if dist > 150 and #displayName > 8 then
                            displayName = string.sub(displayName, 1, 6) .. ".."
                        end
                        
                        if showDistance then
                            label.Text = string.format("%s %.0fm", displayName, dist)
                        else
                            label.Text = displayName
                        end
                        label.Position = Vector2.new(bbox.centerX, bbox.minY - padding - 16)
                        label.Visible = true
                    else
                        label.Visible = false
                    end
                else
                    if label then label.Visible = false end
                end
            else
                local pos = cache.center or GetTargetPosition(entity)
                if pos then
                    local s, on = WorldToScreen(pos)
                    if on then
                        if tracker.showEntityBoxes then
                            box.Position = s - Vector2.new(30, 30)
                            box.Size = Vector2.new(60, 60)
                            box.Visible = true
                        else
                            box.Visible = false
                        end
                        
                        if label and showLabels then
                            local dist = (pos - camPos).Magnitude
                            local name = entity.Name or "Entity"
                            if showDistance then
                                label.Text = string.format("%s %.0fm", name, dist)
                            else
                                label.Text = name
                            end
                            label.Position = s - Vector2.new(0, 38)
                            label.Visible = true
                        end
                    else
                        box.Visible = false
                        if label then label.Visible = false end
                    end
                else
                    box.Visible = false
                    if label then label.Visible = false end
                end
            end
        end
    end
end

local RunService = game:GetService("RunService")

RunService.RenderStepped:Connect(function()
    tracker.frameCounter = tracker.frameCounter + 1
    
    if tracker.entityEnabled then
        if tracker.frameCounter % CONFIG.ENTITY_SCAN_INTERVAL == 0 then
            ScanEntities()
        end
    end
    
    if tracker.frameCounter % CONFIG.UPDATE_THROTTLE ~= 0 then
        return
    end
    
    local camera = workspace.CurrentCamera
    if not camera then return end
    
    local camPos = camera.Position
    local showLabels = UI.GetValue("tracker_show_labels") ~= false
    local showDistance = UI.GetValue("tracker_show_distance") ~= false
    
    UpdateItems(camPos, showLabels, showDistance)
    UpdateEntities(camPos, showLabels, showDistance)
end)

UI.SetValue("tracker_item_enabled", false)
UI.SetValue("tracker_entity_enabled", false)
UI.SetValue("tracker_show_labels", true)
UI.SetValue("tracker_show_distance", true)
UI.SetValue("tracker_show_item_dots", true)
UI.SetValue("tracker_show_entity_boxes", true)

UI.AddTab("Backrooms Company", function(tab)
    local itemSection = tab:Section("Items", "Left")
    
    itemSection:Toggle("tracker_item_enabled", "Track Items", false, function(state)
        tracker.itemEnabled = state
        if state then
            if not tracker.hasScannedItems then
                ScanItems()
            else
                ForceRescanItems()
            end
        else
            for _, drawing in ipairs(tracker.itemDrawings) do
                if drawing then drawing.Visible = false end
            end
            for _, label in ipairs(tracker.itemLabels) do
                if label then label.Visible = false end
            end
        end
    end)
    
    itemSection:ColorPicker("tracker_item_color", CONFIG.ITEM_COLOR.R, CONFIG.ITEM_COLOR.G, CONFIG.ITEM_COLOR.B, 1, function(color, alpha)
        CONFIG.ITEM_COLOR = color
        COLORS.ITEM = color
        SaveColors(COLORS)
        for _, drawing in ipairs(tracker.itemDrawings) do
            if drawing then drawing.Color = color end
        end
    end)
    
    local settingsSection = tab:Section("Settings", "Left")
    
    settingsSection:Toggle("tracker_show_labels", "Show Labels", true)
    settingsSection:Toggle("tracker_show_distance", "Show Distance", true)
    
    settingsSection:Toggle("tracker_show_item_dots", "Show Item Dots", true, function(state)
        tracker.showItemDots = state
    end)
    
    settingsSection:Toggle("tracker_show_entity_boxes", "Show Entity Boxes", true, function(state)
        tracker.showEntityBoxes = state
    end)
    
    settingsSection:SliderInt("tracker_dot_size", "Item Dot Size", 4, 20, 8, function(value)
        CONFIG.ITEM_DOT_SIZE = value
        for _, drawing in ipairs(tracker.itemDrawings) do
            if drawing then drawing.Radius = value end
        end
    end)
    
    local entitySection = tab:Section("Entities", "Right")
    
    entitySection:Toggle("tracker_entity_enabled", "Track Entities", false, function(state)
        tracker.entityEnabled = state
        if state then
            ForceRescanEntities()
        else
            for _, box in ipairs(tracker.entityBoxes) do
                if box then box.Visible = false end
            end
            for _, label in ipairs(tracker.entityLabels) do
                if label then label.Visible = false end
            end
        end
    end)
    
    entitySection:ColorPicker("tracker_entity_box_color", CONFIG.ENTITY_BOX_COLOR.R, CONFIG.ENTITY_BOX_COLOR.G, CONFIG.ENTITY_BOX_COLOR.B, 1, function(color, alpha)
        CONFIG.ENTITY_BOX_COLOR = color
        COLORS.ENTITY_BOX = color
        SaveColors(COLORS)
        for _, box in ipairs(tracker.entityBoxes) do
            if box then box.Color = color end
        end
    end)
    
    local infoSection = tab:Section("Info", "Right")
    infoSection:Text("Tracks items and entities.")
    infoSection:Text("Scans for entities every 3 seconds while toggled on.")
    infoSection:Spacing()
    infoSection:Tip("by og_ten")
end)

notify("Backrooms Company Loaded", "Backrooms Company", 3)

task.wait(0.5)
ScanItems()

task.spawn(function()
    while task.wait(2) do
        if tracker.entityEnabled then
            local count = #tracker.entities
            tracker.foundEntities = count
        end
    end
end)

task.wait(0.1)
