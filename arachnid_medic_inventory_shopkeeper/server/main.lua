local RESOURCE = GetCurrentResourceName()
local Core
local medicalStates = {}
local actionLocks = {}
local partIds = {}
local medicsOnDuty = {}
local doctorCalls = {}
local activeCallByPatient = {}
local doctorCooldowns = {}
local medicTeleportCooldowns = {}
local nextDoctorCallId = 0
local shopSessions = {}
local tradeLocks = {}
local shopkeeperLocks = {}
local storageSessions = {}
local storageLocks = {}
local medicTreatmentLocks = {}
local playerActionLocks = {}
local worldDropLocks = {}

for _, part in ipairs(Config.BodyParts) do
    partIds[part.id] = true
end

local function notify(src, message)
    TriggerClientEvent(RESOURCE .. ':client:toast', src, message)
end

local function bodyPartLabel(bodyPartId)
    for _, part in ipairs(Config.BodyParts) do
        if part.id == bodyPartId then return part.label end
    end
    return tostring(bodyPartId)
end

local function defaultMedicalState()
    local state = { body = {}, quickSlots = {}, weaponLayouts = {} }
    for _, part in ipairs(Config.BodyParts) do
        state.body[part.id] = {
            hp = 100,
            bleed = false,
            fracture = false,
            pain = false,
            infection = false
        }
    end
    return state
end

local function sanitizeMedicalState(value)
    local clean = defaultMedicalState()
    if type(value) ~= 'table' then return clean end

    if type(value.body) == 'table' then
        for partId in pairs(partIds) do
            local saved = value.body[partId]
            if type(saved) == 'table' then
                clean.body[partId].hp = math.max(0, math.min(100, tonumber(saved.hp) or 100))
                clean.body[partId].bleed = saved.bleed == true
                clean.body[partId].fracture = saved.fracture == true
                clean.body[partId].pain = saved.pain == true
                clean.body[partId].infection = saved.infection == true
            end
        end
    end

    if type(value.quickSlots) == 'table' then
        for i = 1, Config.QuickSlotCount do
            local id = tonumber(value.quickSlots[tostring(i)] or value.quickSlots[i])
            if id and id > 0 then clean.quickSlots[tostring(i)] = id end
        end
    end
    if type(value.weaponLayouts) == 'table' then
        for weaponId, layout in pairs(value.weaponLayouts) do
            if type(layout) == 'table' and tonumber(weaponId) then
                clean.weaponLayouts[tostring(weaponId)] = {
                    container = tostring(layout.container or ''),
                    x = math.floor(tonumber(layout.x) or 0),
                    y = math.floor(tonumber(layout.y) or 0),
                    rotated = layout.rotated == true
                }
            end
        end
    end
    return clean
end

local function getCharacter(src)
    if not Core then return nil end
    local user = Core.getUser(src)
    if not user then return nil end
    local character = user.getUsedCharacter
    if type(character) == 'function' then character = character(user) end
    if not character or not character.charIdentifier then return nil end
    return character
end

local function persistMedical(characterId, state)
    if not characterId or not state then return end
    MySQL.update.await([[
        INSERT INTO `frontier_medical` (`charidentifier`, `state`)
        VALUES (?, ?)
        ON DUPLICATE KEY UPDATE `state` = VALUES(`state`), `updated_at` = CURRENT_TIMESTAMP
    ]], { tostring(characterId), json.encode(state) })
end

local function ensureMedicalState(src, callback)
    local character = getCharacter(src)
    if not character then
        callback(nil, nil)
        return
    end

    local characterId = tostring(character.charIdentifier)
    local cached = medicalStates[src]
    if cached and cached.characterId == characterId then
        callback(cached.state, characterId)
        return
    end

    local row = MySQL.single.await('SELECT `state` FROM `frontier_medical` WHERE `charidentifier` = ?', { characterId })
    local decoded = row and row.state and json.decode(row.state) or nil
    local state = sanitizeMedicalState(decoded)
    medicalStates[src] = { characterId = characterId, state = state }
    if not row then persistMedical(characterId, state) end
    callback(state, characterId)
end

local function getDefinition(name)
    return Config.Items[name] or {}
end

local function itemImagePath(name, definition, weapon, override)
    local settings = Config.Images or {}
    if settings.Enabled == false then return nil end

    local image = override or (definition and definition.image)
    if type(image) ~= 'string' or image == '' then
        if settings.AutoByName ~= true then return nil end
        local directory = weapon and settings.WeaponDirectory or settings.ItemDirectory
        directory = tostring(directory or (weapon and 'images/weapons' or 'images/items')):gsub('\\', '/')
        local fileName = tostring(name or ''):lower()
        if not fileName:match('^[%w_%-]+$') then return nil end
        image = directory .. '/' .. fileName .. '.png'
    end

    image = image:gsub('\\', '/')
    if image:find('..', 1, true) or not image:match('^images/[%w_/%-%.]+%.png$') then return nil end
    return image
end

local function copyTable(source)
    local result = {}
    if type(source) ~= 'table' then return result end
    for key, value in pairs(source) do result[key] = value end
    return result
end

local function readInventory(src, callback)
    exports.vorp_inventory:getUserInventoryItems(src, function(items)
        callback(type(items) == 'table' and items or {})
    end)
end

local function readWeapons(src, callback)
    local completed = false
    local function done(weapons)
        if completed then return end
        completed = true
        callback(type(weapons) == 'table' and weapons or {})
    end
    local ok, result = pcall(function()
        return exports.vorp_inventory:getUserInventoryWeapons(src, done)
    end)
    if not ok then done({}) elseif type(result) == 'table' then done(result) end
end

local function readWeaponDropData(src, weaponId, raw, callback)
    local data = {
        name = tostring(raw.name or raw.weapon or ''),
        ammo = raw.ammo or raw.ammos,
        components = raw.components,
        comps = raw.comps,
        serial = raw.serial_number or raw.serial or '',
        label = raw.custom_label or raw.label or '',
        description = raw.custom_desc or raw.desc or ''
    }
    local requests = {}
    if data.ammo == nil then
        requests[#requests + 1] = {
            start = function(done) exports.vorp_inventory:getWeaponBullets(src, weaponId, done) end,
            assign = function(value) data.ammo = value end
        }
    end
    if data.components == nil or data.comps == nil then
        requests[#requests + 1] = {
            start = function(done) exports.vorp_inventory:getWeaponComponents(src, weaponId, done) end,
            assign = function(value)
                data.components = data.components or value
                data.comps = data.comps or value
            end
        }
    end
    local pending = #requests
    local delivered = false
    local function complete(force)
        if (pending <= 0 or force) and not delivered then
            delivered = true
            data.ammo = data.ammo or {}
            data.components = data.components or data.comps or {}
            data.comps = data.comps or data.components or {}
            callback(data)
        end
    end
    for _, request in ipairs(requests) do
        local settled = false
        local ok = pcall(function()
            request.start(function(value)
                if settled then return end
                settled = true
                request.assign(value)
                pending = pending - 1
                complete()
            end)
        end)
        if not ok and not settled then
            settled = true
            pending = pending - 1
        end
    end
    if #requests > 0 then SetTimeout(5000, function() complete(true) end) end
    complete()
end

local function normalizeItems(rawItems)
    local items = {}
    for _, raw in pairs(rawItems) do
        local id = tonumber(raw.id or raw.mainid)
        local name = raw.name or raw.item
        if id and name then
            local definition = getDefinition(name)
            local metadata = type(raw.metadata) == 'table' and raw.metadata or {}
            local saved = metadata.frontier_layout
            local count = math.max(1, tonumber(raw.count or raw.amount) or 1)
            local weight = tonumber(raw.weight) or tonumber(definition.weight) or 0
            items[#items + 1] = {
                id = id,
                name = name,
                label = raw.label or definition.label or name,
                description = raw.desc or raw.description or '',
                count = count,
                weight = weight,
                width = math.max(1, tonumber(definition.width) or 1),
                height = math.max(1, tonumber(definition.height) or 1),
                kind = definition.kind or 'supply',
                shape = definition.shape,
                image = itemImagePath(name, definition, false),
                equipmentSlot = definition.slot,
                storage = definition.storage,
                carryBonusKg = tonumber(definition.carryBonusKg) or 0,
                medical = type(definition.medical) == 'table',
                medicalEffect = type(definition.medical) == 'table' and definition.medical or nil,
                layout = type(saved) == 'table' and saved or nil,
                metadata = metadata
            }
        end
    end
    table.sort(items, function(a, b) return a.id < b.id end)
    return items
end

local function normalizeWeapons(rawWeapons, layouts)
    local items = {}
    for _, raw in pairs(rawWeapons) do
        local id = tonumber(raw.id or raw.weaponId or raw.weaponid)
        local name = tostring(raw.name or raw.weapon or ''):upper()
        local definition = Config.Weapons[name]
        if id and name ~= '' and definition then
            local saved = type(layouts) == 'table' and layouts[tostring(id)] or nil
            items[#items + 1] = {
                id = 'weapon:' .. tostring(id),
                weaponId = id,
                weapon = true,
                name = name,
                label = raw.custom_label or raw.label or definition.label or name,
                description = raw.custom_desc or raw.desc or definition.description or 'VORP firearm · drag to place in your pack.',
                count = 1,
                weight = tonumber(raw.weight) or tonumber(definition.weight) or 0,
                width = math.max(1, tonumber(definition.width) or 1),
                height = math.max(1, tonumber(definition.height) or 1),
                kind = 'weapon',
                shape = definition.shape,
                image = itemImagePath(name, definition, true),
                medical = false,
                layout = type(saved) == 'table' and saved or nil
            }
        end
    end
    table.sort(items, function(a, b) return a.weaponId < b.weaponId end)
    return items
end

