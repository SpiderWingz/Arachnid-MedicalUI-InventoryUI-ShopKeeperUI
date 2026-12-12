local RESOURCE = GetCurrentResourceName()
local isOpen = false
local currentPage = nil
local doctorRouteActive = false
local doctorRouteBlip = nil
local doctorRouteToken = 0
local movementLocked = false
local worldDrops = {}
local lastDropRequest = 0
local lastPickupRequest = 0

local function requestState()
    TriggerServerEvent(RESOURCE .. ':server:requestState')
end

local function requestMedicAccess()
    TriggerServerEvent(RESOURCE .. ':server:requestMedicAccess')
end

local function sendSettings()
    local saved = GetResourceKvpString('arachnid_medic_inventory_shopkeeper:settings')
    local settings = saved and json.decode(saved) or nil
    SendNUIMessage({ type = 'settings', settings = settings or {}, config = Config.UI or {} })
end

local function openInventory()
    if isOpen then return end
    isOpen = true
    currentPage = 'gear'
    SetNuiFocus(true, true)
    SendNUIMessage({ type = 'open' })
    sendSettings()
    requestState()
    requestMedicAccess()
end

local function openShop(shopId)
    TriggerServerEvent(RESOURCE .. ':server:openShop', tostring(shopId or 'valentine_general'))
end

local function openStorage(storageId)
    TriggerServerEvent(RESOURCE .. ':server:openStorage', tostring(storageId or ''))
end

local function openSaddlebag(horseReference)
    local networkId = tonumber(horseReference)
    if horseReference and DoesEntityExist(horseReference) then
        networkId = NetworkGetNetworkIdFromEntity(horseReference)
    end
    if not networkId then
        local mount = GetMount(PlayerPedId())
        if mount == 0 or not DoesEntityExist(mount) then
            TriggerEvent(RESOURCE .. ':client:toast', 'Stand beside your horse or open its saddlebag through your horse menu.')
            return
        end
        networkId = NetworkGetNetworkIdFromEntity(mount)
    end
    TriggerServerEvent(RESOURCE .. ':server:openSaddlebags', networkId)
end

local function openVorpStore(storeId)
    local shopId = Config.VorpStoreMap and Config.VorpStoreMap[tostring(storeId or '')]
    if not shopId then return false end
    openShop(shopId)
    return true
end

local function openMedicMenu(state)
    if not isOpen then
        isOpen = true
        SetNuiFocus(true, true)
        SendNUIMessage({ type = 'open' })
        sendSettings()
        requestState()
    end
    currentPage = 'medic'
    SendNUIMessage({ type = 'openMedic', state = state or {} })
end

local function closeInventory()
    if not isOpen then return end
    if currentPage == 'storage' then TriggerServerEvent(RESOURCE .. ':server:closeStorage') end
    isOpen = false
    currentPage = nil
    SetNuiFocus(false, false)
    SendNUIMessage({ type = 'close' })
end

RegisterCommand(Config.OpenCommand, function()
    if isOpen then closeInventory() else openInventory() end
end, false)

RegisterCommand(Config.Storage.Command, function(_, args)
    if args and args[1] then openStorage(args[1]) end
end, false)

RegisterCommand(Config.Storage.Saddlebags.Command, function()
    openSaddlebag()
end, false)

CreateThread(function()
    while true do
        local waitMs = 1200
        local playerCoords = GetEntityCoords(PlayerPedId())
        for storageId, point in pairs(Config.Storage.Points or {}) do
            if point.coords then
                local coords = point.coords
                local radius = tonumber(point.radius) or tonumber(Config.Storage.InteractDistance) or 2.0
                local distance = #(playerCoords - coords)
                if distance <= radius + 5.0 then
                    waitMs = 0
                    local visible, screenX, screenY = GetScreenCoordFromWorldCoord(coords.x, coords.y, coords.z + 0.9)
                    if visible then
                        SetTextScale(0.28, 0.28)
                        SetTextCentre(true)
                        SetTextColour(226, 211, 177, 235)
                        DisplayText(CreateVarString(10, 'LITERAL_STRING', ('[E] %s'):format(point.label or 'OPEN STORAGE')), screenX, screenY)
                    end
                    if distance <= radius and IsControlJustReleased(0, 0xCEFD9220) then
                        openStorage(storageId)
                        break
                    end
                end
            end
        end
        Wait(waitMs)
    end
end)

RegisterNetEvent(RESOURCE .. ':client:requestShopOpen', function(shopId)
    openShop(shopId)
end)

RegisterKeyMapping(Config.OpenCommand, 'Open field gear and medical kit', 'keyboard', Config.OpenKey)

RegisterNUICallback('close', function(_, callback)
    closeInventory()
    callback({ ok = true })
end)

RegisterNUICallback('refresh', function(_, callback)
    requestState()
    callback({ ok = true })
end)

