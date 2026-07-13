local CONFIG = {
    UPDATE_THROTTLE = 3,
    ITEM_COLOR = Color3.fromRGB(0, 200, 255),
    ENTITY_COLOR = Color3.fromRGB(255, 0, 0),
    ENTITY_SCAN_INTERVAL = 180,
}

local COLOR_FILE = "backrooms_tracker_colors.json"

local function LoadColors()
    local colors = {
        ITEM = CONFIG.ITEM_COLOR,
        ENTITY = CONFIG.ENTITY_COLOR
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
            end
        end
    end
    return colors
end

local function SaveColors(colors)
    local data = game:GetService("HttpService"):JSONEncode({
        ITEM = {colors.ITEM.R, colors.ITEM.G, colors.ITEM.B},
        ENTITY = {colors.ENTITY.R, colors.ENTITY.G, colors.ENTITY.B}
    })
    if writefile then
        writefile(COLOR_FILE, data)
    end
end

local COLORS = LoadColors()
CONFIG.ITEM_COLOR = COLORS.ITEM
CONFIG.ENTITY_COLOR = COLORS.ENTITY

local tracker = {
    items = {},
    entities = {},
    itemDrawings = {},
    itemLabels = {},
    entityDrawings = {},
    entityLabels = {},
    itemEnabled = false,
    entityEnabled = false,
    hasScannedItems = false,
    foundItems = 0,
    foundEntities = 0,
    frameCounter = 0,
    entityScanCounter = 0,
    isScanning = false,
    entityNames = {}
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
            if child:FindFirstChild("Humanoid") then
                table.insert(entities, child)
            elseif child:FindFirstChild("PrimaryPart") then
                table.insert(entities, child)
            elseif child.Name:find("NPC") or child.Name:find("Spider") or child.Name:find("Zombie") then
                table.insert(entities, child)
            end
        end
    end
    
    return entities
end

local function CreateItemESP(index)
    local square = Drawing.new("Square")
    square.Size = Vector2.new(30, 30)
    square.Color = CONFIG.ITEM_COLOR
    square.Transparency = 0.15
    square.Filled = false
    square.Thickness = 2
    square.ZIndex = 999
    square.Visible = false
    
    local label = Drawing.new("Text")
    label.Font = Drawing.Fonts.UI
    label.Size = 11
    label.Color = Color3.fromRGB(255, 255, 255)
    label.Outline = false
    label.Center = true
    label.ZIndex = 999
    label.Visible = false
    
    tracker.itemDrawings[index] = square
    tracker.itemLabels[index] = label
end

local function CreateEntityESP(index)
    local square = Drawing.new("Square")
    square.Size = Vector2.new(45, 45)
    square.Color = CONFIG.ENTITY_COLOR
    square.Transparency = 0.2
    square.Filled = false
    square.Thickness = 2
    square.ZIndex = 999
    square.Visible = false
    
    local label = Drawing.new("Text")
    label.Font = Drawing.Fonts.UI
    label.Size = 12
    label.Color = Color3.fromRGB(255, 255, 255)
    label.Outline = false
    label.Center = true
    label.ZIndex = 999
    label.Visible = false
    
    tracker.entityDrawings[index] = square
    tracker.entityLabels[index] = label
end

local function ScanItems()
    if tracker.hasScannedItems then
        return
    end
    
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

local function ScanEntities()
    if not tracker.entityEnabled then
        return
    end
    
    if tracker.isScanning then return end
    tracker.isScanning = true
    
    local success, err = pcall(function()
        local entities = GetEntities()
        local newEntities = {}
        
        for _, entity in ipairs(entities) do
            local entityId = tostring(entity)
            if not tracker.entityNames[entityId] then
                tracker.entityNames[entityId] = true
                table.insert(newEntities, entity)
            end
        end
        
        if #newEntities > 0 then
            for _, entity in ipairs(newEntities) do
                table.insert(tracker.entities, entity)
                local index = #tracker.entities
                CreateEntityESP(index)
            end
            
            tracker.foundEntities = tracker.foundEntities + #newEntities
            
            local entityNames = {}
            for _, entity in ipairs(newEntities) do
                table.insert(entityNames, entity.Name or "Unknown")
            end
            local nameList = table.concat(entityNames, ", ")
            notify("New entities found: " .. nameList, "Backrooms Company", 3)
        end
    end)
    
    if not success then
    end
    
    tracker.isScanning = false
end

local function ForceRescanEntities()
    for _, drawing in ipairs(tracker.entityDrawings) do
        if drawing then pcall(function() drawing:Remove() end) end
    end
    for _, label in ipairs(tracker.entityLabels) do
        if label then pcall(function() label:Remove() end) end
    end
    tracker.entityDrawings = {}
    tracker.entityLabels = {}
    tracker.entities = {}
    tracker.entityNames = {}
    tracker.foundEntities = 0
    
    notify("Scanning for entities...", "Backrooms Company", 2)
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
        local square = tracker.itemDrawings[i]
        local label = tracker.itemLabels[i]
        
        if square and itemData and itemData.target then
            if not itemData.target.Parent or not IsValidTarget(itemData.target) then
                square.Visible = false
                if label then label.Visible = false end
            else
                local pos = GetTargetPosition(itemData.target)
                if pos then
                    local s, on = WorldToScreen(pos)
                    
                    if on then
                        square.Position = s - Vector2.new(15, 15)
                        square.Visible = true
                        
                        if label then
                            local dist = (pos - camPos).Magnitude
                            local name = itemData.displayName or itemData.name or "Item"
                            if showLabels and showDistance then
                                label.Text = string.format("%s %.0f", name, dist)
                            elseif showLabels then
                                label.Text = name
                            elseif showDistance then
                                label.Text = string.format("%.0f", dist)
                            else
                                label.Text = ""
                            end
                            label.Position = s - Vector2.new(0, 22)
                            label.Visible = true
                        end
                    else
                        square.Visible = false
                        if label then label.Visible = false end
                    end
                else
                    square.Visible = false
                    if label then label.Visible = false end
                end
            end
        end
    end
end

local function UpdateEntities(camPos, showLabels, showDistance)
    if not tracker.entityEnabled then
        for _, drawing in ipairs(tracker.entityDrawings) do
            if drawing then drawing.Visible = false end
        end
        for _, label in ipairs(tracker.entityLabels) do
            if label then label.Visible = false end
        end
        return
    end
    
    for i, entity in ipairs(tracker.entities) do
        local square = tracker.entityDrawings[i]
        local label = tracker.entityLabels[i]
        
        if square and entity then
            if not entity.Parent then
                square.Visible = false
                if label then label.Visible = false end
            else
                local pos = entity.PrimaryPart and entity.PrimaryPart.Position or entity.Position
                if pos then
                    local s, on = WorldToScreen(pos)
                    if on then
                        square.Position = s - Vector2.new(22, 22)
                        square.Visible = true
                        
                        if label then
                            local dist = (pos - camPos).Magnitude
                            local name = entity.Name or "Entity"
                            if showLabels and showDistance then
                                label.Text = string.format("%s %.0f", name, dist)
                            elseif showLabels then
                                label.Text = name
                            elseif showDistance then
                                label.Text = string.format("%.0f", dist)
                            else
                                label.Text = ""
                            end
                            label.Position = s - Vector2.new(0, 30)
                            label.Visible = true
                        end
                    else
                        square.Visible = false
                        if label then label.Visible = false end
                    end
                else
                    square.Visible = false
                    if label then label.Visible = false end
                end
            end
        end
    end
end

local RunService = game:GetService("RunService")

RunService.RenderStepped:Connect(function()
    tracker.frameCounter = tracker.frameCounter + 1
    
    if tracker.frameCounter % CONFIG.ENTITY_SCAN_INTERVAL == 0 then
        ScanEntities()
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

UI.AddTab("Backrooms Company", function(tab)
    local itemSection = tab:Section("Items", "Left")
    
    itemSection:Toggle("tracker_item_enabled", "Track Items", false, function(state)
        tracker.itemEnabled = state
        if state then
            if not tracker.hasScannedItems then
                ScanItems()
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
    
    local entitySection = tab:Section("Entities", "Right")
    
    entitySection:Toggle("tracker_entity_enabled", "Track Entities", false, function(state)
        tracker.entityEnabled = state
        if state then
            ForceRescanEntities()
        else
            for _, drawing in ipairs(tracker.entityDrawings) do
                if drawing then drawing.Visible = false end
            end
            for _, label in ipairs(tracker.entityLabels) do
                if label then label.Visible = false end
            end
        end
    end)
    
    entitySection:ColorPicker("tracker_entity_color", CONFIG.ENTITY_COLOR.R, CONFIG.ENTITY_COLOR.G, CONFIG.ENTITY_COLOR.B, 1, function(color, alpha)
        CONFIG.ENTITY_COLOR = color
        COLORS.ENTITY = color
        SaveColors(COLORS)
        for _, drawing in ipairs(tracker.entityDrawings) do
            if drawing then drawing.Color = color end
        end
    end)
    
    local settingsSection = tab:Section("Settings", "Bottom")
    settingsSection:Toggle("tracker_show_labels", "Show Labels", true)
    settingsSection:Toggle("tracker_show_distance", "Show Distance", true)
    
    local infoSection = tab:Section("Info", "Bottom")
    infoSection:Text("Tracks Items And Entities.")
    infoSection:Text("Entities are scanned every 3 seconds.")
    infoSection:Spacing()
    infoSection:Tip("by og_ten")
end)


notify("Backrooms Company Loaded", "Backrooms Company", 3)