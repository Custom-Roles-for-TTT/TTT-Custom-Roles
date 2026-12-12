AddCSLuaFile()

local hook = hook

local AddHook = hook.Add

------------------
-- ROLE CONVARS --
------------------

local cannibal_is_independent = CreateConVar("ttt_cannibal_is_independent", "0", FCVAR_REPLICATED, "Whether Cannibals should be treated as members of the independent team", 0, 1)
CreateConVar("ttt_cannibal_can_see_jesters", "0", FCVAR_REPLICATED)
CreateConVar("ttt_cannibal_update_scoreboard", "0", FCVAR_REPLICATED)

ROLE_CONVARS[ROLE_CANNIBAL] = {
    {
        cvar = "ttt_cannibal_notify_mode",
        type = ROLE_CONVAR_TYPE_DROPDOWN,
        choices = {"None", "Detective and Traitor", "Traitor", "Detective", "Everyone"},
        isNumeric = true
    },
    {
        cvar = "ttt_cannibal_notify_killer",
        type = ROLE_CONVAR_TYPE_BOOL
    },
    {
        cvar = "ttt_cannibal_notify_sound",
        type = ROLE_CONVAR_TYPE_BOOL
    },
    {
        cvar = "ttt_cannibal_notify_confetti",
        type = ROLE_CONVAR_TYPE_BOOL
    },
    {
        cvar = "ttt_cannibal_is_independent",
        type = ROLE_CONVAR_TYPE_BOOL
    },
    {
        cvar = "ttt_cannibal_eat_cooldown",
        type = ROLE_CONVAR_TYPE_NUM,
        decimal = 0
    },
    {
        cvar = "ttt_cannibal_eat_sound_level",
        type = ROLE_CONVAR_TYPE_NUM,
        decimal = 0
    },
    {
        cvar = "ttt_cannibal_damage_penalty",
        type = ROLE_CONVAR_TYPE_NUM,
        decimal = 2
    },
    {
        cvar = "ttt_cannibal_can_see_jesters",
        type = ROLE_CONVAR_TYPE_BOOL
    },
    {
        cvar = "ttt_cannibal_update_scoreboard",
        type = ROLE_CONVAR_TYPE_BOOL
    },
    {
        cvar = "ttt_cannibal_gains_health",
        type = ROLE_CONVAR_TYPE_BOOL
    },
    {
        cvar = "ttt_cannibal_gained_health_percentage",
        type = ROLE_CONVAR_TYPE_NUM
    },
    {
        cvar = "ttt_cannibal_digestion",
        type = ROLE_CONVAR_TYPE_BOOL
    },
    {
        cvar = "ttt_cannibal_digestion_time",
        type = ROLE_CONVAR_TYPE_NUM
    },
    {
        cvar = "ttt_cannibal_digestion_corpse",
        type = ROLE_CONVAR_TYPE_BOOL
    },
    {
        cvar = "ttt_cannibal_digestion_poop",
        type = ROLE_CONVAR_TYPE_BOOL
    },
    {
        cvar = "ttt_cannibal_digestion_poop_sound",
        type = ROLE_CONVAR_TYPE_BOOL
    },
    {
        cvar = "ttt_cannibal_digestion_poop_sound_level",
        type = ROLE_CONVAR_TYPE_NUM,
        decimal = 0
    }
}

-------------------
-- ROLE FEATURES --
-------------------

AddHook("TTTUpdateRoleState", "Cannibal_TTTUpdateRoleState", function()
    local is_independent = cannibal_is_independent:GetBool()
    INDEPENDENT_ROLES[ROLE_CANNIBAL] = is_independent
    JESTER_ROLES[ROLE_CANNIBAL] = not is_independent
end)

AddHook("TTTPrepareRound", "Cannibal_Shared_TTTPrepareRound", function()
    if not util.CanRoleSpawn(ROLE_CANNIBAL) then return end

    -- Add radio sounds
    if not TRADIO.Sounds.caneat then
        TRADIO.AddNewSound("caneat", {
            name = "radio_can_eat",
            name_params = { cannibal = ROLE_STRINGS[ROLE_CANNIBAL] },
            sound = {
                Sound("cannibal/eat1.wav"),
                Sound("cannibal/eat2.wav"),
                Sound("cannibal/eat3.wav")
            }
        })
    end

    -- Only show the poop sounds if digestion, poop, and poop sound are all enabled
    if not TRADIO.Sounds.canpoop and
            cvars.Bool("ttt_cannibal_digestion") and
            cvars.Bool("ttt_cannibal_digestion_poop") and
            cvars.Bool("ttt_cannibal_digestion_poop_sound") then
        TRADIO.AddNewSound("canpoop", {
            name = "radio_can_poop",
            name_params = { cannibal = ROLE_STRINGS[ROLE_CANNIBAL] },
            sound = {
                Sound("cannibal/poop1.wav"),
                Sound("cannibal/poop2.wav"),
                Sound("cannibal/poop3.wav"),
                Sound("cannibal/poop4.wav"),
                Sound("cannibal/poop5.wav"),
                Sound("cannibal/poop6.wav")
            }
        })
    end
end)