RegisterNUICallback('organize', function(_, callback)
    TriggerServerEvent(RESOURCE .. ':server:organize')
    callback({ ok = true })
end)

RegisterNUICallback('moveItem', function(data, callback)
    TriggerServerEvent(RESOURCE .. ':server:moveItem', data)
    callback({ ok = true })
end)

RegisterNUICallback('requestNearbyPlayers', function(_, callback)
    TriggerServerEvent(RESOURCE .. ':server:requestNearbyPlayers')
    callback({ ok = true })
end)

RegisterNUICallback('itemAction', function(data, callback)
    TriggerServerEvent(RESOURCE .. ':server:itemAction', data)
    callback({ ok = true })
end)

RegisterNUICallback('moneyAction', function(data, callback)
    TriggerServerEvent(RESOURCE .. ':server:moneyAction', data)
    callback({ ok = true })
end)

RegisterNUICallback('useMedical', function(data, callback)
    TriggerServerEvent(RESOURCE .. ':server:useMedical', data)
    callback({ ok = true })
end)

RegisterNUICallback('assignQuickSlot', function(data, callback)
    TriggerServerEvent(RESOURCE .. ':server:assignQuickSlot', data)
    callback({ ok = true })
end)

RegisterNUICallback('medicAction', function(data, callback)
    TriggerServerEvent(RESOURCE .. ':server:medicAction', data.action, data.id, data.itemId, data.part)
    callback({ ok = true })
end)

RegisterNUICallback('medicTeleport', function(data, callback)
    local destination = tostring(data and data.destination or '')
    if destination == '' then
        callback({ ok = false })
        return
    end
    TriggerServerEvent(RESOURCE .. ':server:medicTeleport', destination)
    callback({ ok = true })
end)

RegisterNUICallback('shopTrade', function(data, callback)
    TriggerServerEvent(RESOURCE .. ':server:shopTrade', data.action, data.item, data.count)
    callback({ ok = true })
end)

RegisterNUICallback('shopRefresh', function(_, callback)
    TriggerServerEvent(RESOURCE .. ':server:refreshShop')
    callback({ ok = true })
end)

RegisterNUICallback('openShopkeeper', function(_, callback)
    TriggerServerEvent(RESOURCE .. ':server:openShopkeeper')
    callback({ ok = true })
end)

RegisterNUICallback('shopkeeperAction', function(data, callback)
    TriggerServerEvent(RESOURCE .. ':server:shopkeeperAction', data)
    callback({ ok = true })
end)

RegisterNUICallback('storageTransfer', function(data, callback)
    TriggerServerEvent(RESOURCE .. ':server:storageTransfer', data)
    callback({ ok = true })
end)

RegisterNUICallback('storageRefresh', function(_, callback)
    TriggerServerEvent(RESOURCE .. ':server:refreshStorage')
    callback({ ok = true })
end)

RegisterNUICallback('storageClose', function(_, callback)
    TriggerServerEvent(RESOURCE .. ':server:closeStorage')
    currentPage = 'gear'
    callback({ ok = true })
end)

RegisterNUICallback('saveSettings', function(data, callback)
    local safe = {
        font = tostring(data.font or 'condensed'),
        fontScale = math.max(0.85, math.min(1.2, tonumber(data.fontScale) or 1.0)),
        uiScale = math.max(0.7, math.min(1.0, tonumber(data.uiScale) or 1.0))
    }
    SetResourceKvp('arachnid_medic_inventory_shopkeeper:settings', json.encode(safe))
    callback({ ok = true })
end)

RegisterNetEvent(RESOURCE .. ':client:state', function(state)
    local weight = tonumber(state and state.weight) or 0
    local maxWeight = math.max(0.01, tonumber(state and state.maxWeight) or 35.0)
    local bands = state and state.weightBands or Config.WeightBands or {}
    local immobileAt = tonumber(bands.immobileAtPercent) or tonumber(Config.WeightBands.ImmobileAtPercent) or 100
    movementLocked = weight >= maxWeight * immobileAt / 100
    SendNUIMessage({ type = 'state', state = state })
end)

RegisterNetEvent(RESOURCE .. ':client:medicalUpdate', function(body)
    SendNUIMessage({ type = 'medical', body = body })
end)

RegisterNetEvent(RESOURCE .. ':client:toast', function(message)
    SendNUIMessage({ type = 'toast', message = message })
end)

RegisterNetEvent(RESOURCE .. ':client:nearbyPlayers', function(players)
    SendNUIMessage({ type = 'nearbyPlayers', players = players or {} })
end)

RegisterNetEvent(RESOURCE .. ':client:worldDrops', function(drops)
    worldDrops = type(drops) == 'table' and drops or {}
end)

