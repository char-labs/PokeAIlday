/* Include only in the isolated, explicitly instrumented upstream main.c.
 * Changes scenario setup, never animation scripts, assets or renderer functions.
 */
#include "battle/battle_setup.h"
#include "battle/battle.h"
#include "battle/battle_controller.h"
#include "battle/battle_system.h"
#include "battle/battle_022378C0.h"
#include "battle/battle_02261FD4.h"
#include "constants/maps.h"
#include "constants/sndseq.h"
#include "launch_application.h"
#include "options.h"
#include "pokemon.h"
#include "player_data.h"
#include "sound.h"

extern void ov12_0225A914(BattleSystem *, OpponentData *, MoveAnimation *);

typedef struct HGSSReferenceControl {
    u32 magic;
    u32 status;
    u32 command;
    u32 species[2];
    u32 levels[2];
    u32 moves[2];
    u32 frame;
    u32 battleState;
    u32 context;
    u32 monsters[2];
    u32 moveAddresses[2];
    u32 ppAddresses[2];
    u32 maxPPAddresses[2];
    u32 hpAddresses[2];
    u32 commandAddress;
    u32 currentMoveAddress;
    u32 animationRoot;
    u32 animationActiveAddress;
    u32 requestMove;
    u32 requestActor;
    u32 requestVariant;
    u32 requestTargetSelf;
} HGSSReferenceControl;

volatile HGSSReferenceControl gHGSSReferenceControl = {
    0x48524731, 0, 0, {6, 3}, {42, 100}, {53, 150}
};

typedef struct HGSSReferenceState {
    OverlayManager *child;
    BattleSetup *setup;
    BagCursor *bagCursor;
    BOOL battleSoundLoaded;
} HGSSReferenceState;

static BOOL HGSSReference_Init(OverlayManager *manager, int *state) {
    HGSSReferenceState *data = OverlayManager_CreateAndGetData(manager, sizeof(HGSSReferenceState), HEAP_ID_3);
    MI_CpuClear8(data, sizeof(HGSSReferenceState));
    gHGSSReferenceControl.status = 1;
    return TRUE;
}