local function combinedItems(rawItems, rawWeapons, state)
    local items = normalizeItems(rawItems)
    for _, weapon in ipairs(normalizeWeapons(rawWeapons or {}, state and state.weaponLayouts)) do
        items[#items + 1] = weapon
    end
    return items
end

local function dimensionsFor(items)
    local dimensions = {
        body = { width = Config.Containers.body.width, height = Config.Containers.body.height },
        pockets = { width = Config.Containers.pockets.width, height = Config.Containers.pockets.height }
    }
    local equipment = {}
    local containerLabels = {}
    local carryBonus = 0
    for _, item in ipairs(items) do
        local layout = item.layout
        if layout and layout.container == 'equipment' and item.equipmentSlot == layout.slot then
            equipment[layout.slot] = item.id
            carryBonus = carryBonus + item.carryBonusKg
            if item.storage and item.storage.container then
                dimensions[item.storage.container] = {
                    width = tonumber(item.storage.width) or 0,
                    height = tonumber(item.storage.height) or 0
                }
                containerLabels[item.storage.container] = item.storage.label or item.label
            end
        end
    end
    return dimensions, equipment, carryBonus, containerLabels
end

local function sizeFor(item, rotated)
    if rotated then return item.height, item.width end
    return item.width, item.height
end

local function fits(item, container, x, y, rotated, dimensions)
    local area = dimensions[container]
    if not area then return false end
    local width, height = sizeFor(item, rotated)
    return x >= 0 and y >= 0 and x + width <= area.width and y + height <= area.height
end

local function overlaps(item, container, x, y, rotated, other, otherLayout)
    if other.id == item.id or not otherLayout or otherLayout.container ~= container then return false end
    local width, height = sizeFor(item, rotated)
    local otherWidth, otherHeight = sizeFor(other, otherLayout.rotated == true)
    return x < otherLayout.x + otherWidth and x + width > otherLayout.x
        and y < otherLayout.y + otherHeight and y + height > otherLayout.y
end

local function canPlace(item, container, x, y, rotated, items, dimensions)
    if not fits(item, container, x, y, rotated, dimensions) then return false end
    for _, other in ipairs(items) do
        if overlaps(item, container, x, y, rotated, other, other.layout) then return false end
    end
    return true
end

local function layoutItems(items)
    -- Keep valid equipment placements first so their rig and backpack containers exist.
    local usedSlots = {}
    local savedLayouts = {}
    for _, item in ipairs(items) do
        local layout = item.layout
        if layout and layout.container == 'equipment' and item.equipmentSlot == layout.slot
            and not usedSlots[layout.slot] then
            usedSlots[layout.slot] = item.id
            layout.x, layout.y, layout.rotated = 0, 0, false
        else
            savedLayouts[item.id] = layout
            item.layout = nil
        end
    end

    local dimensions = dimensionsFor(items)
    -- Preserve saved grid locations only when they still fit and do not collide.
    for _, item in ipairs(items) do
        local saved = savedLayouts[item.id]
        if saved and saved.container and saved.container ~= 'equipment' and dimensions[saved.container] then
            local x, y = math.floor(tonumber(saved.x) or -1), math.floor(tonumber(saved.y) or -1)
            local rotated = saved.rotated == true
            if canPlace(item, saved.container, x, y, rotated, items, dimensions) then
                item.layout = { container = saved.container, x = x, y = y, rotated = rotated }
            end
        end
    end

    for _, item in ipairs(items) do
        if not item.layout then
            local preferred = getDefinition(item.name).preferred
            local candidates = { 'body', 'pockets', 'rig', 'backpack' }
            local known = { body = true, pockets = true, rig = true, backpack = true }
            for container in pairs(dimensions) do
                if not known[container] then candidates[#candidates + 1] = container end
            end
            if preferred then table.insert(candidates, 1, preferred) end
            local placed = false
            for _, container in ipairs(candidates) do
                if container and dimensions[container] and not placed then
                    local area = dimensions[container]
                    for y = 0, area.height - 1 do
                        for x = 0, area.width - 1 do
                            if canPlace(item, container, x, y, false, items, dimensions) then
                                item.layout = { container = container, x = x, y = y, rotated = false }
                                placed = true
                                break
                            end
                        end
                        if placed then break end
                    end
                end
            end
            if not placed then
                item.layout = { container = 'overflow', x = 0, y = 0, rotated = false }
            end
        end
        -- Occupancy helpers read the normalized layout on every later placement.
    end
    dimensions = dimensionsFor(items)
    return dimensions
end

local function publicItem(item)
    local layout = item.layout or {}
    return {
        id = item.id,
        name = item.name,
        label = item.label,
        description = item.description,
        count = item.count,
        weight = item.weight,
        width = item.width,
        height = item.height,
        kind = item.kind,
        shape = item.shape,
        image = item.image,
        weapon = item.weapon == true,
        equipmentSlot = item.equipmentSlot,
        medical = item.medical,
        medicalEffect = item.medicalEffect,
        container = layout.container,
        slot = layout.slot,
        x = tonumber(layout.x) or 0,
        y = tonumber(layout.y) or 0,
        rotated = layout.rotated == true
    }
end

local function buildSnapshot(src, state, rawItems, rawWeapons)
    local items = combinedItems(rawItems, rawWeapons, state)
    local dimensions = layoutItems(items)
    local _, _, carryBonus, containerLabels = dimensionsFor(items)
    local equipment, weight = {}, 0
    for _, item in ipairs(items) do
        local layout = item.layout
        if layout and layout.container == 'equipment' then
            equipment[layout.slot] = item.id
        end
        weight = weight + item.weight * item.count
    end
    local resultItems = {}
    for _, item in ipairs(items) do resultItems[#resultItems + 1] = publicItem(item) end
    return {
        items = resultItems,
        dimensions = dimensions,
        containerLabels = containerLabels,
        equipment = equipment,
        body = state.body,
        quickSlots = state.quickSlots,
        weight = weight,
        maxWeight = Config.BaseWeightLimitKg + carryBonus,
        weightUnit = Config.WeightDisplayUnit,
        weightDisplayFactor = Config.WeightDisplayFactor,
        weightBands = {
            warnAtPercent = tonumber(Config.WeightBands and Config.WeightBands.WarnAtPercent) or 85,
            immobileAtPercent = tonumber(Config.WeightBands and Config.WeightBands.ImmobileAtPercent) or 100
        },
        equipmentSlots = Config.EquipmentSlots,
        equipmentGrid = Config.EquipmentGrid or { columns = 3, rows = 3 },
        bodyParts = Config.BodyParts,
        containers = Config.Containers
    }
end

local function sendSnapshot(src)
    CreateThread(function()
        ensureMedicalState(src, function(state)
            if not state then return notify(src, 'Character data is not ready yet.') end
            readInventory(src, function(rawItems)
                readWeapons(src, function(rawWeapons)
                    local payload = buildSnapshot(src, state, rawItems, rawWeapons)
                    TriggerClientEvent(RESOURCE .. ':client:state', src, payload)
                end)
            end)
        end)
    end)
end

local function findRawItem(rawItems, itemId)
    for _, item in pairs(rawItems) do
        if tonumber(item.id or item.mainid) == tonumber(itemId) then return item end
    end
    return nil
end

local function findRawWeapon(rawWeapons, weaponId)
    for _, weapon in pairs(rawWeapons) do
        if tonumber(weapon.id or weapon.weaponId or weapon.weaponid) == tonumber(weaponId) then return weapon end
    end
    return nil
end

local function exchangeDistance(sourceId, targetId)
    local sourcePed, targetPed = GetPlayerPed(sourceId), GetPlayerPed(targetId)
    if sourcePed == 0 or targetPed == 0 then return math.huge end
    return #(GetEntityCoords(sourcePed) - GetEntityCoords(targetPed))
end

local function sendNearbyPlayers(src)
    local settings = Config.PlayerActions or {}
    local maxDistance = tonumber(settings.MaxGiveDistance) or 3.0
    local sourcePed = GetPlayerPed(src)
    if sourcePed == 0 then return TriggerClientEvent(RESOURCE .. ':client:nearbyPlayers', src, {}) end
    local origin = GetEntityCoords(sourcePed)
    local players = {}
    for _, playerId in ipairs(GetPlayers()) do
        local target = tonumber(playerId)
        if target and target ~= src then
            local targetPed = GetPlayerPed(target)
            if targetPed ~= 0 and #(origin - GetEntityCoords(targetPed)) <= maxDistance then
                local character = getCharacter(target)
                local label = character and ((tostring(character.firstname or '') .. ' ' .. tostring(character.lastname or '')):gsub('^%s*(.-)%s*$', '%1')) or ''
                if label == '' then label = GetPlayerName(target) or ('Traveler %d'):format(target) end
                players[#players + 1] = { id = target, name = label }
            end
        end
    end
    table.sort(players, function(a, b) return tostring(a.name):lower() < tostring(b.name):lower() end)
    TriggerClientEvent(RESOURCE .. ':client:nearbyPlayers', src, players)
end

local function notifyExchange(src, target, message)
    notify(src, message)
    if target and tonumber(target) then notify(tonumber(target), message) end
end

local function setExchangeLock(src, locked)
    playerActionLocks[src] = locked and true or nil
    actionLocks[src] = locked and true or nil
end

local function validNearbyTarget(src, target)
    target = tonumber(target)
    if not target or target == src or not GetPlayerName(target) then return nil end
    local distance = exchangeDistance(src, target)
    if distance > (tonumber(Config.PlayerActions and Config.PlayerActions.MaxGiveDistance) or 3.0) then return nil end
    return target
end

local function sendWorldDrops(src)
    local ped = GetPlayerPed(src)
    if ped == 0 then return end
    local origin = GetEntityCoords(ped)
    local radius = tonumber(Config.PlayerActions and Config.PlayerActions.DropVisibleDistance) or 14.0
    local drops = MySQL.query.await('SELECT `id`, `drop_type`, `item_label`, `amount`, `currency_type`, `x`, `y`, `z` FROM `arachnid_world_drops` WHERE `expires_at` > ? ORDER BY `id` DESC LIMIT 200', { os.time() }) or {}
    local nearby = {}
    for _, drop in ipairs(drops) do
        local x, y, z = tonumber(drop.x) or 0, tonumber(drop.y) or 0, tonumber(drop.z) or 0
        if #(origin - vector3(x, y, z)) <= radius then
            local label = drop.item_label or 'GOODS'
            if drop.drop_type == 'currency' then
                label = ({ [0] = 'CASH', [1] = 'GOLD', [2] = 'TRADE TOKENS' })[tonumber(drop.currency_type) or 0] or 'CURRENCY'
            end
            nearby[#nearby + 1] = {
                id = tonumber(drop.id), type = drop.drop_type, label = label,
                amount = tonumber(drop.amount) or 0, x = x, y = y, z = z
            }
        end
    end
    TriggerClientEvent(RESOURCE .. ':client:worldDrops', src, nearby)
end

local function validateWholeLayout(items, skipWeightCheck)
    local dimensions, slots, carryBonus = dimensionsFor(items)
    local weight = 0
    for _, item in ipairs(items) do
        weight = weight + item.weight * item.count
        local layout = item.layout
        if not layout then return false, 'An item has no inventory location.' end
        if layout.container == 'equipment' then
            if not item.equipmentSlot or item.equipmentSlot ~= layout.slot then
                return false, 'That item does not fit this equipment slot.'
            end
            if slots[layout.slot] and slots[layout.slot] ~= item.id then
                return false, 'That equipment slot is already occupied.'
            end
            slots[layout.slot] = item.id
        elseif layout.container == 'overflow' then
            -- Existing items beyond the packed grid remain visible until the player moves them.
        elseif not fits(item, layout.container, tonumber(layout.x) or -1, tonumber(layout.y) or -1, layout.rotated == true, dimensions) then
            return false, 'That container does not have enough free slots.'
        end
    end
    for index, item in ipairs(items) do
        local layout = item.layout
        if layout.container ~= 'equipment' and layout.container ~= 'overflow' then
            for otherIndex = index + 1, #items do
                local other = items[otherIndex]
                if overlaps(item, layout.container, layout.x, layout.y, layout.rotated, other, other.layout) then
                    return false, 'Those items overlap.'
                end
            end
        end
    end
    if not skipWeightCheck and weight > Config.BaseWeightLimitKg + carryBonus then
        return false, 'That load exceeds your equipped carry limit.'
    end
    return true
end

local function saveItemLayout(src, rawItem, layout, callback)
    local metadata = copyTable(rawItem.metadata)
    metadata.frontier_layout = layout
    local itemId = tonumber(rawItem.id or rawItem.mainid)
    local amount = math.max(1, tonumber(rawItem.count or rawItem.amount) or 1)
    exports.vorp_inventory:setItemMetadata(src, itemId, metadata, amount, function(success)
        callback(success == true)
    end)
end

local function moveItem(src, request)
    local function reject(message)
        actionLocks[src] = nil
        notify(src, message)
    end
    if type(request) ~= 'table' then return reject('Invalid move request.') end
    local requestedId = tostring(request.id or '')
    local weaponId = tonumber(requestedId:match('^weapon:(%d+)$'))
    local itemId = tonumber(request.id)
    if not itemId and not weaponId then return reject('Item could not be found.') end
    local target
    if request.container == 'equipment' then
        local slot = tostring(request.slot or '')
        for _, entry in ipairs(Config.EquipmentSlots) do
            if entry.id == slot then target = { container = 'equipment', slot = slot, x = 0, y = 0, rotated = false } end
        end
    else
        local customContainer = false
        for _, definition in pairs(Config.Items) do
            if definition.storage and definition.storage.container == request.container then
                customContainer = true
                break
            end
        end
        if Config.Containers[request.container] or request.container == 'rig' or request.container == 'backpack' or customContainer then
            target = {
                container = request.container,
                x = math.floor(tonumber(request.x) or -1),
                y = math.floor(tonumber(request.y) or -1),
                rotated = request.rotated == true
            }
        end
    end
    if not target then return reject('That is not a valid inventory slot.') end

    readInventory(src, function(rawItems)
        readWeapons(src, function(rawWeapons)
            ensureMedicalState(src, function(state, characterId)
                if not state then return reject('Character data is not ready yet.') end
                local rawItem = itemId and findRawItem(rawItems, itemId) or nil
                local items = combinedItems(rawItems, rawWeapons, state)
                local moving
                for _, item in ipairs(items) do
                    if tostring(item.id) == requestedId then moving = item break end
                end
                if not moving or (itemId and not rawItem) then return reject('That item is no longer in your VORP inventory.') end
                moving.layout = target
                local unlocked = dimensionsFor(items)
                for _, carried in ipairs(items) do
                    local layout = carried.layout
                    if layout and layout.container ~= 'equipment' and layout.container ~= 'overflow'
                        and not unlocked[layout.container] then
                        return reject('Empty that clothing or gear storage before taking it off.')
                    end
                end
                local valid, reason = validateWholeLayout(items)
                if not valid then return reject(reason) end

                if moving.weapon then
                    local current = getCharacter(src)
                    if not current or tostring(current.charIdentifier) ~= tostring(characterId) then return reject('Your character changed before the move was saved.') end
                    state.weaponLayouts[tostring(weaponId)] = target
                    persistMedical(characterId, state)
                    actionLocks[src] = nil
                    sendSnapshot(src)
                    return
                end

                saveItemLayout(src, rawItem, target, function(success)
                    if not success then
                        reject('VORP could not save that slot change.')
                        return
                    end
                    actionLocks[src] = nil
                    sendSnapshot(src)
                end)
            end)
        end)
    end)
end

local function organizeInventory(src)
    local function reject(message)
        actionLocks[src] = nil
        notify(src, message)
    end

    readInventory(src, function(rawItems)
        readWeapons(src, function(rawWeapons)
            ensureMedicalState(src, function(state, characterId)
                if not state then return reject('Character data is not ready yet.') end
                local items = combinedItems(rawItems, rawWeapons, state)
                if #items == 0 then return reject('There are no goods to organize.') end

                for _, item in ipairs(items) do
                    local layout = item.layout
                    local equipped = layout and layout.container == 'equipment' and item.equipmentSlot == layout.slot
                    if not equipped then item.layout = nil end
                end

                layoutItems(items)
                local valid, reason = validateWholeLayout(items, true)
                if not valid then return reject(reason) end

                local function saveNext(index)
                    local item = items[index]
                    if not item then
                        persistMedical(characterId, state)
                        actionLocks[src] = nil
                        notify(src, 'Your carried goods have been organized.')
                        sendSnapshot(src)
                        return
                    end
                    if item.weapon then
                        state.weaponLayouts[tostring(item.weaponId)] = item.layout
                        SetTimeout(0, function() saveNext(index + 1) end)
                        return
                    end
                    local rawItem = findRawItem(rawItems, item.id)
                    if not rawItem then return reject('An item changed while the pack was being organized.') end
                    saveItemLayout(src, rawItem, item.layout, function(success)
                        if not success then return reject('VORP could not save the organized pack.') end
                        SetTimeout(0, function() saveNext(index + 1) end)
                    end)
                end

                saveNext(1)
            end)
        end
        )
    end)
end

local function saveState(src, state, characterId)
    local character = getCharacter(src)
    local currentId = character and tostring(character.charIdentifier)
    if characterId and currentId == characterId then
        persistMedical(characterId, state)
    end
end

local function useMedicalItem(src, request)
    local function reject(message)
        actionLocks[src] = nil
        notify(src, message)
    end
    if type(request) ~= 'table' then return reject('Invalid treatment request.') end
    local itemId = tonumber(request.id)
    local bodyPart = tostring(request.part or '')
    if not itemId or not partIds[bodyPart] then return reject('Choose a valid item and body part.') end
    readInventory(src, function(rawItems)
        local rawItem = findRawItem(rawItems, itemId)
        if not rawItem then return reject('That medical item is no longer available.') end
        local definition = getDefinition(rawItem.name or rawItem.item)
        local effect = definition.medical
        if type(effect) ~= 'table' then return reject('That item has no medical use.') end
        local state = medicalStates[src] and medicalStates[src].state
        local characterId = medicalStates[src] and medicalStates[src].characterId
        if not state then return reject('Medical records are still loading.') end
        local part = state.body[bodyPart]
        local useful = (effect.heal and part.hp < 100)
            or (effect.stopBleed and part.bleed)
            or (effect.clearFracture and part.fracture)
            or (effect.clearPain and part.pain)
            or (effect.clearInfection and part.infection)
        if not useful then return reject('That treatment is not needed on the selected area.') end

        local subOk, subError = pcall(function()
            exports.vorp_inventory:subItemById(src, itemId, function(removed)
                if removed ~= true then
                    actionLocks[src] = nil
                    notify(src, 'VORP could not consume that item.')
                    return
                end

                if effect.heal then part.hp = math.min(100, part.hp + tonumber(effect.heal)) end
                if effect.stopBleed then part.bleed = false end
                if effect.clearFracture then part.fracture = false end
                if effect.clearPain then part.pain = false end
                if effect.clearInfection then part.infection = false end
                saveState(src, state, characterId)
                actionLocks[src] = nil
                notify(src, (definition.label or rawItem.label or rawItem.name) .. ' applied to ' .. bodyPartLabel(bodyPart) .. '.')
                sendSnapshot(src)
            end, false, 1)
        end)
        if not subOk then
            actionLocks[src] = nil
            notify(src, 'This resource needs a VORP Inventory version with subItemById support.')
            print(('^1[%s] VORP subItemById failed: %s^7'):format(RESOURCE, tostring(subError)))
        end
    end)
end

RegisterNetEvent(RESOURCE .. ':server:requestState', function()
    local src = source
    sendSnapshot(src)
end)

RegisterNetEvent(RESOURCE .. ':server:requestNearbyPlayers', function()
    local src = source
    if Config.PlayerActions and Config.PlayerActions.Enabled == false then
        return TriggerClientEvent(RESOURCE .. ':client:nearbyPlayers', src, {})
    end
    sendNearbyPlayers(src)
end)

RegisterNetEvent(RESOURCE .. ':server:requestWorldDrops', function()
    local src = source
    if Config.PlayerActions and Config.PlayerActions.Enabled ~= false then sendWorldDrops(src) end
end)

RegisterNetEvent(RESOURCE .. ':server:itemAction', function(request)
    local src = source
    local settings = Config.PlayerActions or {}
    if settings.Enabled == false then return notify(src, 'Player exchanges are disabled.') end
    if type(request) ~= 'table' or playerActionLocks[src] or actionLocks[src] then return end
    local action = tostring(request.action or '')
    if action ~= 'give' and action ~= 'drop' then return notify(src, 'Choose whether to give or drop the item.') end
    local amount = math.floor(tonumber(request.amount) or 0)
    local maxAmount = math.max(1, tonumber(settings.MaxTransferAmount) or 10000)
    if amount < 1 or amount > maxAmount then return notify(src, 'Choose a valid quantity.') end
    local requestId = tostring(request.id or '')
    local weaponId = tonumber(requestId:match('^weapon:(%d+)$'))
    if weaponId then
        if action == 'drop' then
            setExchangeLock(src, true)
            readWeapons(src, function(rawWeapons)
                local raw = findRawWeapon(rawWeapons, weaponId)
                if not raw then setExchangeLock(src, false) return notify(src, 'That firearm is no longer in your loadout.') end
                readWeaponDropData(src, weaponId, raw, function(weaponData)
                if weaponData.name == '' then setExchangeLock(src, false) return notify(src, 'That firearm could not be identified.') end
                local ped = GetPlayerPed(src)
                if ped == 0 then setExchangeLock(src, false) return notify(src, 'Your character is not ready.') end
                local coords = GetEntityCoords(ped)
                local character = getCharacter(src)
                local expiresAt = os.time() + math.max(1, tonumber(settings.DropLifetimeMinutes) or 60) * 60
                local finished = false
                local function finish(message, success)
                    if finished then return end
                    finished = true
                    setExchangeLock(src, false)
                    if message then notify(src, message) end
                    if success then sendSnapshot(src); TriggerClientEvent(RESOURCE .. ':client:worldDropsChanged', -1) end
                end
                local function returnWeapon(message)
                    local restored, restoreError = pcall(function()
                        exports.vorp_inventory:createWeapon(src, weaponData.name, weaponData.ammo, weaponData.components, weaponData.comps, function()
                            finish(message)
                            sendSnapshot(src)
                        end, nil, weaponData.serial, weaponData.label, weaponData.description)
                    end)
                    if not restored then
                        finish('The firearm could not be dropped or returned. Contact an administrator.')
                        print(('^1[%s] VORP weapon restore failed: %s^7'):format(RESOURCE, tostring(restoreError)))
                    end
                end
                local removeOk, removeError = pcall(function()
                    exports.vorp_inventory:subWeapon(src, weaponId, function(removed)
                        if removed ~= true then return finish('VORP could not remove that firearm.') end
                        local deleteOk, deleteError = pcall(function()
                            exports.vorp_inventory:deleteWeapon(src, weaponId, function(deleted)
                                if deleted ~= true then return returnWeapon('The firearm could not be dropped; it was returned to your loadout.') end
                                local insertOk, dropId = pcall(function()
                                    return MySQL.insert.await([[INSERT INTO `arachnid_world_drops`
                                        (`drop_type`, `owner_identifier`, `item_name`, `item_label`, `amount`, `weapon_data`, `x`, `y`, `z`, `expires_at`)
                                        VALUES ('weapon', ?, ?, ?, 1, ?, ?, ?, ?, ?)]], {
                                        tostring(character and character.charIdentifier or ''), weaponData.name,
                                        weaponData.label ~= '' and weaponData.label or weaponData.name, json.encode(weaponData),
                                        coords.x, coords.y, coords.z, expiresAt
                                    })
                                end)
                                if not insertOk or not dropId then return returnWeapon('The firearm could not be placed on the ground; it was returned to your loadout.') end
                                finish(('Dropped %s. Anyone nearby can pick it up.'):format(weaponData.label ~= '' and weaponData.label or weaponData.name), true)
                            end)
                        end)
                        if not deleteOk then
                            print(('^1[%s] VORP deleteWeapon failed during drop: %s^7'):format(RESOURCE, tostring(deleteError)))
                            return returnWeapon('The firearm could not be dropped; it was returned to your loadout.')
                        end
                    end)
                end)
                if not removeOk then
                    setExchangeLock(src, false)
                    print(('^1[%s] VORP weapon drop failed: %s^7'):format(RESOURCE, tostring(removeError)))
                    return notify(src, 'This VORP Inventory build could not drop that firearm.')
                end
                end)
            end)
            return
        end
        local target = validNearbyTarget(src, request.target)
        if not target then return notify(src, 'Choose a player within 3 meters.') end
        if playerActionLocks[target] or actionLocks[target] then return notify(src, 'That traveler is busy with another exchange.') end
        setExchangeLock(src, true)
        setExchangeLock(target, true)
        readWeapons(src, function(rawWeapons)
            local raw = findRawWeapon(rawWeapons, weaponId)
            if not raw then
                setExchangeLock(src, false)
                setExchangeLock(target, false)
                return notify(src, 'That firearm is no longer in your loadout.')
            end
            local carryCalled = false
            local checkOk, checkError = pcall(function()
                exports.vorp_inventory:canCarryWeapons(target, 1, function(canCarry)
                    if carryCalled then return end
                    carryCalled = true
                    if not validNearbyTarget(src, target) then
                        setExchangeLock(src, false)
                        setExchangeLock(target, false)
                        return notify(src, 'The recipient moved out of reach.')
                    end
                    if not canCarry then
                        setExchangeLock(src, false)
                        setExchangeLock(target, false)
                        return notifyExchange(src, target, 'The recipient cannot carry another firearm.')
                    end
                    local giveCalled = false
                    local ok, giveError = pcall(function()
                        exports.vorp_inventory:giveWeapon(src, weaponId, target, function(success)
                            if giveCalled then return end
                            giveCalled = true
                            setExchangeLock(src, false)
                            setExchangeLock(target, false)
                            if success ~= true then return notifyExchange(src, target, 'VORP could not transfer that firearm.') end
                            notifyExchange(src, target, 'Firearm transferred.')
                            sendSnapshot(src)
                            sendSnapshot(target)
                        end)
                    end)
                    if not ok then
                        setExchangeLock(src, false)
                        setExchangeLock(target, false)
                        return notifyExchange(src, target, 'This VORP Inventory build could not transfer that firearm.')
                    end
                end, raw.name or raw.weapon)
            end)
            if not checkOk then
                setExchangeLock(src, false)
                setExchangeLock(target, false)
                print(('^1[%s] VORP canCarryWeapons failed during give: %s^7'):format(RESOURCE, tostring(checkError)))
                notify(src, 'This VORP Inventory build could not check firearm capacity.')
            end
        end)
        return
    end

    local itemId = tonumber(requestId)
    if not itemId then return notify(src, 'That item could not be found.') end
    if playerActionLocks[src] or actionLocks[src] then return end
    setExchangeLock(src, true)
    readInventory(src, function(rawItems)
        local raw = findRawItem(rawItems, itemId)
        if not raw then setExchangeLock(src, false) return notify(src, 'That item is no longer in your pack.') end
        local name = tostring(raw.name or raw.item or '')
        local owned = math.max(1, tonumber(raw.count or raw.amount) or 1)
        if name == '' or amount > owned then setExchangeLock(src, false) return notify(src, 'You do not have that quantity.') end
        local target
        if action == 'give' then
            target = validNearbyTarget(src, request.target)
            if not target then setExchangeLock(src, false) return notify(src, 'Choose a player within 3 meters.') end
            if playerActionLocks[target] or actionLocks[target] then setExchangeLock(src, false) return notify(src, 'That traveler is busy with another exchange.') end
            setExchangeLock(target, true)
        end
        local finished = false
        local function finish(message, success)
            if finished then return end
            finished = true
            setExchangeLock(src, false)
            if target then setExchangeLock(target, false) end
            if message then notifyExchange(src, target, message) end
            if success then
                sendSnapshot(src)
                if target then sendSnapshot(target) end
                TriggerClientEvent(RESOURCE .. ':client:worldDropsChanged', -1)
            end
        end
        local metadata = copyTable(raw.metadata)
        metadata.frontier_layout = nil
        if action == 'give' then
            local carryCalled = false
            local checkOk, checkError = pcall(function()
                exports.vorp_inventory:canCarryItem(target, name, amount, function(canCarry)
                    if carryCalled then return end
                    carryCalled = true
                    if not validNearbyTarget(src, target) then return finish('The recipient moved out of reach.') end
                    if not canCarry then return finish('The recipient does not have enough room.') end
                    local removeOk, removeError = pcall(function()
                        exports.vorp_inventory:subItemById(src, itemId, function(removed)
                            if removed ~= true then return finish('VORP could not remove that item from your pack.') end
                            local addOk, addError = pcall(function()
                                exports.vorp_inventory:addItem(target, name, amount, metadata, function(added)
                                    if added then return finish(('Gave %d × %s.'):format(amount, raw.label or name), true) end
                                    exports.vorp_inventory:addItem(src, name, amount, metadata, function()
                                        finish('The recipient could not receive the item; it was returned to you.')
                                    end)
                                end)
                            end)
                            if not addOk then
                                exports.vorp_inventory:addItem(src, name, amount, metadata, function() finish('The transfer failed; the item was returned to you.') end)
                                print(('^1[%s] VORP addItem failed during give: %s^7'):format(RESOURCE, tostring(addError)))
                            end
                        end, false, amount)
                    end)
                    if not removeOk then finish('This VORP Inventory build could not transfer that item.') print(('^1[%s] VORP subItemById failed during give: %s^7'):format(RESOURCE, tostring(removeError))) end
                end)
            end)
            if not checkOk then finish('This VORP Inventory build could not check the recipient’s capacity.') print(('^1[%s] VORP canCarryItem failed during give: %s^7'):format(RESOURCE, tostring(checkError))) end
            return
        end

        local ped = GetPlayerPed(src)
        if ped == 0 then return finish('Your character is not ready.') end
        local coords = GetEntityCoords(ped)
        local expiresAt = os.time() + math.max(1, tonumber(settings.DropLifetimeMinutes) or 60) * 60
        local removedOk, removedError = pcall(function()
            exports.vorp_inventory:subItemById(src, itemId, function(removed)
                if removed ~= true then return finish('VORP could not remove that item from your pack.') end
                local insertOk, dropId = pcall(function()
                    return MySQL.insert.await([[INSERT INTO `arachnid_world_drops`
                        (`drop_type`, `owner_identifier`, `item_name`, `item_label`, `amount`, `metadata`, `x`, `y`, `z`, `expires_at`)
                        VALUES ('item', ?, ?, ?, ?, ?, ?, ?, ?, ?)]], {
                        tostring(getCharacter(src) and getCharacter(src).charIdentifier or ''), name,
                        raw.label or getDefinition(name).label or name, amount, json.encode(metadata),
                        coords.x, coords.y, coords.z, expiresAt
                    })
                end)
                if not insertOk or not dropId then
                    exports.vorp_inventory:addItem(src, name, amount, metadata, function() finish('The drop could not be saved; the item was returned to your pack.') end)
                    return
                end
                finish(('Dropped %d × %s. Anyone nearby can pick it up.'):format(amount, raw.label or name), true)
            end, false, amount)
        end)
        if not removedOk then
            finish('This VORP Inventory build could not drop that stack.')
            print(('^1[%s] VORP subItemById failed during ground drop: %s^7'):format(RESOURCE, tostring(removedError)))
        end
    end)
end)

RegisterNetEvent(RESOURCE .. ':server:moneyAction', function(request)
    local src = source
    local settings = Config.PlayerActions or {}
    if settings.Enabled == false then return notify(src, 'Player exchanges are disabled.') end
    if type(request) ~= 'table' or playerActionLocks[src] or actionLocks[src] then return end
    local action = tostring(request.action or '')
    local currency = math.floor(tonumber(request.currency) or 0)
    local amount = math.floor(tonumber(request.amount) or 0)
    local maxAmount = math.max(1, tonumber(settings.MaxTransferAmount) or 10000)
    if (action ~= 'give' and action ~= 'drop') or currency < 0 or currency > 2 or amount < 1 or amount > maxAmount then
        return notify(src, 'Choose a valid currency and amount.')
    end
    local character = getCharacter(src)
    if not character then return notify(src, 'Character data is not ready yet.') end
    local fields = { [0] = 'money', [1] = 'gold', [2] = 'rol' }
    local labels = { [0] = 'cash dollars', [1] = 'gold', [2] = 'trade tokens' }
    if (tonumber(character[fields[currency]]) or 0) < amount then return notify(src, 'You do not have that much currency.') end
    local target
    if action == 'give' then
        target = validNearbyTarget(src, request.target)
        if not target then return notify(src, 'Choose a player within 3 meters.') end
        if playerActionLocks[target] or actionLocks[target] then return notify(src, 'That traveler is busy with another exchange.') end
    end
    setExchangeLock(src, true)
    if target then setExchangeLock(target, true) end
    local finished = false
    local function finish(message, success)
        if finished then return end
        finished = true
        setExchangeLock(src, false)
        if target then setExchangeLock(target, false) end
        if message then notifyExchange(src, target, message) end
        if success then sendSnapshot(src); if target then sendSnapshot(target) end end
    end
    if action == 'give' then
        local recipient = getCharacter(target)
        if not recipient then return finish('The recipient character is not ready.') end
        local ok, err = pcall(function()
            character.removeCurrency(currency, amount)
            recipient.addCurrency(currency, amount)
        end)
        if not ok then
            pcall(function() character.addCurrency(currency, amount) end)
            print(('^1[%s] Currency transfer failed: %s^7'):format(RESOURCE, tostring(err)))
            return finish('The currency transfer failed.')
        end
        return finish(('Transferred %d %s.'):format(amount, labels[currency]), true)
    end

    local ped = GetPlayerPed(src)
    if ped == 0 then return finish('Your character is not ready.') end
    local coords = GetEntityCoords(ped)
    local expiresAt = os.time() + math.max(1, tonumber(settings.DropLifetimeMinutes) or 60) * 60
    local ok, err = pcall(function()
        character.removeCurrency(currency, amount)
        local inserted = MySQL.insert.await([[INSERT INTO `arachnid_world_drops`
            (`drop_type`, `owner_identifier`, `item_label`, `amount`, `currency_type`, `x`, `y`, `z`, `expires_at`)
            VALUES ('currency', ?, ?, ?, ?, ?, ?, ?, ?)]], {
            tostring(character.charIdentifier or ''), labels[currency], amount, currency,
            coords.x, coords.y, coords.z, expiresAt
        })
        if not inserted then error('world drop insert returned no id') end
    end)
    if not ok then
        pcall(function() character.addCurrency(currency, amount) end)
        print(('^1[%s] Currency ground drop failed: %s^7'):format(RESOURCE, tostring(err)))
        return finish('The currency drop failed; your money was returned.')
    end
    TriggerClientEvent(RESOURCE .. ':client:worldDropsChanged', -1)
    return finish(('Dropped %d %s. Anyone nearby can pick it up.'):format(amount, labels[currency]), true)
end)

RegisterNetEvent(RESOURCE .. ':server:pickupWorldDrop', function(dropId)
    local src = source
    local settings = Config.PlayerActions or {}
    local id = tonumber(dropId)
    if settings.Enabled == false or not id or worldDropLocks[id] then return end
    local row = MySQL.single.await('SELECT * FROM `arachnid_world_drops` WHERE `id` = ? AND `expires_at` > ?', { id, os.time() })
    if not row then return notify(src, 'That ground drop is no longer here.') end
    local ped = GetPlayerPed(src)
    if ped == 0 then return end
    local coords = GetEntityCoords(ped)
    local dropCoords = vector3(tonumber(row.x) or 0, tonumber(row.y) or 0, tonumber(row.z) or 0)
    if #(coords - dropCoords) > (tonumber(settings.DropPickupDistance) or 1.8) + 0.35 then return notify(src, 'Move closer to pick that up.') end
    if playerActionLocks[src] or actionLocks[src] then return notify(src, 'Finish your current exchange first.') end
    worldDropLocks[id] = true
    setExchangeLock(src, true)
    local finished = false
    local function finish(message, success)
        if finished then return end
        finished = true
        worldDropLocks[id] = nil
        setExchangeLock(src, false)
        if message then notify(src, message) end
        if success then sendSnapshot(src); TriggerClientEvent(RESOURCE .. ':client:worldDropsChanged', -1) end
    end
    local function claimDrop(callback)
        local affected = MySQL.update.await('DELETE FROM `arachnid_world_drops` WHERE `id` = ? AND `expires_at` > ?', { id, os.time() })
        affected = type(affected) == 'table' and tonumber(affected.affectedRows) or tonumber(affected)
        if not affected or affected < 1 then return finish('Someone else picked that up first.') end
        callback()
    end
    if row.drop_type == 'currency' then
        local character = getCharacter(src)
        local currency = tonumber(row.currency_type) or 0
        if not character or currency < 0 or currency > 2 then return finish('Character data is not ready yet.') end
        claimDrop(function()
            local labels = { [0] = 'cash dollars', [1] = 'gold', [2] = 'trade tokens' }
            local ok, err = pcall(function() character.addCurrency(currency, tonumber(row.amount) or 0) end)
            if not ok then
                MySQL.insert.await([[INSERT INTO `arachnid_world_drops`
                    (`drop_type`, `owner_identifier`, `item_label`, `amount`, `currency_type`, `x`, `y`, `z`, `expires_at`)
                    VALUES ('currency', ?, ?, ?, ?, ?, ?, ?, ?)]], {
                    tostring(row.owner_identifier or ''), row.item_label, tonumber(row.amount) or 0,
                    currency, row.x, row.y, row.z, tonumber(row.expires_at) or os.time() + 60
                })
                print(('^1[%s] Currency pickup failed: %s^7'):format(RESOURCE, tostring(err)))
                return finish('Currency could not be added; it remains on the ground.')
            end
            finish(('Picked up %d %s.'):format(tonumber(row.amount) or 0, labels[currency] or 'currency'), true)
        end)
        return
    end
    if row.drop_type == 'weapon' then
        local weaponData = row.weapon_data and json.decode(row.weapon_data) or nil
        if type(weaponData) ~= 'table' or not weaponData.name then return finish('That firearm drop is invalid.') end
        local function restoreWeaponDrop(message)
            MySQL.insert.await([[INSERT INTO `arachnid_world_drops`
                (`drop_type`, `owner_identifier`, `item_name`, `item_label`, `amount`, `weapon_data`, `x`, `y`, `z`, `expires_at`)
                VALUES ('weapon', ?, ?, ?, 1, ?, ?, ?, ?, ?)]], {
                tostring(row.owner_identifier or ''), weaponData.name, row.item_label or weaponData.name,
                row.weapon_data, row.x, row.y, row.z, tonumber(row.expires_at) or os.time() + 60
            })
            finish(message)
        end
        exports.vorp_inventory:canCarryWeapons(src, 1, function(canCarry)
            if not canCarry then return finish('Your VORP loadout cannot carry another firearm.') end
            claimDrop(function()
                local createOk, createError = pcall(function()
                    exports.vorp_inventory:createWeapon(src, weaponData.name, weaponData.ammo or {}, weaponData.components or {}, weaponData.comps or {}, function(result)
                        if result then
                            finish(('Picked up %s.'):format(row.item_label or weaponData.name), true)
                        else
                            restoreWeaponDrop('The firearm could not be added; it remains on the ground.')
                        end
                    end, nil, weaponData.serial, weaponData.label, weaponData.description)
                end)
                if not createOk then
                    restoreWeaponDrop('The firearm could not be added; it remains on the ground.')
                    print(('^1[%s] VORP createWeapon failed during pickup: %s^7'):format(RESOURCE, tostring(createError)))
                end
            end)
        end, weaponData.name)
        return
    end
    if row.drop_type ~= 'item' or not row.item_name then return finish('That ground drop is invalid.') end
    exports.vorp_inventory:canCarryItem(src, row.item_name, tonumber(row.amount) or 1, function(canCarry)
        if not canCarry then return finish('Your VORP pack cannot carry that item.') end
        claimDrop(function()
            local metadata = row.metadata and json.decode(row.metadata) or {}
            local added = false
            local addOk, addError = pcall(function()
                exports.vorp_inventory:addItem(src, row.item_name, tonumber(row.amount) or 1, metadata, function(result)
                    added = true
                    if result then
                        finish(('Picked up %s ×%s.'):format(row.item_label or row.item_name, row.amount), true)
                    else
                        MySQL.insert.await([[INSERT INTO `arachnid_world_drops`
                            (`drop_type`, `owner_identifier`, `item_name`, `item_label`, `amount`, `metadata`, `x`, `y`, `z`, `expires_at`)
                            VALUES ('item', ?, ?, ?, ?, ?, ?, ?, ?, ?)]], {
                            tostring(row.owner_identifier or ''), row.item_name, row.item_label,
                            tonumber(row.amount) or 1, row.metadata, row.x, row.y, row.z, tonumber(row.expires_at) or os.time() + 60
                        })
                        finish('The item could not be added; it remains on the ground.')
                    end
                end)
            end)
            if not addOk then
                MySQL.insert.await([[INSERT INTO `arachnid_world_drops`
                    (`drop_type`, `owner_identifier`, `item_name`, `item_label`, `amount`, `metadata`, `x`, `y`, `z`, `expires_at`)
                    VALUES ('item', ?, ?, ?, ?, ?, ?, ?, ?, ?)]], {
                    tostring(row.owner_identifier or ''), row.item_name, row.item_label,
                    tonumber(row.amount) or 1, row.metadata, row.x, row.y, row.z, tonumber(row.expires_at) or os.time() + 60
                })
                finish('The item could not be added; it remains on the ground.')
                print(('^1[%s] VORP addItem failed during pickup: %s^7'):format(RESOURCE, tostring(addError)))
            end
        end)
    end)
end)

AddEventHandler('vorp:SelectedCharacter', function(playerId)
    local src = tonumber(playerId) or source
    if not src or src <= 0 then return end
    CreateThread(function()
        ensureMedicalState(src, function(state)
            if state then TriggerClientEvent(RESOURCE .. ':client:medicalUpdate', src, state.body) end
        end)
    end)
end)

RegisterNetEvent(RESOURCE .. ':server:moveItem', function(request)
    local src = source
    if actionLocks[src] then return end
    actionLocks[src] = true
    moveItem(src, request)
    SetTimeout(10000, function() actionLocks[src] = nil end)
end)

RegisterNetEvent(RESOURCE .. ':server:organize', function()
    local src = source
    if actionLocks[src] then return end
    actionLocks[src] = true
    SetTimeout(30000, function() actionLocks[src] = nil end)
    organizeInventory(src)
end)

RegisterNetEvent(RESOURCE .. ':server:useMedical', function(request)
    local src = source
    if actionLocks[src] then return end
    actionLocks[src] = true
    SetTimeout(10000, function() actionLocks[src] = nil end)
    CreateThread(function()
        ensureMedicalState(src, function(state)
            if not state then
                actionLocks[src] = nil
                return notify(src, 'Character data is not ready yet.')
            end
            useMedicalItem(src, request)
        end)
    end)
end)

RegisterNetEvent(RESOURCE .. ':server:assignQuickSlot', function(request)
    local src = source
    if type(request) ~= 'table' then return end
    local slot = math.floor(tonumber(request.slot) or 0)
    local itemId = tonumber(request.id)
    if slot < 1 or slot > Config.QuickSlotCount or not itemId then return end
    readInventory(src, function(rawItems)
        local rawItem = findRawItem(rawItems, itemId)
        if not rawItem then return notify(src, 'That item is no longer available.') end
        local definition = getDefinition(rawItem.name or rawItem.item)
        if type(definition.medical) ~= 'table' then return notify(src, 'Quick slots are for medical items.') end
        CreateThread(function()
            ensureMedicalState(src, function(state, characterId)
                if not state then return end
                state.quickSlots[tostring(slot)] = itemId
                saveState(src, state, characterId)
                sendSnapshot(src)
            end)
        end)
    end)
end)

-- Trusted server resources can call these exports to connect combat and healing scripts.
exports('ApplyInjury', function(playerId, bodyPart, damage, flags)
    local src = tonumber(playerId)
    local partId = tostring(bodyPart or '')
    local amount = math.max(0, math.min(100, tonumber(damage) or 0))
    if not src or not partIds[partId] then return false end
    CreateThread(function()
        ensureMedicalState(src, function(state, characterId)
            if not state then return end
            local part = state.body[partId]
            part.hp = math.max(0, part.hp - amount)
            if type(flags) == 'table' then
                if flags.bleed == true then part.bleed = true end
                if flags.fracture == true then part.fracture = true end
                if flags.pain == true then part.pain = true end
            end
            saveState(src, state, characterId)
            TriggerClientEvent(RESOURCE .. ':client:medicalUpdate', src, state.body)
        end)
    end)
    return true
end)

exports('GetMedicalState', function(playerId)
    local entry = medicalStates[tonumber(playerId)]
    return entry and entry.state or nil
end)

exports('HealInjury', function(playerId, bodyPart, amount, clearFlags)
    local src = tonumber(playerId)
    local partId = tostring(bodyPart or '')
    if not src or not partIds[partId] then return false end
    CreateThread(function()
        ensureMedicalState(src, function(state, characterId)
            if not state then return end
            local part = state.body[partId]
            part.hp = math.min(100, part.hp + math.max(0, tonumber(amount) or 0))
            if type(clearFlags) == 'table' then
                for _, flag in ipairs({ 'bleed', 'fracture', 'pain', 'infection' }) do
                    if clearFlags[flag] == true then part[flag] = false end
                end
            end
            saveState(src, state, characterId)
            TriggerClientEvent(RESOURCE .. ':client:medicalUpdate', src, state.body)
        end)
    end)
    return true
end)

AddEventHandler('playerDropped', function()
    local src = source
    local entry = medicalStates[src]
    if entry then
        local characterId = entry.characterId
        local state = entry.state
        CreateThread(function() persistMedical(characterId, state) end)
    end
    medicalStates[src] = nil
    actionLocks[src] = nil
    playerActionLocks[src] = nil
end)

CreateThread(function()
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `frontier_medical` (
            `charidentifier` VARCHAR(64) NOT NULL,
            `state` LONGTEXT NOT NULL,
            `updated_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            PRIMARY KEY (`charidentifier`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]])
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `frontier_shop_catalog` (
            `shop_id` VARCHAR(80) NOT NULL,
            `item_name` VARCHAR(100) NOT NULL,
            `stock` INT NOT NULL DEFAULT 0,
            `buy_price` DECIMAL(12,2) NOT NULL DEFAULT 0.00,
            `sell_price` DECIMAL(12,2) NOT NULL DEFAULT 0.00,
            `updated_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            PRIMARY KEY (`shop_id`, `item_name`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]])
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `frontier_shop_settings` (
            `shop_id` VARCHAR(80) NOT NULL,
            `till_balance` DECIMAL(14,2) NOT NULL DEFAULT 0.00,
            `is_open` TINYINT(1) NOT NULL DEFAULT 1,
            `updated_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            PRIMARY KEY (`shop_id`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]])
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `frontier_shop_ledger` (
            `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
            `shop_id` VARCHAR(80) NOT NULL,
            `charidentifier` VARCHAR(64) NULL,
            `character_name` VARCHAR(160) NOT NULL DEFAULT 'Unknown',
            `action` VARCHAR(32) NOT NULL,
            `item_name` VARCHAR(100) NOT NULL,
            `item_label` VARCHAR(160) NOT NULL,
            `quantity` INT NOT NULL,
            `unit_price` DECIMAL(12,2) NOT NULL,
            `total` DECIMAL(14,2) NOT NULL,
            `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            PRIMARY KEY (`id`),
            KEY `idx_frontier_shop_ledger` (`shop_id`, `id`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]])
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `frontier_storage_items` (
            `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
            `storage_id` VARCHAR(96) NOT NULL,
            `owner_id` VARCHAR(96) NOT NULL,
            `item_name` VARCHAR(100) NOT NULL,
            `item_label` VARCHAR(160) NOT NULL,
            `item_weight` DECIMAL(10,3) NOT NULL DEFAULT 0.000,
            `item_width` TINYINT UNSIGNED NOT NULL DEFAULT 1,
            `item_height` TINYINT UNSIGNED NOT NULL DEFAULT 1,
            `grid_x` SMALLINT UNSIGNED NOT NULL DEFAULT 0,
            `grid_y` SMALLINT UNSIGNED NOT NULL DEFAULT 0,
            `count` INT UNSIGNED NOT NULL DEFAULT 1,
            `metadata` LONGTEXT NULL,
            `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            PRIMARY KEY (`id`),
            KEY `idx_frontier_storage` (`storage_id`, `owner_id`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]])
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS `arachnid_world_drops` (
            `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
            `drop_type` VARCHAR(16) NOT NULL,
            `owner_identifier` VARCHAR(96) NOT NULL DEFAULT '',
            `item_name` VARCHAR(100) NULL,
            `item_label` VARCHAR(160) NOT NULL,
            `amount` INT UNSIGNED NOT NULL DEFAULT 1,
            `currency_type` TINYINT UNSIGNED NULL,
            `metadata` LONGTEXT NULL,
            `weapon_data` LONGTEXT NULL,
            `x` DECIMAL(12,3) NOT NULL,
            `y` DECIMAL(12,3) NOT NULL,
            `z` DECIMAL(12,3) NOT NULL,
            `expires_at` BIGINT UNSIGNED NOT NULL,
            `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            PRIMARY KEY (`id`),
            KEY `idx_arachnid_world_drops` (`expires_at`)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ]])
    Core = exports.vorp_core:GetCore()
    print(('^2[%s] VORP inventory, doctor, and shop systems are ready.^7'):format(RESOURCE))
end)

CreateThread(function()
    while true do
        Wait(math.max(5, Config.BleedTickSeconds) * 1000)
        for src, entry in pairs(medicalStates) do
            local changed = false
            for _, part in pairs(entry.state.body) do
                if part.bleed and part.hp > 0 then
                    part.hp = math.max(0, part.hp - Config.BleedDamage)
                    changed = true
                end
            end
            if changed then
                local snapshot = entry.state
                local characterId = entry.characterId
                CreateThread(function() persistMedical(characterId, snapshot) end)
                TriggerClientEvent(RESOURCE .. ':client:medicalUpdate', src, entry.state.body)
            end
        end
    end
end)

CreateThread(function()
    while true do
        Wait(math.max(30, Config.SaveIntervalSeconds) * 1000)
        for _, entry in pairs(medicalStates) do
            local characterId = entry.characterId
            local state = entry.state
            CreateThread(function() persistMedical(characterId, state) end)
        end
    end
end)

CreateThread(function()
    while true do
        Wait(10000)
        for _, playerId in ipairs(GetPlayers()) do
            sendSnapshot(tonumber(playerId))
        end
    end
end)

local function medicNotify(src, message)
    if Core and Core.NotifyTip then
        Core.NotifyTip(src, message, 5000)
    else
        TriggerClientEvent(RESOURCE .. ':client:toast', src, message)
    end
end

local function isMedic(src)
    local character = getCharacter(src)
    if not character then return false, nil end
    local job = tostring(character.job or ''):lower()
    return Config.Medics.Jobs[job] == true, character
end

local function isNearShop(src, shop)
    if not shop.coords then return false end
    local ped = GetPlayerPed(src)
    if ped == 0 then return false end
    return #(GetEntityCoords(ped) - shop.coords) <= (tonumber(shop.radius) or 5.0)
end

local function isShopkeeper(src, shopId)
    local character = getCharacter(src)
    if not character then return false, nil end
    local shop = Config.Shops[shopId]
    local allowedJobs = shop and shop.keeperJobs or Config.Shopkeeper.Jobs or {}
    local allowedGroups = Config.Shopkeeper.Groups or {}
    local job = tostring(character.job or ''):lower()
    local group = tostring(character.group or ''):lower()
    return allowedJobs[job] == true or allowedGroups[group] == true, character
end

local function nearestShop(src)
    local ped = GetPlayerPed(src)
    if ped == 0 then return nil end
    local position = GetEntityCoords(ped)
    for shopId, shop in pairs(Config.Shops) do
        if shop.coords and #(position - shop.coords) <= (tonumber(shop.radius) or 5.0) then
            return shopId
        end
    end
    return nil
end

local function callForPatient(src)
    local id = activeCallByPatient[src]
    return id and doctorCalls[id] or nil
end

local function medicHasAssignedCall(src)
    for _, call in pairs(doctorCalls) do
        if call.assignedTo == src and call.status == 'accepted' then return true end
    end
    return false
end

local function medicCallSnapshot(src)
    local calls = {}
    for _, call in pairs(doctorCalls) do
        if call.status == 'open' or call.assignedTo == src then
            calls[#calls + 1] = {
                id = call.id,
                patient = call.patientName,
                status = call.status,
                assignedTo = call.assignedName,
                location = call.location,
                coords = call.coords,
                age = math.max(0, os.time() - call.createdAt),
                canTreat = call.assignedTo == src
            }
        end
    end
    table.sort(calls, function(a, b) return a.id < b.id end)
    local teleport = Config.Medics.Teleport or {}
    local destinations = {}
    if teleport.Enabled == true then
        for _, destination in ipairs(teleport.Destinations or {}) do
            if destination.id and destination.label and destination.coords then
                destinations[#destinations + 1] = {
                    id = tostring(destination.id),
                    label = tostring(destination.label),
                    region = tostring(destination.region or 'FRONTIER')
                }
            end
        end
    end
    local hasCall = medicHasAssignedCall(src)
    local cooldownSeconds = math.max(0, tonumber(teleport.CooldownSeconds) or 0)
    local lastTravel = medicTeleportCooldowns[src]
    local cooldownRemaining = lastTravel and math.max(0, cooldownSeconds - (os.time() - lastTravel)) or 0
    local canTeleport = teleport.Enabled == true
        and (teleport.AllowDuringCall == true or not hasCall)
        and cooldownRemaining <= 0
    local blockedReason = hasCall and teleport.AllowDuringCall ~= true and 'FINISH YOUR ACTIVE CALL BEFORE TRAVEL'
        or cooldownRemaining > 0 and ('WAIT %d SECONDS BEFORE TRAVEL'):format(cooldownRemaining)
        or ''
    return {
        onDuty = medicsOnDuty[src] == true,
        calls = calls,
        teleportEnabled = teleport.Enabled == true,
        teleportDestinations = destinations,
        canTeleport = canTeleport,
        teleportBlockedReason = blockedReason,
        teleportCooldownRemaining = cooldownRemaining
    }
end

local function sendMedicState(src, openDesk)
    local snapshot = medicCallSnapshot(src)
    snapshot.bodyParts = Config.BodyParts
    readInventory(src, function(rawItems)
        snapshot.medicalItems = {}
        for _, raw in pairs(rawItems) do
            local itemName = raw.name or raw.item
            local definition = itemName and getDefinition(itemName) or {}
            if type(definition.medical) == 'table' and tonumber(raw.id or raw.mainid) then
                snapshot.medicalItems[#snapshot.medicalItems + 1] = {
                    id = tonumber(raw.id or raw.mainid),
                    name = itemName,
                    label = raw.label or definition.label or itemName,
                    count = math.max(1, tonumber(raw.count or raw.amount) or 1)
                }
            end
        end
        table.sort(snapshot.medicalItems, function(a, b) return a.label:lower() < b.label:lower() end)
        local eventName = openDesk and ':client:openMedic' or ':client:medicState'
        TriggerClientEvent(RESOURCE .. eventName, src, snapshot)
    end)
end

local function refreshMedicMenus()
    for src, onDuty in pairs(medicsOnDuty) do
        if onDuty then
            sendMedicState(src, false)
        end
    end
end

local function closeDoctorCall(call, message)
    if not call then return end
    if call.assignedTo then TriggerClientEvent(RESOURCE .. ':client:clearDoctorRoute', call.assignedTo) end
    doctorCalls[call.id] = nil
    activeCallByPatient[call.patient] = nil
    if message then medicNotify(call.patient, message) end
    refreshMedicMenus()
end

local function startDoctorCall(src)
    local isDead, character = false, getCharacter(src)
    if character then isDead = character.isdead == true end
    if not character then medicNotify(src, 'Your character is not ready yet.') return end
    if not isDead then medicNotify(src, 'You can call a doctor only while down.') return end

    local existing = callForPatient(src)
    if existing then
        medicNotify(src, ('Doctor call %s is already %s.'):format(existing.id, existing.status))
        return
    end

    local now = os.time()
    local lastCall = doctorCooldowns[src] or 0
    if now - lastCall < Config.Medics.CallCooldownSeconds then
        medicNotify(src, ('Please wait %d seconds before calling again.'):format(Config.Medics.CallCooldownSeconds - (now - lastCall)))
        return
    end

    local ped = GetPlayerPed(src)
    if ped == 0 then return end
    local position = GetEntityCoords(ped)
    nextDoctorCallId = nextDoctorCallId + 1
    local callId = ('D%03d'):format(nextDoctorCallId)
    local name = table.concat({ tostring(character.firstname or 'Unknown'), tostring(character.lastname or 'Traveler') }, ' ')
    local call = {
        id = callId,
        patient = src,
        patientName = name,
        coords = { x = position.x, y = position.y, z = position.z },
        location = ('X %.0f · Y %.0f'):format(position.x, position.y),
        status = 'open',
        createdAt = now
    }
    doctorCalls[callId] = call
    activeCallByPatient[src] = callId
    doctorCooldowns[src] = now
    medicNotify(src, 'Your doctor call was sent to medics on duty.')

    local sent = 0
    for medicSrc, onDuty in pairs(medicsOnDuty) do
        if onDuty then
            sent = sent + 1
            medicNotify(medicSrc, ('Doctor call %s · %s · %s'):format(call.id, call.patientName, call.location))
            sendMedicState(medicSrc, false)
        end
    end
    if sent == 0 then medicNotify(src, 'No doctor is on duty. Your call remains in the queue.') end

    SetTimeout(Config.Medics.CallTimeoutSeconds * 1000, function()
        local active = doctorCalls[callId]
        if active then closeDoctorCall(active, 'Your doctor call expired. Call again if you still need help.') end
    end)
end

RegisterCommand(Config.Medics.CallCommand, function(src)
    if src > 0 then startDoctorCall(src) end
end, false)

RegisterCommand(Config.Medics.CancelCommand, function(src)
    if src <= 0 then return end
    local call = callForPatient(src)
    if not call then medicNotify(src, 'You have no active doctor call.') return end
    if call.status == 'accepted' then
        medicNotify(src, 'A doctor is already answering. Ask them to dismiss the call.')
        return
    end
    closeDoctorCall(call, 'Your doctor call was cancelled.')
end, false)

RegisterCommand(Config.Medics.DutyCommand, function(src)
    if src <= 0 then return end
    local allowed = isMedic(src)
    if not allowed then
        TriggerClientEvent(RESOURCE .. ':client:medicAccess', src, false)
        medicNotify(src, 'Your job is not authorized for medical duty.')
        return
    end
    medicsOnDuty[src] = not medicsOnDuty[src]
    if not medicsOnDuty[src] then
        for _, call in pairs(doctorCalls) do
            if call.assignedTo == src then
                TriggerClientEvent(RESOURCE .. ':client:clearDoctorRoute', src)
                call.assignedTo = nil
                call.assignedName = nil
                call.status = 'open'
                medicNotify(call.patient, 'The doctor is off duty. Your call has returned to the queue.')
            end
        end
        medicNotify(src, 'You are now off medical duty.')
    else
        medicNotify(src, 'You are now on medical duty.')
    end
    TriggerClientEvent(RESOURCE .. ':client:medicAccess', src, medicsOnDuty[src] == true)
    refreshMedicMenus()
end, false)

RegisterNetEvent(RESOURCE .. ':server:requestMedicAccess', function()
    local src = source
    local allowed = isMedic(src)
    TriggerClientEvent(RESOURCE .. ':client:medicAccess', src, allowed and medicsOnDuty[src] == true)
end)

RegisterCommand(Config.Medics.MenuCommand, function(src)
    if src <= 0 then return end
    local allowed = isMedic(src)
    if not allowed or not medicsOnDuty[src] then
        medicNotify(src, 'Go on duty first with /' .. Config.Medics.DutyCommand .. '.')
        return
    end
    TriggerClientEvent(RESOURCE .. ':client:medicAccess', src, true)
    sendMedicState(src, true)
end, false)

RegisterNetEvent(RESOURCE .. ':server:medicTeleport', function(destinationId)
    local src = source
    local teleport = Config.Medics.Teleport or {}
    if teleport.Enabled ~= true then medicNotify(src, 'Town travel is disabled.') return end
    local allowed, character = isMedic(src)
    if not allowed or not medicsOnDuty[src] then medicNotify(src, 'You must be an on-duty doctor to travel.') return end
    if teleport.RequireAlive ~= false and character and character.isdead == true then
        medicNotify(src, 'You must be alive to travel.')
        return
    end
    if teleport.AllowDuringCall ~= true and medicHasAssignedCall(src) then
        medicNotify(src, 'Finish or dismiss your active patient call before traveling.')
        return
    end

    destinationId = tostring(destinationId or '')
    local destination
    for _, entry in ipairs(teleport.Destinations or {}) do
        if tostring(entry.id or '') == destinationId then destination = entry break end
    end
    if not destination or not destination.coords then medicNotify(src, 'That town is not an available travel destination.') return end
    local coords = destination.coords
    local x, y, z = tonumber(coords.x), tonumber(coords.y), tonumber(coords.z)
    if not x or not y or not z then medicNotify(src, 'That town needs valid coordinates in config.lua.') return end

    local cooldown = math.max(0, tonumber(teleport.CooldownSeconds) or 0)
    local now = os.time()
    local remaining = cooldown - (now - (medicTeleportCooldowns[src] or 0))
    if remaining > 0 then
        medicNotify(src, ('Wait %d seconds before traveling again.'):format(remaining))
        return
    end

    local ped = GetPlayerPed(src)
    if ped == 0 then medicNotify(src, 'Your character is not ready to travel.') return end
    medicTeleportCooldowns[src] = now
    TriggerClientEvent(RESOURCE .. ':client:medicTeleport', src, {
        id = destinationId,
        label = tostring(destination.label or destinationId),
        x = x, y = y, z = z,
        heading = tonumber(destination.heading) or 0.0
    })
end)

RegisterNetEvent(RESOURCE .. ':server:medicAction', function(action, id, itemId, bodyPart)
    local src = source
    local allowed = isMedic(src)
    if not allowed or not medicsOnDuty[src] then medicNotify(src, 'You must be an on-duty medic.') return end
    if action == 'refresh' then
        sendMedicState(src, false)
        return
    end
    local call = doctorCalls[tostring(id or '')]
    if not call then medicNotify(src, 'That call is no longer active.') refreshMedicMenus() return end

    if action == 'accept' then
        if call.status ~= 'open' then medicNotify(src, 'Another medic already accepted that call.') return end
        for _, active in pairs(doctorCalls) do
            if active.assignedTo == src then
                medicNotify(src, 'Finish or dismiss your current patient before taking another call.')
                return
            end
        end
        local character = getCharacter(src)
        call.status = 'accepted'
        call.assignedTo = src
        call.assignedName = character and (tostring(character.firstname or '') .. ' ' .. tostring(character.lastname or '')) or 'Medic'
        call.acceptedAt = os.time()
        TriggerClientEvent(RESOURCE .. ':client:setDoctorWaypoint', src, call.coords)
        medicNotify(call.patient, 'A doctor accepted your call and is on the way.')
        medicNotify(src, 'Call accepted. The RDR2 map pin and GPS route mark the patient.')
        refreshMedicMenus()
        return
    end

    if action == 'dismiss' then
        if call.assignedTo and call.assignedTo ~= src then medicNotify(src, 'That call belongs to another medic.') return end
        closeDoctorCall(call, 'A doctor dismissed your call. Call again if you still need help.')
        medicNotify(src, 'Doctor call dismissed.')
        return
    end

    if action == 'treat' then
        if call.assignedTo ~= src or call.status ~= 'accepted' then medicNotify(src, 'Accept this call before treating the patient.') return end
        local medicPed, patientPed = GetPlayerPed(src), GetPlayerPed(call.patient)
        if medicPed == 0 or patientPed == 0 or #(GetEntityCoords(medicPed) - GetEntityCoords(patientPed)) > Config.Medics.TreatDistance then
            medicNotify(src, 'You must be beside the patient to treat them.')
            return
        end
        local patientCharacter = getCharacter(call.patient)
        if not patientCharacter or patientCharacter.isdead ~= true then
            closeDoctorCall(call, 'The doctor found you were no longer down. The call is closed.')
            return
        end
        if not Core or not Core.Player or not Core.Player.Revive then
            medicNotify(src, 'VORP revive API is unavailable. Check the VORP Core version.')
            return
        end

        Core.Player.Revive(call.patient)
        if Config.Medics.ReviveWithFullHealth and Core.Player.Heal then Core.Player.Heal(call.patient) end
        closeDoctorCall(call, 'The doctor treated you and got you back on your feet.')
        medicNotify(src, 'Patient revived and treated.')
        return
    end

    if action == 'treatItem' then
        if medicTreatmentLocks[src] then medicNotify(src, 'Finish the current treatment first.') return end
        if call.assignedTo ~= src or call.status ~= 'accepted' then medicNotify(src, 'Accept this call before treating the patient.') return end
        local partId = tostring(bodyPart or '')
        local medicalItemId = tonumber(itemId)
        if not medicalItemId or not partIds[partId] then medicNotify(src, 'Choose a medical supply and body area.') return end
        local medicPed, patientPed = GetPlayerPed(src), GetPlayerPed(call.patient)
        if medicPed == 0 or patientPed == 0 or #(GetEntityCoords(medicPed) - GetEntityCoords(patientPed)) > (tonumber(Config.Medics.DeadTreatDistance) or Config.Medics.TreatDistance) then
            medicNotify(src, 'You must be beside the patient to apply a remedy.')
            return
        end
        local patientCharacter = getCharacter(call.patient)
        if not patientCharacter or patientCharacter.isdead ~= true then medicNotify(src, 'This remedy can only be applied while the patient is down.') return end
        if medicTreatmentLocks[src] then return end
        medicTreatmentLocks[src] = true
        readInventory(src, function(rawItems)
            local currentCall = doctorCalls[tostring(id or '')]
            local currentPatient = currentCall and getCharacter(currentCall.patient)
            local medicPosition, patientPosition = GetPlayerPed(src), currentCall and GetPlayerPed(currentCall.patient) or 0
            if not currentCall or currentCall.assignedTo ~= src or currentCall.status ~= 'accepted'
                or not medicsOnDuty[src] or not currentPatient or currentPatient.isdead ~= true
                or medicPosition == 0 or patientPosition == 0
                or #(GetEntityCoords(medicPosition) - GetEntityCoords(patientPosition)) > (tonumber(Config.Medics.DeadTreatDistance) or Config.Medics.TreatDistance) then
                medicTreatmentLocks[src] = nil
                medicNotify(src, 'The patient is no longer available for this treatment.')
                return
            end
            local rawItem = findRawItem(rawItems, medicalItemId)
            if not rawItem then medicTreatmentLocks[src] = nil; medicNotify(src, 'That remedy is no longer in your medical bag.') return end
            local definition = getDefinition(rawItem.name or rawItem.item)
            local effect = definition.medical
            if type(effect) ~= 'table' then medicTreatmentLocks[src] = nil; medicNotify(src, 'That item is not a configured medical remedy.') return end
            ensureMedicalState(call.patient, function(state, characterId)
                if not state then medicTreatmentLocks[src] = nil; medicNotify(src, 'Patient records are not ready yet.') return end
                local part = state.body[partId]
                local useful = (effect.heal and part.hp < 100)
                    or (effect.stopBleed and part.bleed)
                    or (effect.clearFracture and part.fracture)
                    or (effect.clearPain and part.pain)
                    or (effect.clearInfection and part.infection)
                if not useful then medicTreatmentLocks[src] = nil; medicNotify(src, 'That remedy is not needed on this area.') return end
                local ok, err = pcall(function()
                    exports.vorp_inventory:subItemById(src, medicalItemId, function(removed)
                        medicTreatmentLocks[src] = nil
                        if removed ~= true then medicNotify(src, 'VORP could not consume the remedy.') return end
                        if effect.heal then part.hp = math.min(100, part.hp + tonumber(effect.heal)) end
                        if effect.stopBleed then part.bleed = false end
                        if effect.clearFracture then part.fracture = false end
                        if effect.clearPain then part.pain = false end
                        if effect.clearInfection then part.infection = false end
                        saveState(call.patient, state, characterId)
                        TriggerClientEvent(RESOURCE .. ':client:medicalUpdate', call.patient, state.body)
                        medicNotify(src, (definition.label or rawItem.label or rawItem.name) .. ' applied to ' .. bodyPartLabel(partId) .. '.')
                        medicNotify(call.patient, 'The medic applied a remedy while you were down.')
                        sendMedicState(src, false)
                    end, false, 1)
                end)
                if not ok then
                    medicTreatmentLocks[src] = nil
                    print(('^1[%s] VORP subItemById failed during medic treatment: %s^7'):format(RESOURCE, tostring(err)))
                    medicNotify(src, 'This VORP Inventory build could not consume the remedy.')
                end
            end)
        end)
        return
    end

end)

local function findShopItem(shop, itemName)
    for _, item in ipairs(shop.items or {}) do
        if item.name == itemName then return item end
    end
    return nil
end

local function ensureShopCatalog(shopId)
    local shop = Config.Shops[shopId]
    if not shop then return {}, nil end
    MySQL.query.await('INSERT IGNORE INTO `frontier_shop_settings` (`shop_id`, `till_balance`, `is_open`) VALUES (?, ?, 1)', {
        shopId, tonumber(Config.Shopkeeper.InitialTill) or 500.0
    })
    for _, item in ipairs(shop.items or {}) do
        MySQL.query.await([[
            INSERT IGNORE INTO `frontier_shop_catalog` (`shop_id`, `item_name`, `stock`, `buy_price`, `sell_price`)
            VALUES (?, ?, ?, ?, ?)
        ]], {
            shopId, item.name, math.max(0, math.floor(tonumber(item.stock) or Config.Shopkeeper.DefaultStock or 25)),
            tonumber(item.buyPrice) or 0, tonumber(item.sellPrice) or 0
        })
    end
    local rows = MySQL.query.await('SELECT `item_name`, `stock`, `buy_price`, `sell_price` FROM `frontier_shop_catalog` WHERE `shop_id` = ?', { shopId }) or {}
    local catalog = {}
    for _, row in ipairs(rows) do catalog[row.item_name] = row end
    local settings = MySQL.single.await('SELECT `till_balance`, `is_open` FROM `frontier_shop_settings` WHERE `shop_id` = ?', { shopId })
    return catalog, settings
end

local function shopCatalogForUi(shop, catalog)
    local items = {}
    for _, base in ipairs(shop.items or {}) do
        local row = catalog[base.name]
        if row then
            local item = copyTable(base)
            item.image = itemImagePath(base.name, getDefinition(base.name), false, base.image)
            item.stock = math.max(0, tonumber(row.stock) or 0)
            item.buyPrice = math.max(0, tonumber(row.buy_price) or 0)
            item.sellPrice = math.max(0, tonumber(row.sell_price) or 0)
            items[#items + 1] = item
        end
    end
    return items
end

local function shopCharacterName(character)
    return (tostring(character.firstname or '') .. ' ' .. tostring(character.lastname or '')):gsub('^%s*(.-)%s*$', '%1')
end

local function recordShopEntry(src, shopId, character, action, item, quantity, unitPrice, total)
    MySQL.insert.await([[
        INSERT INTO `frontier_shop_ledger`
            (`shop_id`, `charidentifier`, `character_name`, `action`, `item_name`, `item_label`, `quantity`, `unit_price`, `total`)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
    ]], {
        shopId, character and tostring(character.charIdentifier) or nil,
        character and shopCharacterName(character) or ('Player ' .. tostring(src)),
        action, item.name, item.label or item.name, quantity, unitPrice, total
    })
end

local function sendShopState(src, shopId)
    local shop = Config.Shops[shopId]
    local character = getCharacter(src)
    if not shop or not character or not isNearShop(src, shop) then
        shopSessions[src] = nil
        medicNotify(src, 'You must be at the shop to trade.')
        return
    end

    local catalog, settings = ensureShopCatalog(shopId)
    if not settings or tonumber(settings.is_open) ~= 1 then
        medicNotify(src, 'This trading post is closed for the day.')
        return
    end
    local shopItems = shopCatalogForUi(shop, catalog)
    readInventory(src, function(rawItems)
        readWeapons(src, function(rawWeapons)
            local inventory = {}
            local totalWeight = 0
            for _, raw in pairs(rawItems) do
                local itemName = raw.name or raw.item
                if itemName then
                    local sale = findShopItem({ items = shopItems }, itemName)
                    local definition = getDefinition(itemName)
                    local count = math.max(1, tonumber(raw.count or raw.amount) or 1)
                    local itemWeight = tonumber(raw.weight) or tonumber(definition.weight) or 0
                    totalWeight = totalWeight + itemWeight * count
                    inventory[#inventory + 1] = {
                        name = itemName,
                        label = raw.label or definition.label or itemName,
                        description = raw.desc or raw.description or '',
                        count = count,
                        weight = itemWeight,
                        category = sale and sale.category or definition.kind or 'other',
                        shape = definition.shape,
                        image = itemImagePath(itemName, definition, false, sale and sale.image),
                        sellPrice = sale and tonumber(sale.sellPrice) or 0
                    }
                end
            end
            for _, weapon in pairs(rawWeapons) do
                local weaponName = tostring(weapon.name or weapon.weapon or ''):upper()
                local definition = Config.Weapons[weaponName]
                totalWeight = totalWeight + (tonumber(weapon.weight) or tonumber(definition and definition.weight) or 0)
            end
            table.sort(inventory, function(a, b) return a.label:lower() < b.label:lower() end)
            local canManage = isShopkeeper(src, shopId)
            TriggerClientEvent(RESOURCE .. ':client:shopState', src, {
                shop = { id = shopId, label = shop.label, items = shopItems },
                inventory = inventory,
                money = tonumber(character.money) or 0,
                weight = totalWeight * (tonumber(Config.WeightDisplayFactor) or 2.20462),
                weightUnit = Config.WeightDisplayUnit or 'LB',
                maxQuantity = Config.ShopMaxQuantity,
                canManage = canManage,
                tillBalance = tonumber(settings.till_balance) or 0
            })
        end)
    end)
end

local function sendShopkeeperState(src, shopId)
    local shop = Config.Shops[shopId]
    local allowed, character = isShopkeeper(src, shopId)
    if not shop or not allowed or not character or not isNearShop(src, shop) then
        shopSessions[src] = nil
        medicNotify(src, 'You must be an authorized shopkeeper at your trading post.')
        return
    end
    local catalog, settings = ensureShopCatalog(shopId)
    local ledger = MySQL.query.await([[
        SELECT `character_name`, `action`, `item_label`, `quantity`, `unit_price`, `total`,
               DATE_FORMAT(`created_at`, '%Y-%m-%d %H:%i') AS `date`
        FROM `frontier_shop_ledger` WHERE `shop_id` = ? ORDER BY `id` DESC LIMIT ?
    ]], { shopId, math.floor(tonumber(Config.Shopkeeper.LedgerRows) or 100) }) or {}
    TriggerClientEvent(RESOURCE .. ':client:shopkeeperState', src, {
        shop = { id = shopId, label = shop.label },
        items = shopCatalogForUi(shop, catalog),
        ledger = ledger,
        isOpen = settings and tonumber(settings.is_open) == 1 or false,
        tillBalance = settings and tonumber(settings.till_balance) or 0,
        maxStock = tonumber(Config.Shopkeeper.MaxStock) or 500,
        restockCostFactor = tonumber(Config.Shopkeeper.RestockCostFactor) or 0.35
    })
end

RegisterNetEvent(RESOURCE .. ':server:openShop', function(shopId)
    local src = source
    shopId = tostring(shopId or '')
    local shop = Config.Shops[shopId]
    if not shop or not isNearShop(src, shop) then medicNotify(src, 'You must be at the shop counter to trade.') return end
    shopSessions[src] = shopId
    sendShopState(src, shopId)
end)

RegisterNetEvent(RESOURCE .. ':server:refreshShop', function()
    local src = source
    local shopId = shopSessions[src]
    if shopId then sendShopState(src, shopId) end
end)

RegisterNetEvent(RESOURCE .. ':server:openShopkeeper', function()
    local src = source
    local shopId = shopSessions[src] or nearestShop(src)
    if not shopId then medicNotify(src, 'Stand at your trading post to open the shopkeeper desk.') return end
    local allowed = isShopkeeper(src, shopId)
    if not allowed then medicNotify(src, 'Your job is not authorized to manage this trading post.') return end
    shopSessions[src] = shopId
    sendShopkeeperState(src, shopId)
end)

RegisterCommand(Config.Shopkeeper.MenuCommand, function(src)
    if src <= 0 then return end
    local shopId = nearestShop(src)
    if not shopId then medicNotify(src, 'Stand at your trading post to open the shopkeeper desk.') return end
    local allowed = isShopkeeper(src, shopId)
    if not allowed then medicNotify(src, 'Your job is not authorized to manage this trading post.') return end
    shopSessions[src] = shopId
    sendShopkeeperState(src, shopId)
end, false)

RegisterNetEvent(RESOURCE .. ':server:shopkeeperAction', function(request)
    local src = source
    if type(request) ~= 'table' then return end
    local shopId = shopSessions[src]
    local shop = shopId and Config.Shops[shopId]
    local allowed, character = isShopkeeper(src, shopId)
    if not shop or not allowed or not isNearShop(src, shop) then medicNotify(src, 'Shopkeeper access is not available here.') return end
    if shopkeeperLocks[shopId] then return end
    shopkeeperLocks[shopId] = true
    local function finish(success, message)
        shopkeeperLocks[shopId] = nil
        TriggerClientEvent(RESOURCE .. ':client:shopkeeperResult', src, { success = success, message = message })
        sendShopkeeperState(src, shopId)
    end
    local action = tostring(request.action or '')
    local item = findShopItem(shop, tostring(request.item or ''))
    local catalog = ensureShopCatalog(shopId)

    if action == 'refresh' then shopkeeperLocks[shopId] = nil; sendShopkeeperState(src, shopId); return end
    if action == 'toggleOpen' then
        MySQL.update.await('UPDATE `frontier_shop_settings` SET `is_open` = IF(`is_open` = 1, 0, 1) WHERE `shop_id` = ?', { shopId })
        return finish(true, 'Trading post hours updated.')
    end
    if not item then shopkeeperLocks[shopId] = nil; medicNotify(src, 'That article is not on this trading post catalog.') return end
    local row = catalog[item.name]
    if not row then shopkeeperLocks[shopId] = nil; medicNotify(src, 'The trading post article is unavailable.') return end

    if action == 'setStock' then
        local stock = math.floor(tonumber(request.stock) or -1)
        if stock < 0 or stock > (tonumber(Config.Shopkeeper.MaxStock) or 500) then
            shopkeeperLocks[shopId] = nil
            medicNotify(src, 'Stock must be between zero and the configured maximum.')
            return
        end
        MySQL.update.await('UPDATE `frontier_shop_catalog` SET `stock` = ? WHERE `shop_id` = ? AND `item_name` = ?', { stock, shopId, item.name })
        recordShopEntry(src, shopId, character, 'stock_adjustment', item, stock, 0, 0)
        return finish(true, ('Shelf count set to %d for %s.'):format(stock, item.label or item.name))
    end

    if action == 'setPrices' then
        local buyPrice = tonumber(request.buyPrice)
        local sellPrice = tonumber(request.sellPrice)
        if not buyPrice or not sellPrice or buyPrice < 0 or sellPrice < 0 or buyPrice > 999999 or sellPrice > 999999 then
            shopkeeperLocks[shopId] = nil
            medicNotify(src, 'Enter valid non-negative prices.')
            return
        end
        MySQL.update.await('UPDATE `frontier_shop_catalog` SET `buy_price` = ?, `sell_price` = ? WHERE `shop_id` = ? AND `item_name` = ?', { buyPrice, sellPrice, shopId, item.name })
        recordShopEntry(src, shopId, character, 'price_change', item, 1, buyPrice, sellPrice)
        return finish(true, ('Prices changed for %s.'):format(item.label or item.name))
    end

    if action == 'restock' then
        local count = math.floor(tonumber(request.count) or 0)
        local maxStock = tonumber(Config.Shopkeeper.MaxStock) or 500
        local buyPrice = tonumber(row.buy_price) or 0
        local cost = math.floor((buyPrice * (tonumber(Config.Shopkeeper.RestockCostFactor) or 0.35) * count) * 100 + 0.5) / 100
        if count < 1 or count > 100 then shopkeeperLocks[shopId] = nil; medicNotify(src, 'Restock quantity must be between 1 and 100.') return end
        if (tonumber(row.stock) or 0) + count > maxStock then shopkeeperLocks[shopId] = nil; medicNotify(src, 'That restock would exceed shelf capacity.') return end
        local funds = MySQL.update.await('UPDATE `frontier_shop_settings` SET `till_balance` = `till_balance` - ? WHERE `shop_id` = ? AND `till_balance` >= ?', { cost, shopId, cost })
        local affected = type(funds) == 'table' and tonumber(funds.affectedRows) or tonumber(funds)
        if not affected or affected < 1 then shopkeeperLocks[shopId] = nil; medicNotify(src, 'The till cannot cover that restock order.') return end
        MySQL.update.await('UPDATE `frontier_shop_catalog` SET `stock` = `stock` + ? WHERE `shop_id` = ? AND `item_name` = ?', { count, shopId, item.name })
        recordShopEntry(src, shopId, character, 'restock', item, count, cost / count, cost)
        return finish(true, ('Restocked %d × %s for $%.2f from the till.'):format(count, item.label or item.name, cost))
    end
    shopkeeperLocks[shopId] = nil
    medicNotify(src, 'Unknown shopkeeper action.')
end)

RegisterNetEvent(RESOURCE .. ':server:shopTrade', function(action, itemName, requestedCount)
    local src = source
    if tradeLocks[src] then return end
    local shopId = shopSessions[src]
    local shop = shopId and Config.Shops[shopId]
    if not shop or not isNearShop(src, shop) then medicNotify(src, 'You must remain at the shop to trade.') return end
    local item = findShopItem(shop, tostring(itemName or ''))
    local count = math.floor(tonumber(requestedCount) or 0)
    if not item or count < 1 or count > Config.ShopMaxQuantity then medicNotify(src, 'That trade request is invalid.') return end
    local catalog, settings = ensureShopCatalog(shopId)
    if not settings or tonumber(settings.is_open) ~= 1 then medicNotify(src, 'This trading post is closed for the day.') return end
    local row = catalog[item.name]
    if not row then medicNotify(src, 'That article is unavailable.') return end
    item = copyTable(item)
    item.buyPrice = tonumber(row.buy_price) or 0
    item.sellPrice = tonumber(row.sell_price) or 0
    item.stock = tonumber(row.stock) or 0

    local character = getCharacter(src)
    if not character then return end
    tradeLocks[src] = true
    local function finish(success, message)
        tradeLocks[src] = nil
        TriggerClientEvent(RESOURCE .. ':client:shopResult', src, { success = success, message = message })
        if success then sendShopState(src, shopId) end
    end

    if action == 'buy' then
        local unitPrice = item.buyPrice
        local total = unitPrice * count
        if unitPrice <= 0 then finish(false, 'This article is not for sale.') return end
        if item.stock < count then finish(false, 'The trading post does not have enough in stock.') return end
        if (tonumber(character.money) or 0) < total then finish(false, 'You do not have enough cash.') return end
        local reserved = MySQL.update.await('UPDATE `frontier_shop_catalog` SET `stock` = `stock` - ? WHERE `shop_id` = ? AND `item_name` = ? AND `stock` >= ?', { count, shopId, item.name, count })
        local affected = type(reserved) == 'table' and tonumber(reserved.affectedRows) or tonumber(reserved)
        if not affected or affected < 1 then finish(false, 'The article just sold out.') return end
        exports.vorp_inventory:canCarryItem(src, item.name, count, function(canCarry)
            if not canCarry then
                MySQL.update.await('UPDATE `frontier_shop_catalog` SET `stock` = `stock` + ? WHERE `shop_id` = ? AND `item_name` = ?', { count, shopId, item.name })
                finish(false, 'There is not enough room in your pack.')
                return
            end
            character.removeCurrency(0, total)
            exports.vorp_inventory:addItem(src, item.name, count, {}, function(added)
                if added then
                    MySQL.update.await('UPDATE `frontier_shop_settings` SET `till_balance` = `till_balance` + ? WHERE `shop_id` = ?', { total, shopId })
                    recordShopEntry(src, shopId, character, 'purchase', item, count, unitPrice, total)
                    finish(true, ('Bought %d × %s for $%.2f.'):format(count, item.label or item.name, total))
                else
                    character.addCurrency(0, total)
                    MySQL.update.await('UPDATE `frontier_shop_catalog` SET `stock` = `stock` + ? WHERE `shop_id` = ? AND `item_name` = ?', { count, shopId, item.name })
                    finish(false, 'The item could not be added. Your cash was returned.')
                end
            end)
        end)
        return
    end

    if action == 'sell' then
        local unitPrice = item.sellPrice
        if unitPrice <= 0 then finish(false, 'The shop will not buy that article.') return end
        local total = unitPrice * count
        readInventory(src, function(rawItems)
            local owned = 0
            for _, raw in pairs(rawItems) do
                if (raw.name or raw.item) == item.name then owned = owned + (tonumber(raw.count or raw.amount) or 0) end
            end
            if owned < count then finish(false, 'You do not have that many to sell.') return end
            local funded = MySQL.update.await('UPDATE `frontier_shop_settings` SET `till_balance` = `till_balance` - ? WHERE `shop_id` = ? AND `till_balance` >= ?', { total, shopId, total })
            local affected = type(funded) == 'table' and tonumber(funded.affectedRows) or tonumber(funded)
            if not affected or affected < 1 then finish(false, 'The shop till cannot cover that purchase.') return end
            exports.vorp_inventory:subItem(src, item.name, count, nil, function(removed)
                if not removed then
                    MySQL.update.await('UPDATE `frontier_shop_settings` SET `till_balance` = `till_balance` + ? WHERE `shop_id` = ?', { total, shopId })
                    finish(false, 'The article could not be removed from your pack.')
                    return
                end
                local maxStock = tonumber(Config.Shopkeeper.MaxStock) or 500
                MySQL.update.await('UPDATE `frontier_shop_catalog` SET `stock` = LEAST(?, `stock` + ?) WHERE `shop_id` = ? AND `item_name` = ?', { maxStock, count, shopId, item.name })
                character.addCurrency(0, total)
                recordShopEntry(src, shopId, character, 'sale', item, count, unitPrice, total)
                finish(true, ('Sold %d × %s for $%.2f.'):format(count, item.label or item.name, total))
            end)
        end)
        return
    end
    finish(false, 'Unknown trade action.')
end)

local function storageDefinition(storageId)
    if storageId == 'saddlebags' and Config.Storage.Saddlebags.Enabled then
        local entry = Config.Storage.Saddlebags
        return {
            id = 'saddlebags', label = 'SADDLEBAGS', scope = 'character',
            width = tonumber(entry.Width) or 8, height = tonumber(entry.Height) or 5,
            maxWeightKg = tonumber(entry.MaxWeightKg) or 25.0,
            distance = tonumber(entry.Distance) or 4.0, isSaddlebag = true
        }
    end
    local entry = Config.Storage.Points and Config.Storage.Points[storageId]
    if not entry then return nil end
    return {
        id = storageId, label = entry.label or storageId, scope = entry.scope or 'shared',
        width = tonumber(entry.width) or tonumber(Config.Storage.Width) or 9,
        height = tonumber(entry.height) or tonumber(Config.Storage.Height) or 7,
        maxWeightKg = tonumber(entry.maxWeightKg) or tonumber(Config.Storage.MaxWeightKg) or 55.0,
        distance = tonumber(entry.radius) or tonumber(Config.Storage.InteractDistance) or 2.0,
        coords = entry.coords, isSaddlebag = false
    }
end

local function storageOwner(src, definition)
    if definition.scope == 'shared' then return 'shared' end
    local character = getCharacter(src)
    return character and tostring(character.charIdentifier) or nil
end

local function storageIsNear(src, definition, horseNetId)
    if definition.isSaddlebag then
        local networkId = tonumber(horseNetId)
        if not networkId then return false end
        local horse = NetworkGetEntityFromNetworkId(networkId)
        if horse == 0 or GetEntityType(horse) ~= 1 then return false end
        local allowedModels = Config.Storage.Saddlebags.AllowedModels or {}
        if next(allowedModels) then
            local model = GetEntityModel(horse)
            local allowed = false
            for _, modelName in pairs(allowedModels) do
                if model == GetHashKey(tostring(modelName)) then allowed = true break end
            end
            if not allowed then return false end
        end
        local ped = GetPlayerPed(src)
        if ped == 0 then return false end
        return #(GetEntityCoords(ped) - GetEntityCoords(horse)) <= definition.distance
    end
    if not definition.coords then return false end
    local ped = GetPlayerPed(src)
    if ped == 0 then return false end
    return #(GetEntityCoords(ped) - definition.coords) <= definition.distance
end

local function storageGridPosition(rows, width, height, itemWidth, itemHeight)
    if itemWidth > width or itemHeight > height then return nil end
    for y = 0, height - itemHeight do
        for x = 0, width - itemWidth do
            local occupied = false
            for _, row in ipairs(rows) do
                local rx, ry = tonumber(row.grid_x) or 0, tonumber(row.grid_y) or 0
                local rw, rh = math.max(1, tonumber(row.item_width) or 1), math.max(1, tonumber(row.item_height) or 1)
                if x < rx + rw and x + itemWidth > rx and y < ry + rh and y + itemHeight > ry then
                    occupied = true
                    break
                end
            end
            if not occupied then return x, y end
        end
    end
    return nil
end

local function storageRows(storageId, ownerId)
    return MySQL.query.await([[SELECT `id`, `item_name`, `item_label`, `item_weight`, `item_width`, `item_height`,
        `grid_x`, `grid_y`, `count`, `metadata` FROM `frontier_storage_items`
        WHERE `storage_id` = ? AND `owner_id` = ? ORDER BY `id` ASC]], { storageId, ownerId }) or {}
end

local function sendStorageState(src, storageId, horseNetId)
    local definition = storageDefinition(storageId)
    if not definition or not storageIsNear(src, definition, horseNetId) then
        return notify(src, 'You are not close enough to reach that storage.')
    end
    local ownerId = storageOwner(src, definition)
    if not ownerId then return notify(src, 'Character data is not ready yet.') end
    storageSessions[src] = { id = storageId, ownerId = ownerId, horseNetId = tonumber(horseNetId) }
    local rows = storageRows(storageId, ownerId)
    local items, weightKg = {}, 0
    for _, row in ipairs(rows) do
        local itemWeight = tonumber(row.item_weight) or 0
        local itemName = tostring(row.item_name or '')
        local itemDef = getDefinition(itemName)
        local width, height = math.max(1, tonumber(row.item_width) or 1), math.max(1, tonumber(row.item_height) or 1)
        local decoded = row.metadata and json.decode(row.metadata) or {}
        items[#items + 1] = {
            id = tonumber(row.id), name = itemName, label = row.item_label or itemDef.label or itemName,
            count = tonumber(row.count) or 0, weight = itemWeight, width = width, height = height,
            x = tonumber(row.grid_x) or 0, y = tonumber(row.grid_y) or 0,
            kind = itemDef.kind or 'supply', shape = itemDef.shape,
            image = itemImagePath(itemName, itemDef, false), metadata = decoded
        }
        weightKg = weightKg + itemWeight * (tonumber(row.count) or 0)
    end

    readInventory(src, function(rawItems)
        readWeapons(src, function(rawWeapons)
            ensureMedicalState(src, function(medicalState)
                if not medicalState then return notify(src, 'Character data is not ready yet.') end
                local playerState = buildSnapshot(src, medicalState, rawItems, rawWeapons)
                TriggerClientEvent(RESOURCE .. ':client:storageState', src, {
                    storage = {
                        id = storageId, label = definition.label, scope = definition.scope,
                        width = definition.width, height = definition.height,
                        maxWeight = definition.maxWeightKg,
                        weight = weightKg,
                        weightDisplayFactor = tonumber(Config.WeightDisplayFactor) or 2.20462,
                        weightUnit = Config.WeightDisplayUnit or 'LB'
                    },
                    dimensions = { width = definition.width, height = definition.height },
                    items = items,
                    playerState = playerState
                })
            end)
        end)
    end)
end

RegisterNetEvent(RESOURCE .. ':server:openStorage', function(storageId)
    local src = source
    storageId = tostring(storageId or '')
    if not Config.Storage.Points or not Config.Storage.Points[storageId] then return notify(src, 'That storage point is not configured.') end
    sendStorageState(src, storageId)
end)

RegisterNetEvent(RESOURCE .. ':server:openSaddlebags', function(horseNetId)
    local src = source
    if not Config.Storage.Saddlebags.Enabled then return notify(src, 'Saddlebag storage is disabled.') end
    sendStorageState(src, 'saddlebags', horseNetId)
end)

RegisterNetEvent(RESOURCE .. ':server:closeStorage', function()
    local src = source
    storageSessions[src] = nil
end)

RegisterNetEvent(RESOURCE .. ':server:refreshStorage', function()
    local src = source
    local session = storageSessions[src]
    if session then sendStorageState(src, session.id, session.horseNetId) end
end)

RegisterNetEvent(RESOURCE .. ':server:storageTransfer', function(request)
    local src = source
    if type(request) ~= 'table' then return end
    local session = storageSessions[src]
    local definition = session and storageDefinition(session.id)
    if not session or not definition or storageOwner(src, definition) ~= session.ownerId or not storageIsNear(src, definition, session.horseNetId) then
        return notify(src, 'Your access to this storage has expired.')
    end
    if actionLocks[src] or storageLocks[session.id .. ':' .. session.ownerId] then return end
    local lockKey = session.id .. ':' .. session.ownerId
    storageLocks[lockKey] = true
    actionLocks[src] = true
    local released = false
    local function finish(message)
        if released then return end
        released = true
        storageLocks[lockKey] = nil
        actionLocks[src] = nil
        if message then notify(src, message) end
        sendStorageState(src, session.id)
    end
    local action = tostring(request.action or '')
    local count = math.floor(tonumber(request.count) or 0)
    if count < 1 or count > 100 then return finish('Choose a quantity from 1 to 100.') end

    if action == 'store' then
        local rawId = tonumber(request.id)
        if not rawId then return finish('Choose a carried item first.') end
        readInventory(src, function(rawItems)
            local raw = findRawItem(rawItems, rawId)
            if not raw then return finish('That item is no longer in your pack.') end
            local itemName = tostring(raw.name or raw.item or '')
            local def = getDefinition(itemName)
            local owned = math.max(0, tonumber(raw.count or raw.amount) or 0)
            if itemName == '' or count > owned then return finish('You do not have that quantity.') end
            if count > 1 and not raw.count and not raw.amount then return finish('That item cannot be divided into a stack.') end
            if raw.weapon or raw.type == 'weapon' then return finish('Firearms stay in your VORP loadout.') end
            local itemWeight = tonumber(raw.weight) or tonumber(def.weight) or 0
            local width, height = math.max(1, tonumber(def.width) or 1), math.max(1, tonumber(def.height) or 1)
            local currentRows = storageRows(session.id, session.ownerId)
            local storedWeight = 0
            for _, row in ipairs(currentRows) do storedWeight = storedWeight + (tonumber(row.item_weight) or 0) * (tonumber(row.count) or 0) end
            if storedWeight + itemWeight * count > definition.maxWeightKg then return finish('That would exceed this container’s weight limit.') end
            local x, y = storageGridPosition(currentRows, definition.width, definition.height, width, height)
            if not x then return finish('There is not enough free space in this container.') end

            local metadata = copyTable(raw.metadata)
            metadata.frontier_layout = nil
            local subOk, subError = pcall(function()
                exports.vorp_inventory:subItemById(src, rawId, function(removed)
                    if removed ~= true then return finish('VORP could not remove that item from your pack.') end
                    local inserted, insertResult = pcall(function()
                        return MySQL.insert.await([[INSERT INTO `frontier_storage_items`
                            (`storage_id`, `owner_id`, `item_name`, `item_label`, `item_weight`, `item_width`, `item_height`, `grid_x`, `grid_y`, `count`, `metadata`)
                            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)]], {
                            session.id, session.ownerId, itemName, raw.label or def.label or itemName, itemWeight,
                            width, height, x, y, count, json.encode(metadata)
                        })
                    end)
                    if not inserted or not insertResult then
                        exports.vorp_inventory:addItem(src, itemName, count, metadata, function() finish('The storage record failed; your item was returned.') end)
                        return
                    end
                    finish(('Stored %d × %s.'):format(count, raw.label or itemName))
                end, false, count)
            end)
            if not subOk then
                print(('^1[%s] VORP subItemById failed during storage deposit: %s^7'):format(RESOURCE, tostring(subError)))
                finish('This VORP Inventory build could not transfer that stack.')
            end
        end)
        return
    end

    if action == 'take' then
        local rowId = tonumber(request.id)
        if not rowId then return finish('Choose a stored item first.') end
        local row = MySQL.single.await('SELECT * FROM `frontier_storage_items` WHERE `id` = ? AND `storage_id` = ? AND `owner_id` = ?', { rowId, session.id, session.ownerId })
        if not row or count > (tonumber(row.count) or 0) then return finish('That stored quantity is no longer available.') end
        local metadata = row.metadata and json.decode(row.metadata) or {}
        local carryCalled = false
        local carryOk, carryError = pcall(function()
            exports.vorp_inventory:canCarryItem(src, row.item_name, count, function(canCarry)
                if carryCalled then return end
                carryCalled = true
                if not canCarry then return finish('There is not enough room in your VORP pack.') end
                local affected = MySQL.update.await('UPDATE `frontier_storage_items` SET `count` = `count` - ? WHERE `id` = ? AND `storage_id` = ? AND `owner_id` = ? AND `count` >= ?', { count, rowId, session.id, session.ownerId, count })
                affected = type(affected) == 'table' and tonumber(affected.affectedRows) or tonumber(affected)
                if not affected or affected < 1 then return finish('That stored quantity is no longer available.') end
                local addOk, addError = pcall(function()
                    exports.vorp_inventory:addItem(src, row.item_name, count, metadata, function(added)
                        if added then
                            MySQL.update.await('DELETE FROM `frontier_storage_items` WHERE `id` = ? AND `count` = 0', { rowId })
                            sendSnapshot(src)
                            finish(('Took %d × %s.'):format(count, row.item_label or row.item_name))
                        else
                            MySQL.update.await('UPDATE `frontier_storage_items` SET `count` = `count` + ? WHERE `id` = ?', { count, rowId })
                            finish('VORP could not add it; the stored goods were returned.')
                        end
                    end)
                end)
                if not addOk then
                    print(('^1[%s] VORP addItem failed during storage withdrawal: %s^7'):format(RESOURCE, tostring(addError)))
                    MySQL.update.await('UPDATE `frontier_storage_items` SET `count` = `count` + ? WHERE `id` = ?', { count, rowId })
                    finish('This VORP Inventory build could not return that stack.')
                end
            end)
        end)
        if not carryOk then
            print(('^1[%s] VORP canCarryItem failed during storage withdrawal: %s^7'):format(RESOURCE, tostring(carryError)))
            finish('This VORP Inventory build could not check pack capacity.')
        end
        return
    end
    finish('Unknown storage action.')
end)

RegisterCommand(Config.ShopCommand, function(src)
    if src > 0 then TriggerClientEvent(RESOURCE .. ':client:requestShopOpen', src, 'valentine_general') end
end, false)

CreateThread(function()
    while true do
        Wait(30000)
        MySQL.update.await('DELETE FROM `arachnid_world_drops` WHERE `expires_at` <= ?', { os.time() })
        local now = os.time()
        for _, call in pairs(doctorCalls) do
            if now - call.createdAt >= Config.Medics.CallTimeoutSeconds then
                closeDoctorCall(call, 'Your doctor call expired. Call again if you still need help.')
            end
        end
    end
end)

local function releaseMedicCalls(src)
    local changed = false
    for _, call in pairs(doctorCalls) do
        if call.assignedTo == src then
            TriggerClientEvent(RESOURCE .. ':client:clearDoctorRoute', src)
            call.assignedTo = nil
            call.assignedName = nil
            call.status = 'open'
            medicNotify(call.patient, 'The doctor is unavailable. Your call has returned to the queue.')
            changed = true
        end
    end
    if changed then refreshMedicMenus() end
end

AddEventHandler('vorp:SelectedCharacter', function(playerId)
    local src = tonumber(playerId) or source
    if not src or src <= 0 then return end
    if medicsOnDuty[src] then
        releaseMedicCalls(src)
        medicsOnDuty[src] = nil
    end
    TriggerClientEvent(RESOURCE .. ':client:medicAccess', src, false)
end)

AddEventHandler('playerDropped', function()
    local src = source
    releaseMedicCalls(src)
    medicsOnDuty[src] = nil
    shopSessions[src] = nil
    tradeLocks[src] = nil
    doctorCooldowns[src] = nil
    medicTeleportCooldowns[src] = nil
    local call = callForPatient(src)
    if call then
        doctorCalls[call.id] = nil
        activeCallByPatient[src] = nil
        refreshMedicMenus()
    end
end)

