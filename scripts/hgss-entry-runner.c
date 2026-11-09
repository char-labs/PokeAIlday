/* Offline adapter for the pinned pret PokemonAnim interpreter. Never linked into the app. */
#include <assert.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef uint8_t u8;
typedef uint16_t u16;
typedef uint32_t u32;
typedef int BOOL;
typedef void SysTask;
enum HeapID { HEAP_EXPORT };
#define TRUE 1
#define FALSE 0
#define GF_ASSERT assert
#define MI_CpuClear8(p,n) memset(p,0,n)
#define MON_AFFINE_SCALE(x) ((x)*256)
#define FX_Whole(x) ((x)>>12)
#define MON_SPRITE_X_CENTER 0
#define MON_SPRITE_Y_CENTER 1
#define MON_SPRITE_ROTATION_Z 9
#define MON_SPRITE_X_PIVOT 10
#define MON_SPRITE_SCALE_X 12
#define MON_SPRITE_SCALE_Y 13
#define NARC_INDEX_POKEANIME__PL_POKE_ANM 90
#include "entry-constants.h"
typedef struct { int attrs[64], fade, current, end, delay, counter, color, amount; } PokemonSprite;
static int PokemonSprite_GetAttribute(PokemonSprite *s, int a) { assert(a>=0 && a<64); return s->attrs[a]; }
static void PokemonSprite_SetAttribute(PokemonSprite *s,int a,int v) { assert(a>=0 && a<64); s->attrs[a]=v; }
static void PokemonSprite_AddAttribute(PokemonSprite *s,int a,int v) { PokemonSprite_SetAttribute(s,a,PokemonSprite_GetAttribute(s,a)+v); }
static void PokemonSprite_StartFade(PokemonSprite *s,int a,int b,int d,int c) { s->fade=1;s->current=a;s->end=b;s->delay=d;s->counter=0;s->color=c; }
static int PokemonSprite_IsFadeActive(PokemonSprite *s) { return s->fade; }
static void *Heap_Alloc(enum HeapID h,size_t n) { return calloc(1,n); }
static void Heap_Free(void *p) { (void)p; }
static void SysTask_Done(SysTask *t) { (void)t; }
static SysTask *SysTask_Start(void (*f)(SysTask *,void *),void *p,int n) { return NULL; }
static void *NARC_AllocAtEndAndReadWholeMemberByIndexPair(int a,int b,enum HeapID h) { abort(); }
/* Nitro indexes a 4096-entry signed fx16 table. */
static int FX_SinIdx(u16 a) { return (int)lround(sin((a>>4)*2.0*acos(-1.0)/4096)*4096); }
static int FX_CosIdx(u16 a) { return FX_SinIdx((u16)(a+16384)); }
#include "entry-types.h"
#include "entry-interpreter.c"
int main(int argc,char **argv) {
    assert(argc==3);
    FILE *f=fopen(argv[1],"rb"); assert(f);
    u32 script[8192]; size_t count=fread(script,4,8192,f); fclose(f); assert(count>0);
    PokemonSprite sprite={0}; sprite.attrs[12]=sprite.attrs[13]=256;
    PokemonAnim anim={0}; anim.sprite=&sprite; anim.scriptPtr=script; anim.yNormalization=28; anim.startDelay=atoi(argv[2]);
    printf("[");
    for(int tick=0;tick<4096;tick++) {
        assert(anim.scriptPtr>=script && anim.scriptPtr<script+count);
        Task_RunPokemonAnim(NULL,&anim);
        if(sprite.fade) {
            if(sprite.counter==0) {
                sprite.amount=sprite.current; sprite.counter=sprite.delay;
                if(sprite.current==sprite.end) sprite.fade=0;
                else sprite.current+=sprite.current<sprite.end?1:-1;
            } else sprite.counter--;
        }
        printf("%s[%d,%d,%d,%d,%d,%d,%d,%d]",tick?",":"",sprite.attrs[0],sprite.attrs[1],sprite.attrs[9],sprite.attrs[10],sprite.attrs[12],sprite.attrs[13],sprite.amount,sprite.color);
        if(anim.endAnim) { printf("]\n");return 0; }
    }
    fprintf(stderr,"Unbounded entry script\n");return 1;
}