static BOOL HGSSReference_Run(OverlayManager *manager, int *state) {
    HGSSReferenceState *data = OverlayManager_GetData(manager);
    gHGSSReferenceControl.frame++;
    if (data->child == NULL && gHGSSReferenceControl.command == 1) {
        Pokemon *mon = AllocMonZeroed(HEAP_ID_3);
        SaveData *save = _02111868.unk_10.saveData;
        int badge;
        for (badge = 0; badge < 8; badge++) PlayerProfile_SetBadgeFlag(Save_PlayerData_GetProfile(save), badge);
        Party *party = SaveArray_Party_Get(save);
        Party_InitWithMaxSize(party, 1);
        CreateMon(mon, gHGSSReferenceControl.species[0], gHGSSReferenceControl.levels[0], 15, TRUE, 255, OT_ID_PRESET, 0);
        MonSetMoveInSlot(mon, gHGSSReferenceControl.moves[0], 0);
        MonSetMoveInSlot(mon, 0, 1); MonSetMoveInSlot(mon, 0, 2); MonSetMoveInSlot(mon, 0, 3);
        Party_AddMon(party, mon);
        data->setup = BattleSetup_New(HEAP_ID_3, BATTLE_TYPE_NONE);
        data->bagCursor = BagCursor_New(HEAP_ID_3);
        sub_02051D18(data->setup, NULL, save, MAP_ROUTE_29, data->bagCursor, NULL);
        data->setup->battleBg = BATTLE_BG_GENERAL;
        data->setup->terrain = TERRAIN_GRASS;
        data->setup->timeOfDay = RTC_TIMEOFDAY_DAY;
        Options_SetTextSpeed(data->setup->options, 2);
        Options_SetBattleScene(data->setup->options, 0);
        CreateMon(mon, gHGSSReferenceControl.species[1], gHGSSReferenceControl.levels[1], 15, TRUE, 255, OT_ID_PRESET, 0);
        MonSetMoveInSlot(mon, gHGSSReferenceControl.moves[1], 0);
        MonSetMoveInSlot(mon, 0, 1); MonSetMoveInSlot(mon, 0, 2); MonSetMoveInSlot(mon, 0, 3);
        BattleSetup_AddMonToParty(data->setup, mon, BATTLER_ENEMY);
        Heap_Free(mon);
        data->child = OverlayManager_New(&gOverlayTemplate_Battle, data->setup, HEAP_ID_3);
        gHGSSReferenceControl.command = 0;
        gHGSSReferenceControl.status = 2;
    }
    if (data->child != NULL && gHGSSReferenceControl.status == 2) {
        BOOL done = OverlayManager_Run(data->child);
        gHGSSReferenceControl.battleState = data->child->proc_state;
        if (data->child->exec_state == 2 && data->child->proc_state == 9) {
            BattleSystem *system = OverlayManager_GetData(data->child);
            if (system != NULL && system->ctx != NULL) {
                // Direct overlay startup bypasses the battle scene's sound group load.
                if (!data->battleSoundLoaded) {
                    data->battleSoundLoaded = GF_Snd_LoadGroup(GROUP_SE_BATTLE);
                    GF_ASSERT(data->battleSoundLoaded);
                }
                BattleContext *context = system->ctx;
                int i;
                gHGSSReferenceControl.context = (u32)context;
                gHGSSReferenceControl.commandAddress = (u32)&context->command;
                gHGSSReferenceControl.currentMoveAddress = (u32)&context->moveNoCur;
                gHGSSReferenceControl.animationRoot = (u32)system->unk8C;
                gHGSSReferenceControl.animationActiveAddress = (u32)system->unk8C + 0x10;
                if (gHGSSReferenceControl.command == 2 && gHGSSReferenceControl.requestMove >= 1 && gHGSSReferenceControl.requestMove <= 467
                    && gHGSSReferenceControl.requestActor <= 1 && *(u32 *)gHGSSReferenceControl.animationActiveAddress == 0) {
                    int actor = gHGSSReferenceControl.requestActor;
                    // Direct playback bypasses the menu exit that clears the selection bob.
                    ov12_02262014(system->opponentData[0]);
                    // Menu idle uses overlay10; source move playback switches back to overlay7.
                    if (system->unk2445 != 0) ov12_02237ED0(system, 0);
                    context->unk_2164 = gHGSSReferenceControl.requestVariant;
                    MoveAnimation animation;
                    MI_CpuClear8(&animation, sizeof(animation));
                    BattleController_SetMoveAnimation(system, context, &animation, 0, 0, actor,
                        gHGSSReferenceControl.requestTargetSelf ? actor : 1 - actor, gHGSSReferenceControl.requestMove);
                    // Use the original animation SysTask, preserving queue creation/callback order.
                    ov12_0225A914(system, system->opponentData[actor], &animation);
                    gHGSSReferenceControl.command = 0;
                }
                for (i = 0; i < 2; i++) {
                    gHGSSReferenceControl.monsters[i] = (u32)&context->battleMons[i];
                    gHGSSReferenceControl.moveAddresses[i] = (u32)&context->battleMons[i].moves[0];
                    gHGSSReferenceControl.ppAddresses[i] = (u32)&context->battleMons[i].movePPCur[0];
                    gHGSSReferenceControl.maxPPAddresses[i] = (u32)&context->battleMons[i].movePP[0];
                    gHGSSReferenceControl.hpAddresses[i] = (u32)&context->battleMons[i].hp;
                }
            }
        }
        if (done) gHGSSReferenceControl.status = 3;
    }
    return FALSE;
}

static BOOL HGSSReference_Exit(OverlayManager *manager, int *state) { return TRUE; }
static const OverlayManagerTemplate gHGSSReferenceApplication = {
    HGSSReference_Init, HGSSReference_Run, HGSSReference_Exit, FS_OVERLAY_ID_NONE
};