RegisterNetEvent(RESOURCE .. ':client:worldDropsChanged', function()
    TriggerServerEvent(RESOURCE .. ':server:requestWorldDrops')
end)

RegisterNetEvent(RESOURCE .. ':client:shopState', function(data)
    if not isOpen then
        isOpen = true
        SetNuiFocus(true, true)
        SendNUIMessage({ type = 'open' })
        sendSettings()
    end
    currentPage = 'shop'
    SendNUIMessage({ type = 'openShop', data = data })
end)

RegisterNetEvent(RESOURCE .. ':client:shopResult', function(result)
    SendNUIMessage({ type = 'shopResult', result = result })
end)

RegisterNetEvent(RESOURCE .. ':client:shopkeeperState', function(data)
    if not isOpen then
        isOpen = true
        SetNuiFocus(true, true)
        SendNUIMessage({ type = 'open' })
        sendSettings()
    end
    currentPage = 'shopkeeper'
    SendNUIMessage({ type = 'openShopkeeper', data = data })
end)

RegisterNetEvent(RESOURCE .. ':client:shopkeeperResult', function(result)
    SendNUIMessage({ type = 'shopkeeperResult', result = result })
end)

RegisterNetEvent(RESOURCE .. ':client:storageState', function(data)
    if not isOpen then
        isOpen = true
        SetNuiFocus(true, true)
        SendNUIMessage({ type = 'open' })
        sendSettings()
    end
    currentPage = 'storage'
    SendNUIMessage({ type = 'openStorage', data = data })
end)

RegisterNetEvent(RESOURCE .. ':client:openMedic', function(state)
    openMedicMenu(state)
end)

RegisterNetEvent(RESOURCE .. ':client:medicState', function(state)
    SendNUIMessage({ type = 'medicState', state = state })
end)

RegisterNetEvent(RESOURCE .. ':client:medicAccess', function(available)
    SendNUIMessage({ type = 'medicAccess', available = available == true })
end)

RegisterNetEvent(RESOURCE .. ':client:medicTeleport', function(destination)
    if type(destination) ~= 'table' then return end
    local x, y, z = tonumber(destination.x), tonumber(destination.y), tonumber(destination.z)
    if not x or not y or not z then return end

    closeInventory()
    local teleportSettings = Config.Medics.Teleport or {}
    local fadeMs = math.max(0, math.min(2000, tonumber(teleportSettings.FadeDurationMs) or 350))
    local ped = PlayerPedId()
    if DoScreenFadeOut then
        DoScreenFadeOut(fadeMs)
        while IsScreenFadingOut and IsScreenFadingOut() do Wait(0) end
    end

    local target = ped
    local mount = GetMount and GetMount(ped) or 0
    if teleportSettings.BringHorse == true and mount and mount ~= 0 and DoesEntityExist(mount) then
        target = mount
    end

    if FreezeEntityPosition then FreezeEntityPosition(target, true) end
    if RequestCollisionAtCoord then RequestCollisionAtCoord(x, y, z) end
    SetEntityCoords(target, x, y, z, false, false, false, false)
    SetEntityHeading(target, tonumber(destination.heading) or 0.0)

    local timeout = GetGameTimer() + 5000
    while HasCollisionLoadedAroundEntity and not HasCollisionLoadedAroundEntity(target) and GetGameTimer() < timeout do
        if RequestCollisionAtCoord then RequestCollisionAtCoord(x, y, z) end
        Wait(50)
    end
    if FreezeEntityPosition then FreezeEntityPosition(target, false) end
    if DoScreenFadeIn then DoScreenFadeIn(fadeMs) end
    TriggerEvent(RESOURCE .. ':client:toast', ('Doctor travel complete · %s'):format(destination.label or 'TOWN'))
end)

local function clearDoctorRoute()
    doctorRouteActive = false
    doctorRouteToken = doctorRouteToken + 1
    if ClearGpsMultiRoute then ClearGpsMultiRoute() end
    if SetGpsMultiRouteRender then SetGpsMultiRouteRender(false) end
    if doctorRouteBlip then
        if RemoveBlip then RemoveBlip(doctorRouteBlip) end
        doctorRouteBlip = nil
    end
end

