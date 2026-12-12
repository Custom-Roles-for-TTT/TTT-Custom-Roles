AddCSLuaFile()

local hook = hook
local math = math
local net = net
local player = player
local table = table
local timer = timer

local AddHook = hook.Add
local PlayerIterator = player.Iterator
local TableInsert = table.insert

util.AddNetworkString("TTT_VindicatorTeamChange")
util.AddNetworkString("TTT_VindicatorActive")
util.AddNetworkString("TTT_VindicatorSuccess")
util.AddNetworkString("TTT_VindicatorFail")

-------------
-- CONVARS --
-------------

local vindicator_respawn_delay = CreateConVar("ttt_vindicator_respawn_delay", "5", FCVAR_NONE, "Delay between the vindicator dying and respawning in seconds", 0, 30)
local vindicator_respawn_health = CreateConVar("ttt_vindicator_respawn_health", "100", FCVAR_NONE, "The amount of health a vindicator will respawn with", 1, 200)
local vindicator_announcement_mode = CreateConVar("ttt_vindicator_announcement_mode", "1", FCVAR_NONE, "Who is notified when the vindicator respawns", 0, 2)
local vindicator_prevent_revival = CreateConVar("ttt_vindicator_prevent_revival", "0", FCVAR_NONE)

local vindicator_target_suicide_success = GetConVar("ttt_vindicator_target_suicide_success")
local vindicator_kill_on_fail = GetConVar("ttt_vindicator_kill_on_fail")
local vindicator_kill_on_success = GetConVar("ttt_vindicator_kill_on_success")
local vindicator_reset_on_success = GetConVar("ttt_vindicator_reset_on_success")
local vindicator_reset_win_on_success = GetConVar("ttt_vindicator_reset_win_on_success")
local vindicator_target_only_damage = GetConVar("ttt_vindicator_target_only_damage")

-------------------
-- ROLE FEATURES --
-------------------

local function ActivateVindicator(vindicator, target)
    if not vindicator:IsVindicator() then return end

    SetVindicatorTeam(true)
    vindicator:SetNWBool("VindicatorIsRespawning", false)

    net.Start("TTT_VindicatorActive")
        net.WriteString(vindicator:Nick())
        net.WriteString(target:Nick())
    net.Broadcast()

    if not target:Alive() then
        vindicator:QueueMessage(MSG_PRINTBOTH, "Your target has already died so you will not be respawned.")
        return
    end

    local body = vindicator.server_ragdoll or vindicator:GetRagdollEntity()
    if IsValid(body) then
        body:Remove()
    end
    vindicator:SpawnForRound(true)
    vindicator:SetHealth(vindicator_respawn_health:GetInt())

    local spawns = GetSpawnEnts(true, false)
    local furthestSpawn = nil
    local furthestDistance = 0
    for _, spawn in ipairs(spawns) do
        local distance = spawn:GetPos():DistToSqr(target:GetPos())
        if distance > furthestDistance then
            furthestSpawn = spawn
            furthestDistance = distance
        end
    end
    if IsValid(furthestSpawn) then
        local furthestPos = furthestSpawn:GetPos()
        vindicator:SetPos(FindRespawnLocation(furthestPos) or furthestPos)
    end

    local vect = target:GetPos() - vindicator:GetPos()
    vindicator:SetEyeAngles(vect:Angle())

    if target:IsJesterTeam() then
        vindicator:SetNWString("VindicatorTarget", "")
        SetVindicatorTeam(false)
        vindicator:QueueMessage(MSG_PRINTBOTH, "Your target has changed to a new role that you should not kill. You have calmed your need for revenge.")
        return
    end

    vindicator:QueueMessage(MSG_PRINTBOTH, "Hunt down your killer and get your revenge!")
    local mode = vindicator_announcement_mode:GetInt()
    if mode > VINDICATOR_ANNOUNCE_NONE then
        local roleStr = string.Capitalize(ROLE_STRINGS_EXT[ROLE_VINDICATOR])
        target:QueueMessage(MSG_PRINTBOTH, roleStr .. " (" .. vindicator:Nick() .. ") has respawned and is hunting you down!")

        if mode == VINDICATOR_ANNOUNCE_ALL then
            for _, ply in PlayerIterator() do
                if ply ~= vindicator and ply ~= target then
                    ply:PrintMessage(HUD_PRINTTALK, roleStr .. " (" .. vindicator:Nick() .. ") has respawned and is hunting down " .. target:Nick() .. "!")
                end
            end
        end
    end
end

local function IsWorkingVindicator(ply)
    return ply:IsActiveVindicator() and ply:IsRoleActive() and not ply:IsRoleAbilityDisabled()