RegisterNetEvent(RESOURCE .. ':client:setDoctorWaypoint', function(coords)
    if type(coords) ~= 'table' or not coords.x or not coords.y or not coords.z then return end

    clearDoctorRoute()
    if BlipAddForCoords and SetBlipSprite and SetBlipName then
        local ok, blip = pcall(function()
            local marker = BlipAddForCoords(GetHashKey('BLIP_STYLE_PICKUP_WEAPON'), coords.x + 0.0, coords.y + 0.0, coords.z + 0.0)
            SetBlipSprite(marker, GetHashKey('blip_shop_doctor'), true)
            SetBlipName(marker, 'Downed Patient')
            return marker
        end)
        if ok then doctorRouteBlip = blip end
    end

    local hasRouteNatives = StartGpsMultiRoute and AddPointToGpsMultiRoute and SetGpsMultiRouteRender and ClearGpsMultiRoute
    if not hasRouteNatives then
        TriggerEvent(RESOURCE .. ':client:toast', doctorRouteBlip and 'Patient pin marked on your RDR2 map.' or 'This RedM build does not expose map route natives.')
        return
    end

    doctorRouteActive = true
    doctorRouteToken = doctorRouteToken + 1
    local routeToken = doctorRouteToken
    ClearGpsMultiRoute()
    StartGpsMultiRoute(GetHashKey('COLOR_RED'), true, true)
    AddPointToGpsMultiRoute(coords.x + 0.0, coords.y + 0.0, coords.z + 0.0)
    SetGpsMultiRouteRender(true)
    CreateThread(function()
        local startedAt = GetGameTimer()
        while doctorRouteActive and routeToken == doctorRouteToken do
            Wait(1500)
            local playerCoords = GetEntityCoords(PlayerPedId())
            local destination = vector3(coords.x + 0.0, coords.y + 0.0, coords.z + 0.0)
            if #(playerCoords - destination) <= 5.0 or GetGameTimer() - startedAt >= 600000 then
                clearDoctorRoute()
            end
        end
    end)
end)

RegisterNetEvent(RESOURCE .. ':client:clearDoctorRoute', function()
    clearDoctorRoute()
end)

CreateThread(function()
    while true do
        local waitMs = 6500
        if Config.PlayerActions and Config.PlayerActions.Enabled then
            local now = GetGameTimer()
            if now - lastDropRequest >= 6500 then
                lastDropRequest = now
                TriggerServerEvent(RESOURCE .. ':server:requestWorldDrops')
            end
            local playerCoords = GetEntityCoords(PlayerPedId())
            local visibleDistance = tonumber(Config.PlayerActions.DropVisibleDistance) or 14.0
            local pickupDistance = tonumber(Config.PlayerActions.DropPickupDistance) or 1.8
            for _, drop in ipairs(worldDrops) do
                local destination = vector3(drop.x + 0.0, drop.y + 0.0, drop.z + 0.0)
                local distance = #(playerCoords - destination)
                if distance <= visibleDistance then
                    waitMs = 0
                    local visible, screenX, screenY = GetScreenCoordFromWorldCoord(drop.x, drop.y, drop.z + 0.35)
                    if visible then
                        SetTextScale(distance <= pickupDistance and 0.31 or 0.25, distance <= pickupDistance and 0.31 or 0.25)
                        SetTextCentre(true)
                        SetTextColour(226, 211, 177, 235)
                        local prompt = distance <= pickupDistance and ('[E] PICK UP · %s ×%s'):format(drop.label, drop.amount) or ('GOODS · %s ×%s'):format(drop.label, drop.amount)
                        DisplayText(CreateVarString(10, 'LITERAL_STRING', prompt), screenX, screenY)
                    end
                    if distance <= pickupDistance and now >= lastPickupRequest and IsControlJustReleased(0, 0xCEFD9220) then
                        lastPickupRequest = now + 1200
                        TriggerServerEvent(RESOURCE .. ':server:pickupWorldDrop', drop.id)
                        break
                    end
                end
            end
        end
        Wait(waitMs)
    end
end)

AddEventHandler('onResourceStop', function(resourceName)
    if resourceName == RESOURCE then clearDoctorRoute() end
end)

CreateThread(function()
    while true do
        if movementLocked then
            DisableControlAction(0, 0x4D8FB4C1, true) -- INPUT_MOVE_LR
            DisableControlAction(0, 0xFDA83190, true) -- INPUT_MOVE_UD
            DisableControlAction(0, 0x8FFC75D6, true) -- INPUT_SPRINT
            DisableControlAction(0, 0xD9D0E1C0, true) -- INPUT_JUMP
            DisableControlAction(3, 0x126796EB, true) -- INPUT_HORSE_MOVE_LR
            DisableControlAction(3, 0x3BBDEFEF, true) -- INPUT_HORSE_MOVE_UD
            DisableControlAction(3, 0x5AA007D7, true) -- INPUT_HORSE_SPRINT
            DisableControlAction(0, 0xF1E2852C, true) -- INPUT_VEH_MOVE_LR
            Wait(0)
        else
            Wait(250)
        end
    end
end)

AddEventHandler('onResourceStop', function(resourceName)
    if resourceName == RESOURCE then
        SetNuiFocus(false, false)
    end
end)

exports('Open', openInventory)
exports('OpenShop', openShop)
exports('OpenVorpStore', openVorpStore)
exports('OpenStorage', openStorage)
exports('OpenSaddlebag', openSaddlebag)