end

local function Vindicator_ScalePlayerDamage(victim, hitgroup, dmg)
    if not vindicator_target_only_damage:GetBool() then return end

    local attacker = dmg:GetAttacker()
    if not (IsValid(victim) and victim:IsPlayer() and IsValid(attacker) and attacker:IsPlayer()) then return end

    -- Vindicator can only damage their target
    if IsWorkingVindicator(attacker) and attacker:GetNWString("VindicatorTarget", "") ~= victim:SteamID64() then
        dmg:SetDamage(0)
    end

    -- Vindicator can only be damaged by their target
    if IsWorkingVindicator(victim) and victim:GetNWString("VindicatorTarget", "") ~= attacker:SteamID64() then
        dmg:SetDamage(0)
    end

    -- Vindicator target can only damage their Vindicator
    for _, ply in PlayerIterator() do
        if IsWorkingVindicator(ply) and ply:GetNWString("VindicatorTarget", "") == attacker:SteamID64() and victim ~= ply then
            dmg:SetDamage(0)
        end
    end

    -- Vindicator target can only be damaged by their Vindicator
    for _, ply in PlayerIterator() do
        if IsWorkingVindicator(ply) and ply:GetNWString("VindicatorTarget", "") == victim:SteamID64() and attacker ~= ply then
            dmg:SetDamage(0)
        end
    end
end

local function ShouldEmit(ply, att)
    if IsWorkingVindicator(ply) and ply:GetNWString("VindicatorTarget", "") ~= att:SteamID64() then
        return true
    end

    for _, v in PlayerIterator() do
        if v ~= att and IsWorkingVindicator(v) and v:GetNWString("VindicatorTarget", "") == ply:SteamID64() then
            return true
        end
    end

    return false
end

local function Vindicator_TTTDrawHitMarker(ent, dmginfo)
    if not vindicator_target_only_damage:GetBool() then return end

    local att = dmginfo:GetAttacker()
    if ShouldEmit(ent, att) then
        return true, false, true, false
    end
end

local function OnVindicatorSuccess(vindicator, target, msg)
    -- Mark the vindicator as winning if they aren't resetting or they are resetting but they aren't resetting their win state
    if not vindicator_reset_on_success:GetBool() or not vindicator_reset_win_on_success:GetBool() then
        vindicator:SetNWBool("VindicatorSuccess", true)
    end
    vindicator:QueueMessage(MSG_PRINTBOTH, msg)
    net.Start("TTT_VindicatorSuccess")
    net.WriteString(vindicator:Nick())
    net.WriteString(target:Nick())
    net.Broadcast()

    if vindicator_reset_on_success:GetBool() then
        vindicator:SetNWString("VindicatorTarget", "")
        SetVindicatorTeam(false)
        vindicator:QueueMessage(MSG_PRINTBOTH, "You have gotten your revenge and will now return to your peaceful existence.")
    elseif not vindicator_prevent_revival:GetBool() and vindicator_kill_on_success:GetBool() then
        vindicator:Kill()
        vindicator:QueueMessage(MSG_PRINTBOTH, "You can now rest in peace having achieved your goal.")
    end
end

local function Vindicator_PlayerDeath(victim, infl, attacker)
    local valid_kill = IsPlayer(attacker) and GetRoundState() == ROUND_ACTIVE
    local handled = false
    if valid_kill then
        if victim:IsVindicator() and not victim:IsRoleActive() and attacker ~= victim and not victim:IsRoleAbilityDisabled() then
            if attacker:IsVictimChangingRole(victim) then return end

            victim:SetNWBool("VindicatorIsRespawning", true)
            victim:SetNWString("VindicatorTarget", attacker:SteamID64())

            local delay = vindicator_respawn_delay:GetInt()
            if delay == 0 then
                ActivateVindicator(victim, attacker)
            else
                victim:QueueMessage(MSG_PRINTBOTH, "You will be respawned in " .. delay .. " second(s)", math.min(delay, 5))
                timer.Create("VindicatorRespawn" .. victim:SteamID64(), delay, 1, function()
                    ActivateVindicator(victim, attacker)
                end)
            end
            handled = true
        elseif attacker:IsVindicator() and victim:SteamID64() == attacker:GetNWString("VindicatorTarget", "") and not attacker:IsRoleAbilityDisabled() then
            OnVindicatorSuccess(attacker, victim, "You have successfully killed your target.")
            handled = true
        end
    end

    -- Either the attacker or the victim was a vindicator and we have handled the logic above
    if handled then return end

    -- If we have already checked the attacker v. victim options, we know neither are a vindicator
    -- Check if the victim is a vindicator's target
    for _, ply in PlayerIterator() do
        if ply:IsActiveVindicator() and victim:SteamID64() == ply:GetNWString("VindicatorTarget", "") and not ply:IsRoleAbilityDisabled() then
            if attacker == victim and vindicator_target_suicide_success:GetBool() then
                OnVindicatorSuccess(ply, victim, "Your target finished the job for you and has killed themselves.")
            else
                ply:QueueMessage(MSG_PRINTBOTH, "Your target was killed by someone else and you have failed.")
                net.Start("TTT_VindicatorFail")
                net.WriteString(ply:Nick())
                net.WriteString(victim:Nick())
                net.Broadcast()
                if not vindicator_prevent_revival:GetBool() and vindicator_kill_on_fail:GetBool() then
                    ply:Kill()
                    ply:QueueMessage(MSG_PRINTBOTH, "Having failed to take revenge, you must return to death.")
                end
            end
        end
    end
end

local function Vindicator_TTTStopPlayerRespawning(ply)
    if not IsPlayer(ply) then return end
    if ply:Alive() then return end

    if ply:GetNWBool("VindicatorIsRespawning", false) then
        timer.Remove("VindicatorRespawn" .. ply:SteamID64())
        ply:SetNWBool("VindicatorIsRespawning", false)
    end
end

local function Vindicator_TTTDeathNotifyOverride(victim, inflictor, attacker, reason, killerName, role)
    if GetRoundState() ~= ROUND_ACTIVE then return end
    if not IsValid(inflictor) or not IsValid(attacker) then return end
    if not attacker:IsPlayer() then return end
    if victim == attacker then return end
    if not victim:IsVindicator() then return end
    if victim:IsRoleActive() then return end

    return reason, killerName, ROLE_NONE
end

local function HandleVindicatorMidRound(ply)
    if not IsPlayer(ply) then return end

    local target = player.GetBySteamID64(ply:GetNWString("VindicatorTarget", ""))
    if not IsPlayer(target) then
        if not ply:IsIndependentTeam() then return end
        SetVindicatorTeam(false)
    elseif not ply:IsIndependentTeam() then
        SetVindicatorTeam(true)
    end
end

AddHook("TTTPlayerRoleChanged", "Vindicator_TTTPlayerRoleChanged", function(ply, oldRole, newRole)
    if oldRole == newRole then return end

    -- Do these checks regardless of the current team of the role in case we swap and swap back,
    -- we want the original Vindicator to have their same first target
    if oldRole == ROLE_VINDICATOR then
        local vindicator = player.GetLivingRole(ROLE_VINDICATOR)
        HandleVindicatorMidRound(vindicator)
    elseif newRole == ROLE_VINDICATOR then
        HandleVindicatorMidRound(ply)
    -- If the player has changed to a role you shouldn't kill
    elseif ply:IsJesterTeam() then
        local plySid64 = ply:SteamID64()
        -- Find activated vindicators who have this player as their target
        for _, p in PlayerIterator() do
            if not p:Alive() or p:IsSpec() then continue end
            if not p:IsVindicator() or not p:IsRoleActive() then continue end

            local targetSid64 = p:GetNWString("VindicatorTarget", "")
            -- Then clear their target and swap them back to being innocent
            if plySid64 == targetSid64 then
                p:SetNWString("VindicatorTarget", "")
                SetVindicatorTeam(false)
                p:QueueMessage(MSG_PRINTBOTH, "Your target has changed to a new role that you should not kill. You have calmed your need for revenge.")
            end
        end
    end
end)

----------------
-- DEATH LINK --
----------------

AddHook("TTTBeginRound", "Vindicator_TTTBeginRound", function()
    timer.Create("TTTVindicatorTimer", 0.1, 0, function()
        if vindicator_prevent_revival:GetBool() then
            for _, v in PlayerIterator() do
                if not v:IsActiveVindicator() then continue end

                local target_sid64 = v:GetNWString("VindicatorTarget", "")
                if #target_sid64 == 0 then continue end

                local target = player.GetBySteamID64(target_sid64)
                if not IsPlayer(target) or target:IsActive() then continue end

                local success = v:GetNWBool("VindicatorSuccess", false)
                if (success and not vindicator_kill_on_success:GetBool()) or (not success and not vindicator_kill_on_fail:GetBool()) then continue end

                v:Kill()
                if success then
                    v:QueueMessage(MSG_PRINTBOTH, "You can now rest in peace having achieved your goal.")
                else
                    v:QueueMessage(MSG_PRINTBOTH, "Having failed to take revenge, you must return to death.")
                end
            end
        end
    end)
end)

--------------------------
-- DISCONNECTION CHECKS --
--------------------------

local function Vindicator_PlayerDisconnected(ply)
    local sid64 = ply:SteamID64()

    for _, v in PlayerIterator() do
        if v:GetNWString("VindicatorTarget", "") == sid64 and not v:GetNWBool("VindicatorSuccess", false) then
            v:QueueMessage(MSG_PRINTBOTH, "Your target has disconnected so you have rejoined the innocent team!")
            SetVindicatorTeam(false)
            v:SetNWString("VindicatorTarget", "")

            -- If this vindicator is currently in the respawn delay, stop the timer and respawn them immediately instead
            if v:GetNWBool("VindicatorIsRespawning", false) then
                v:SetNWBool("VindicatorIsRespawning", false)
                timer.Remove("VindicatorRespawn" .. v:SteamID64())

                local body = v.server_ragdoll or v:GetRagdollEntity()
                if IsValid(body) then
                    body:Remove()
                end
                v:SpawnForRound(true)
                v:SetHealth(vindicator_respawn_health:GetInt())
            end
        end
    end
end

----------------
-- WIN CHECKS --
----------------

local function HandleVindicatorWinBlock(win_type)
    if win_type == WIN_NONE then return win_type end

    local vindicator
    for _, ply in PlayerIterator() do
        if ply:IsVindicator() then
            vindicator = ply
            break
        end
    end

    if not IsPlayer(vindicator) then return win_type end
    -- If we have a vindicator but they are dead and not respawning then don't block the win
    if not vindicator:Alive() and not vindicator:IsRespawning() then return win_type end

    local sid64 = vindicator:GetNWString("VindicatorTarget", "")
    local target = player.GetBySteamID64(sid64)

    -- If the vindicator's target is dead they cannot win so don't block the win
    if not IsPlayer(target) or not target:Alive() then return win_type end

    -- If the vindicator is paired with their target and they would win together, let that happen
    local lover = vindicator:GetNWString("TTTCupidLover", "")
    if win_type == WIN_CUPID and #lover > 0 and lover == sid64 then return win_type end

    -- Otherwise, block the win and give them a chance
    return WIN_NONE
end

local function Vindicator_TTTWinCheckBlocks(win_blocks)
    TableInsert(win_blocks, HandleVindicatorWinBlock)
end

local function Vindicator_TTTCheckForWin()
    local vindicator_win = false
    local other_alive = false
    for _, ply in PlayerIterator() do
        if ply:IsVindicator() then
            if ply:GetNWBool("VindicatorSuccess", false) then
                vindicator_win = true
            end
        elseif ply:IsActive() and not ply:ShouldActLikeJester() and not ROLE_HAS_PASSIVE_WIN[ply:GetRole()] then
            other_alive = true
        end
    end

    if vindicator_win and not other_alive then
        return WIN_VINDICATOR
    end
end

local function Vindicator_TTTPrintResultMessage(type)
    if type == WIN_VINDICATOR then
        LANG.Msg("win_vindicator", { role = ROLE_STRINGS[ROLE_VINDICATOR] })
        ServerLog("Result: " .. ROLE_STRINGS[ROLE_VINDICATOR] .. " wins.\n")
        return true
    end
end

-------------
-- CLEANUP --
-------------

AddHook("TTTPrepareRound", "Vindicator_PrepareRound", function()
    SetVindicatorTeam(false)
    for _, ply in PlayerIterator() do
        ply:SetNWString("VindicatorTarget", "")
        ply:SetNWBool("VindicatorSuccess", false)
        ply:SetNWBool("VindicatorIsRespawning", false)
        timer.Remove("VindicatorRespawn" .. ply:SteamID64())
    end
    timer.Remove("TTTVindicatorTimer")
end)

------------------
-- REGISTRATION --
------------------

ROLE_REGISTERED_HOOKS[ROLE_VINDICATOR] = {
    ["PlayerDeath"] = Vindicator_PlayerDeath,
    ["PlayerDisconnected"] = Vindicator_PlayerDisconnected,
    ["ScalePlayerDamage"] = Vindicator_ScalePlayerDamage,
    ["TTTCheckForWin"] = Vindicator_TTTCheckForWin,
    ["TTTDeathNotifyOverride"] = Vindicator_TTTDeathNotifyOverride,
    ["TTTDrawHitMarker"] = Vindicator_TTTDrawHitMarker,
    ["TTTPrintResultMessage"] = Vindicator_TTTPrintResultMessage,
    ["TTTStopPlayerRespawning"] = Vindicator_TTTStopPlayerRespawning,
    ["TTTWinCheckBlocks"] = Vindicator_TTTWinCheckBlocks
}