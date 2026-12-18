// trialshield.dll - native helper for the TrialShield UE4SS Lua mod (Dauntless 1.14.7, exe 121407264 bytes)
//
// Why it exists: UE4SS 3.0.1 can not hand a FGameplayTagContainer to a game function (a Lua table arrives with empty
// tag lists, a struct userdata is refused; LuaUObject.cpp push_structproperty / push_arrayproperty at v3.0.1), and the
// game's shieldable_bpc_C:AddShield needs one: the shield's source tag. This DLL makes the call itself, through
// UObject::ProcessEvent, with a real tag container, exactly as the game's own abilities do:
//   AddShield(Value, Priority, Tags, Duration, MaxValue, false, true, Guid)
// with Value = MaxValue = the source's limit. The game clamps each source to its own limit, so a source that is
// already (partly) full only gets what is missing, and later gifts on the platform add nothing past the limit.
//
// How it is used: the Lua mod loads it with package.loadlib(path, "ts_grant") and calls it from its trial-state hook
// (game thread) on the start platform and at the fight start. ts_grant takes no Lua arguments and returns nothing to
// Lua (it never touches the Lua API); it writes what it did to trialshield-<game|server-PORT>.txt next to itself,
// which the Lua mod copies into UE4SS.log.
//
// Addresses (same exe as the launcher's loader d1147.cpp): FName::AppendString 0x2656410, UObject::ProcessEvent
// 0x2861880, GUObjectArray 0x6E59EC0. UE 4.26 layouts as in d1147.cpp (HR/A namespaces).
//
// Build (Zig 0.17): zig c++ -target x86_64-windows-gnu -shared -O2 -o trialshield.dll trialshield.cpp -lkernel32
// AGPL-3.0-only, like the loader it borrows its layouts from.

#include <windows.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <wchar.h>
#include <wctype.h>

namespace A {
    const uintptr_t AppendString   = 0x2656410;   // FName::AppendString(FString&)
    const uintptr_t ProcessEvent   = 0x2861880;   // UObject::ProcessEvent(UFunction*, void*)
    const uintptr_t GUObjectArray  = 0x6E59EC0;
    const uintptr_t Object_Class = 0x10, Object_Name = 0x18, Object_Outer = 0x20;
    const uintptr_t Struct_Super   = 0x40, Struct_ChildProperties = 0x50;
    const uintptr_t FField_Class   = 0x08, FField_Next = 0x20, FField_Name = 0x28;
    const uintptr_t Prop_ElementSize = 0x3C, Prop_Flags = 0x40, Prop_Offset = 0x4C;
    const uintptr_t BoolProp_ByteOffset = 0x79, BoolProp_FieldMask = 0x7B;
    const uintptr_t Func_ParmsSize = 0xB6;        // uint16
    const uint64_t  CPF_Parm = 0x80;
}

struct FString { wchar_t* Data; int32_t Num; int32_t Max; };
struct FName8 { int32_t Index; int32_t Number; };
struct TArrayRaw { void* Data; int32_t Num; int32_t Max; };
struct TagContainer { TArrayRaw GameplayTags; TArrayRaw ParentTags; };

static uintptr_t g_base = 0;
static HMODULE g_self = 0;
template <class T> static T& at(uintptr_t a) { return *(T*)a; }

static bool readable(uintptr_t p, size_t n) {
    if (p < 0x10000) return false;
    MEMORY_BASIC_INFORMATION mbi;
    if (!VirtualQuery((void*)p, &mbi, sizeof(mbi)) || mbi.State != MEM_COMMIT) return false;
    if (mbi.Protect & (PAGE_NOACCESS | PAGE_GUARD)) return false;
    return p + n <= (uintptr_t)mbi.BaseAddress + mbi.RegionSize;
}

// ---------------------------------------------------------------- report file
static char g_out[16384];
static int g_outN = 0;
static void out(const char* fmt, ...) {
    if (g_outN >= (int)sizeof(g_out) - 300) return;
    va_list ap; va_start(ap, fmt);
    g_outN += vsnprintf(g_out + g_outN, sizeof(g_out) - g_outN, fmt, ap);
    va_end(ap);
    if (g_outN < (int)sizeof(g_out) - 2) { g_out[g_outN++] = '\n'; g_out[g_outN] = 0; }
}
static void flush_report() {
    char path[MAX_PATH]; DWORD n = GetModuleFileNameA(g_self, path, MAX_PATH);
    if (!n || n >= MAX_PATH) return;
    char* slash = strrchr(path, '\\'); if (!slash) return; slash[1] = 0;
    char role[64]; const char* srv = getenv("D1147_SERVER");
    if (srv && !strcmp(srv, "1")) { const char* p = getenv("D1147_PORT"); snprintf(role, sizeof(role), "server-%s", p ? p : "x"); }
    else snprintf(role, sizeof(role), "game");
    char file[MAX_PATH + 80]; snprintf(file, sizeof(file), "%strialshield-%s.txt", path, role);
    FILE* f = fopen(file, "wb"); if (!f) return;
    fwrite(g_out, 1, g_outN, f); fclose(f);
}

// ---------------------------------------------------------------- settings.txt (v15, v16)
// One setting, read at every grant from settings.txt next to this DLL:
//   start_shield = 1350 | 1475 | 1600 | 1700
// the start shield of Skarn lantern + Conservation cell (600 + 500) + Frostwulf, so it sets the Frostwulf part:
// 250, 375, 500 or 600 (2, 3, 4 geysers, or full). The Frostwulf amount is passed as the shield's limit too, so
// the game caps it there and the platform rechecks and the fight-start grant never add more.
// v15's "frostwulf = 250/375/500/600" is still understood. Missing file or other value: 1700 (full).
static float frostwulf_setting(char* note, int n) {
    char path[MAX_PATH]; DWORD len = GetModuleFileNameA(g_self, path, MAX_PATH);
    snprintf(note, n, "no settings.txt, 1700");
    if (!len || len >= MAX_PATH) return 600.f;
    char* slash = strrchr(path, '\\'); if (!slash) return 600.f; slash[1] = 0;
    char file[MAX_PATH + 40]; snprintf(file, sizeof(file), "%ssettings.txt", path);
    FILE* f = fopen(file, "rb"); if (!f) return 600.f;
    float v = 600.f; char line[256];
    snprintf(note, n, "settings.txt has no start_shield line, 1700");
    while (fgets(line, sizeof(line), f)) {
        char* p = line; while (*p == ' ' || *p == '\t') p++;
        if (*p == '#') continue;
        int total = 0;
        if (!_strnicmp(p, "start_shield", 12)) p += 12, total = 1;
        else if (!_strnicmp(p, "frostwulf", 9)) p += 9;
        else continue;
        while (*p == ' ' || *p == '\t' || *p == '=' || *p == ':') p++;
        int x = atoi(p);
        if (total) x -= 1100;                           // 1350 -> 250 ... 1700 -> 600
        if (x == 250 || x == 375 || x == 500 || x == 600) { v = (float)x; snprintf(note, n, "settings.txt: %d", x + 1100); }
        else snprintf(note, n, "settings.txt value not 1350/1475/1600/1700, using 1700");
        break;
    }
    fclose(f);
    return v;
}

// ---------------------------------------------------------------- names and objects
static void fname_text(void* fnameAddr, wchar_t* buf, int n) {
    buf[0] = 0;
    static wchar_t room[1100];                     // FName text is at most 1024 characters: the engine never grows this
    FString s = { room, 0, 1100 };
    ((void (*)(void*, FString*))(g_base + A::AppendString))(fnameAddr, &s);
    int k = 0; for (int i = 0; s.Data && i < s.Num && s.Data[i] && k < n - 1; i++) buf[k++] = s.Data[i];
    buf[k] = 0;
}
static bool name_is(void* obj, const wchar_t* want) {
    wchar_t b[128]; fname_text((void*)((uintptr_t)obj + A::Object_Name), b, 128); return wcscmp(b, want) == 0;
}
static bool name_starts(void* obj, const wchar_t* pre) {
    wchar_t b[128]; fname_text((void*)((uintptr_t)obj + A::Object_Name), b, 128); return wcsncmp(b, pre, wcslen(pre)) == 0;
}
static void narrow(const wchar_t* w, char* o, int n) { int k = 0; for (; w[k] && k < n - 1; k++) o[k] = (char)w[k]; o[k] = 0; }

typedef void (*ObjFn)(void* obj, void* ctx);
static int for_each_object(ObjFn fn, void* ctx) {
    uintptr_t arr = g_base + A::GUObjectArray;
    if (!readable(arr, 0x28)) return -1;
    int32_t num = (int32_t)(at<uintptr_t>(arr + 0x20) >> 32);
    uintptr_t chunks = at<uintptr_t>(arr + 0x10);
    if (num <= 0 || num > 20000000 || !chunks) return -1;
    for (int32_t i = 0; i < num; i++) {
        uintptr_t chunk = at<uintptr_t>(chunks + 8 * (uintptr_t)(i >> 16)); if (!chunk) continue;
        uintptr_t item = chunk + 0x18 * (uintptr_t)(i & 0xFFFF);
        uintptr_t o = at<uintptr_t>(item); if (!o) continue;
        if (at<uint32_t>(item + 8) & 0x30000000u) continue;          // pending kill / unreachable
        fn((void*)o, ctx);
    }
    return num;
}

// ---------------------------------------------------------------- function parameters
struct Param { char name[64]; char cls[40]; int offset; int size; uint8_t boolByte; uint8_t boolMask; };
struct FnInfo { void* fn; int parmsSize; int n; Param p[12]; };

static bool read_params(void* fn, FnInfo* fi) {
    fi->fn = fn; fi->n = 0;
    fi->parmsSize = at<uint16_t>((uintptr_t)fn + A::Func_ParmsSize);
    for (void* pp = at<void*>((uintptr_t)fn + A::Struct_ChildProperties); pp && fi->n < 12; pp = at<void*>((uintptr_t)pp + A::FField_Next)) {
        if (!readable((uintptr_t)pp, 0x80)) return false;
        uint64_t flags = at<uint64_t>((uintptr_t)pp + A::Prop_Flags);
        if (!(flags & A::CPF_Parm)) continue;
        Param& q = fi->p[fi->n++];
        wchar_t w[64];
        fname_text((void*)((uintptr_t)pp + A::FField_Name), w, 64); narrow(w, q.name, 64);
        void* fc = at<void*>((uintptr_t)pp + A::FField_Class);
        if (fc && readable((uintptr_t)fc, 8)) { fname_text(fc, w, 40); narrow(w, q.cls, 40); } else q.cls[0] = 0;
        q.offset = at<int32_t>((uintptr_t)pp + A::Prop_Offset);
        q.size = at<int32_t>((uintptr_t)pp + A::Prop_ElementSize);
        q.boolByte = at<uint8_t>((uintptr_t)pp + A::BoolProp_ByteOffset);
        q.boolMask = at<uint8_t>((uintptr_t)pp + A::BoolProp_FieldMask);
    }
    return fi->n > 0 && fi->parmsSize > 0 && fi->parmsSize < 0x400;
}
static void* find_function(void* cls, const wchar_t* name) {
    for (int depth = 0; cls && depth < 32; depth++, cls = at<void*>((uintptr_t)cls + A::Struct_Super))
        for (void* f = at<void*>((uintptr_t)cls + 0x48); f; f = at<void*>((uintptr_t)f + 0x28))   // UStruct::Children, UField::Next
            if (name_is(f, name)) return f;
    return 0;
}
static void process_event(void* obj, void* fn, void* parms) {
    ((void (*)(void*, void*, void*))(g_base + A::ProcessEvent))(obj, fn, parms);
}

// ---------------------------------------------------------------- the scan
// v11: which gear is worn. Every source is given only to a player who wears it. The marks (TrialShield v10 gear
// check, Dec 18, a run with and one without the gear) are actors in the level whose Owner is the player character:
//   Skarn's Defiance  lantern_rock_00_C               (the equipped lantern; there from the start platform on)
//   Frostwulf unique  ce_weapons_frostwolf_buff_C     (the weapon's unique effect; made a moment after control)
//   Conservation      ce_conservation_buff_C          (the cell's effect; made a moment after control)
//   Bastion           bastion_player_role_bp_C        (the omnicell's role actor; there from the start platform on)
enum { G_SKARN = 1, G_FROST = 2, G_CONS = 4, G_BASTION = 8 };
struct Worn { void* player; int gear; };
struct Found {
    void* comps[16]; int nComps;      // live player shield components
    Worn worn[16]; int nWorn;         // per player character: which gear marks were seen
    int anyPlayer;                    // marks owned by a player state or controller (not tied to one character)
    void* seen[16]; int nSeen;        // v12: every lantern, omnicell role and cell effect of a player (for the log)
};

enum { C_PLAYER = 4, C_SKIP = 8, C_LEVEL = 16, C_CHARACTER = 32, C_GEARISH = 64, C_KNOWN = 128 };
static const uintptr_t Actor_Owner = 0xE0;   // AActor::Owner (UE4SS member offsets, Dec 18 log)
static const int kCache = 1 << 16;
static void* g_cacheKey[kCache]; static uint16_t g_cacheVal[kCache];
static void lower(wchar_t* w) { for (; *w; w++) if (*w >= L'A' && *w <= L'Z') *w += 32; }
static uint16_t class_flags(void* cls) {   // low byte: C_*, high byte: G_* gear mark
    uintptr_t h = ((uintptr_t)cls >> 4) * 0x9E3779B97F4A7C15ull; int i = (int)(h >> 48) & (kCache - 1);
    for (int n = 0; n < 64; n++, i = (i + 1) & (kCache - 1)) {
        if (g_cacheKey[i] == cls) return g_cacheVal[i];
        if (!g_cacheKey[i]) {
            wchar_t w[256]; fname_text((void*)((uintptr_t)cls + A::Object_Name), w, 256); lower(w);
            uint16_t v = C_KNOWN;
            if (wcsstr(w, L"playercharacter")) v |= C_PLAYER | C_CHARACTER;
            if (wcsstr(w, L"playerstate") || wcsstr(w, L"playercontroller")) v |= C_PLAYER;
            if (!wcscmp(w, L"level")) v |= C_LEVEL;
            if (!wcsncmp(w, L"lantern_rock", 12)) v |= G_SKARN << 8;
            if (!wcsncmp(w, L"lantern_", 8) || wcsstr(w, L"player_role_bp") || !wcsncmp(w, L"ce_", 3) ||
                wcsstr(w, L"frostwolf") || wcsstr(w, L"conservation")) v |= C_GEARISH;
            if (wcsstr(w, L"ce_weapons_frostwolf")) v |= G_FROST << 8;
            if (wcsstr(w, L"ce_conservation")) v |= G_CONS << 8;
            if (wcsstr(w, L"bastion_player_role")) v |= G_BASTION << 8;
            g_cacheKey[i] = cls; g_cacheVal[i] = v; return v;
        }
    }
    return C_KNOWN | C_SKIP;                       // table crowded here: treat as uninteresting
}
static void* actor_owner(void* o) {   // an actor in the level: its Owner
    void* outer = at<void*>((uintptr_t)o + A::Object_Outer);
    void* oc = outer ? at<void*>((uintptr_t)outer + A::Object_Class) : 0;
    if (!oc || !(class_flags(oc) & C_LEVEL)) return 0;
    void* ow = at<void*>((uintptr_t)o + Actor_Owner);
    return readable((uintptr_t)ow, 0x28) ? ow : 0;
}
// The player an object belongs to (its outer chain, or for an actor in the level its Owner chain): the character
// if it leads to one, (void*)1 if it leads to a player state or controller, 0 if to no player.
static void* player_of(void* o) {
    void* x = at<void*>((uintptr_t)o + A::Object_Outer);
    for (int d = 0; x && d < 10; d++, x = at<void*>((uintptr_t)x + A::Object_Outer)) {
        void* c = at<void*>((uintptr_t)x + A::Object_Class);
        uint16_t fl = c ? class_flags(c) : 0;
        if (fl & C_CHARACTER) return x;
        if (fl & C_PLAYER) return (void*)1;
    }
    x = actor_owner(o);
    for (int d = 0; x && d < 4; d++) {
        void* c = at<void*>((uintptr_t)x + A::Object_Class);
        if (!readable((uintptr_t)c, 0x28)) return 0;
        uint16_t fl = class_flags(c);
        if (fl & C_CHARACTER) return x;
        if (fl & C_PLAYER) return (void*)1;
        void* nx = at<void*>((uintptr_t)x + Actor_Owner);
        if (!readable((uintptr_t)nx, 0x28)) return 0;
        x = nx;
    }
    return 0;
}
static void check_gear(void* o, void* cls, Found* f) {
    uint16_t fl = class_flags(cls);
    int g = fl >> 8;
    if (!(fl & C_GEARISH) || name_starts(o, L"Default__")) return;
    void* pl = player_of(o);
    if (!pl) return;
    if (f->nSeen < 16) f->seen[f->nSeen++] = o;
    if (!g) return;
    if (pl == (void*)1) { f->anyPlayer |= g; return; }
    for (int i = 0; i < f->nWorn; i++) if (f->worn[i].player == pl) { f->worn[i].gear |= g; return; }
    if (f->nWorn < 16) { f->worn[f->nWorn].player = pl; f->worn[f->nWorn].gear = g; f->nWorn++; }
}
static int gear_of(Found* f, void* player) {
    int g = f->anyPlayer;
    for (int i = 0; i < f->nWorn; i++) if (f->worn[i].player == player) g |= f->worn[i].gear;
    return g;
}
static void* g_addShieldFn = 0, *g_shieldClass = 0, *g_stringLib = 0;   // these live as long as the game: found once
static void scan_one(void* o, void* ctx) {
    Found* f = (Found*)ctx;
    void* cls = at<void*>((uintptr_t)o + A::Object_Class); if (!cls) return;
    check_gear(o, cls, f);
    if (!g_shieldClass || !g_stringLib) {           // first run only: compare names (slow), later runs compare pointers
        if (!g_addShieldFn && name_is(o, L"AddShield")) {
            void* outer = at<void*>((uintptr_t)o + A::Object_Outer);
            if (outer && name_is(outer, L"shieldable_bpc_C")) { g_addShieldFn = o; g_shieldClass = outer; }
            return;
        }
        if (!g_stringLib && name_is(o, L"Default__KismetStringLibrary")) { g_stringLib = o; return; }
        if (!g_shieldClass && name_is(cls, L"shieldable_bpc_C")) g_shieldClass = cls;
    }
    if (cls != g_shieldClass || f->nComps >= 16 || name_starts(o, L"Default__")) return;
    void* owner = at<void*>((uintptr_t)o + A::Object_Outer); if (!owner) return;
    void* ocls = at<void*>((uintptr_t)owner + A::Object_Class); if (!ocls) return;
    wchar_t w[128]; fname_text((void*)((uintptr_t)ocls + A::Object_Name), w, 128);
    if (wcsstr(w, L"PlayerCharacter")) f->comps[f->nComps++] = o;
}

// ---------------------------------------------------------------- names for the tags
static FnInfo g_toName; static bool g_toNameOk = false;
static bool make_name(void* stringLib, const wchar_t* text, FName8* outName) {
    if (!g_toNameOk) {
        void* fn = find_function(at<void*>((uintptr_t)stringLib + A::Object_Class), L"Conv_StringToName");
        if (!fn || !read_params(fn, &g_toName) || g_toName.n != 2) { out("Conv_StringToName not usable"); return false; }
        g_toNameOk = true;
    }
    alignas(16) uint8_t parms[0x40]; memset(parms, 0, sizeof(parms));
    static wchar_t keep[8][64]; static int keepN = 0;                      // the string must stay valid for the call only;
    wchar_t* s = keep[keepN++ & 7]; wcsncpy(s, text, 63); s[63] = 0;         // kept in static memory, never freed by the engine
    FString fs = { s, (int32_t)wcslen(s) + 1, (int32_t)wcslen(s) + 1 };
    memcpy(parms + g_toName.p[0].offset, &fs, sizeof(fs));
    process_event(stringLib, g_toName.fn, parms);
    memcpy(outName, parms + g_toName.p[1].offset, sizeof(FName8));
    return outName->Index != 0;
}

// ---------------------------------------------------------------- sources
struct Source { const char* name; const wchar_t* tag; float priority, duration, max; int gear; };
static const int kN = 4;
static const Source kSources[kN] = {
    { "Skarn lantern",     L"Shield.Source.SkarnLantern",     10.f, 25.f, 600.f, G_SKARN },
    { "Frostwulf unique",  L"Shield.Source.FrostwolfWeapons", 50.f, 25.f, 600.f, G_FROST },
    { "Conservation cell", L"Shield.Source.ConservationCell", 50.f, 60.f, 500.f, G_CONS },
    { "Bastion",           L"Shield.Source.Bastion",          50.f, 25.f, 500.f, G_BASTION },   // ShieldWatch v11b, Dec 18
};
static FName8 g_tags[kN][1];          // GameplayTags of each source's container
static FName8 g_parents[2];          // ParentTags: Shield.Source, Shield
static bool g_namesOk = false;
static FnInfo g_add; static bool g_addOk = false;

static float cached_of(void* comp) {        // CachedShieldValue, found by name once
    static int off = -1;
    if (off < 0) {
        off = 0;
        void* cls = at<void*>((uintptr_t)comp + A::Object_Class);
        for (int d = 0; cls && d < 8 && !off; d++, cls = at<void*>((uintptr_t)cls + A::Struct_Super))
            for (void* pp = at<void*>((uintptr_t)cls + A::Struct_ChildProperties); pp; pp = at<void*>((uintptr_t)pp + A::FField_Next)) {
                wchar_t w[64]; fname_text((void*)((uintptr_t)pp + A::FField_Name), w, 64);
                if (!wcscmp(w, L"CachedShieldValue")) { off = at<int32_t>((uintptr_t)pp + A::Prop_Offset); break; }
            }
    }
    return off > 0 ? at<float>((uintptr_t)comp + off) : -1.f;
}

static void grant_all() {
    g_outN = 0; g_out[0] = 0;
    if (!g_base) g_base = (uintptr_t)GetModuleHandleW(NULL);
    // v16: the addresses above only fit the Dauntless 1.14.7 exe (121407264 bytes): on any other exe, do nothing
    static int exeOk = -1;
    if (exeOk < 0) {
        wchar_t exe[MAX_PATH]; WIN32_FILE_ATTRIBUTE_DATA fa;
        DWORD n = GetModuleFileNameW(NULL, exe, MAX_PATH);
        exeOk = (n && n < MAX_PATH && GetFileAttributesExW(exe, GetFileExInfoStandard, &fa) &&
                 fa.nFileSizeHigh == 0 && fa.nFileSizeLow == 121407264u) ? 1 : 0;
    }
    if (!exeOk) { out("not the Dauntless 1.14.7 exe this was made for (size differs): nothing given"); return; }
    Found f; memset(&f, 0, sizeof(f));
    int num = for_each_object(scan_one, &f);
    out("objects scanned: %d, AddShield %s, string library %s, player shield components: %d",
        num, g_addShieldFn ? "found" : "NOT found", g_stringLib ? "found" : "NOT found", f.nComps);
    {
        char line[1200]; int k = snprintf(line, sizeof(line), "gear seen:");
        for (int i = 0; i < f.nSeen && k < 1100; i++) {
            wchar_t w[96]; char a[96];
            fname_text((void*)((uintptr_t)at<void*>((uintptr_t)f.seen[i] + A::Object_Class) + A::Object_Name), w, 96); narrow(w, a, 96);
            k += snprintf(line + k, sizeof(line) - k, " %s", a);
        }
        if (!f.nSeen) snprintf(line + k, sizeof(line) - k, " none");
        out("%s", line);
    }
    if (!g_addShieldFn || !g_stringLib) return;

    if (!g_addOk) {
        if (!read_params(g_addShieldFn, &g_add)) { out("AddShield parameters not readable"); return; }
        char line[700]; int k = snprintf(line, sizeof(line), "AddShield(%d bytes):", g_add.parmsSize);
        for (int i = 0; i < g_add.n; i++) k += snprintf(line + k, sizeof(line) - k, " %s:%s@%X", g_add.p[i].name, g_add.p[i].cls, g_add.p[i].offset);
        out("%s", line);
        static const char* want[8] = { "FloatProperty", "FloatProperty", "StructProperty", "FloatProperty", "FloatProperty", "BoolProperty", "BoolProperty", "StructProperty" };
        if (g_add.n != 8) { out("AddShield has %d parameters, expected 8: nothing given", g_add.n); return; }
        for (int i = 0; i < 8; i++) if (strcmp(g_add.p[i].cls, want[i])) { out("AddShield parameter %d is %s, expected %s: nothing given", i + 1, g_add.p[i].cls, want[i]); return; }
        if (g_add.p[2].size != (int)sizeof(TagContainer)) { out("tag container is %d bytes, expected %d: nothing given", g_add.p[2].size, (int)sizeof(TagContainer)); return; }
        g_addOk = true;
    }
    if (!g_namesOk) {
        bool ok = true;
        for (int i = 0; i < kN; i++) ok = make_name(g_stringLib, kSources[i].tag, &g_tags[i][0]) && ok;
        ok = make_name(g_stringLib, L"Shield.Source", &g_parents[0]) && ok;
        ok = make_name(g_stringLib, L"Shield", &g_parents[1]) && ok;
        if (!ok) { out("tag names could not be made: nothing given"); return; }
        g_namesOk = true;
    }

    char frostNote[96]; float frost = frostwulf_setting(frostNote, sizeof(frostNote));
    out("start shield setting: %s (Frostwulf part %.0f)", frostNote, frost);
    for (int c = 0; c < f.nComps; c++) {
        void* comp = f.comps[c];
        float before = cached_of(comp);
        void* player = at<void*>((uintptr_t)comp + A::Object_Outer);
        int gear = gear_of(&f, player);
        char given[200] = "", missing[200] = "";
        for (int i = 0; i < kN; i++) {
            const Source& s = kSources[i];
            char* list = (gear & s.gear) ? given : missing;
            if (list[0]) strncat(list, ", ", 199 - strlen(list));
            strncat(list, s.name, 199 - strlen(list));
            if (!(gear & s.gear)) continue;
            alignas(16) uint8_t parms[0x400]; memset(parms, 0, sizeof(parms));
            TagContainer tc;
            tc.GameplayTags.Data = g_tags[i]; tc.GameplayTags.Num = 1; tc.GameplayTags.Max = 1;
            tc.ParentTags.Data = g_parents;   tc.ParentTags.Num = 2;   tc.ParentTags.Max = 2;
            float limit = (s.gear == G_FROST) ? frost : s.max;   // v15: Frostwulf from settings.txt
            *(float*)(parms + g_add.p[0].offset) = limit;        // value: the whole limit, the game clamps it
            *(float*)(parms + g_add.p[1].offset) = s.priority;
            memcpy(parms + g_add.p[2].offset, &tc, sizeof(tc));
            *(float*)(parms + g_add.p[3].offset) = s.duration;
            *(float*)(parms + g_add.p[4].offset) = limit;
            // p[5] = false (as the game's first gift of a source), p[6] = true (as every gift with an amount)
            parms[g_add.p[6].offset + g_add.p[6].boolByte] |= g_add.p[6].boolMask;
            process_event(comp, g_add.fn, parms);
        }
        float after = cached_of(comp);
        wchar_t on[128]; fname_text((void*)((uintptr_t)at<void*>((uintptr_t)comp + A::Object_Outer) + A::Object_Name), on, 128);
        char o8[128]; narrow(on, o8, 128);
        out("%s: given: %s; not worn (or not seen yet): %s; shield %.0f -> %.0f", o8, given[0] ? given : "nothing",
            missing[0] ? missing : "-", before, after);
    }
}

// A guard: if reading or calling something faults (a wrong offset, an object freed meanwhile), jump back here and
// report it instead of crashing the game. Only faults on this thread, while ts_grant runs, are caught.
static void* g_jmp[5];
static volatile DWORD g_guardThread = 0;
static volatile DWORD g_faultCode = 0;
static volatile uintptr_t g_faultAt = 0;
static LONG CALLBACK guard(EXCEPTION_POINTERS* e) {
    DWORD c = e->ExceptionRecord->ExceptionCode;
    if (g_guardThread != GetCurrentThreadId()) return EXCEPTION_CONTINUE_SEARCH;
    if (c != EXCEPTION_ACCESS_VIOLATION && c != EXCEPTION_ILLEGAL_INSTRUCTION && c != EXCEPTION_PRIV_INSTRUCTION &&
        c != EXCEPTION_INT_DIVIDE_BY_ZERO && c != EXCEPTION_STACK_OVERFLOW) return EXCEPTION_CONTINUE_SEARCH;
    g_faultCode = c; g_faultAt = (uintptr_t)e->ExceptionRecord->ExceptionAddress;
    g_guardThread = 0;
    __builtin_longjmp(g_jmp, 1);
}

// Lua: package.loadlib(path, "ts_grant") gives this as a lua_CFunction. It takes and returns nothing.
extern "C" __declspec(dllexport) int ts_grant(void* L) {
    (void)L;
    static void* handler = 0;
    if (!handler) handler = AddVectoredExceptionHandler(1, guard);
    if (__builtin_setjmp(g_jmp) == 0) {
        g_guardThread = GetCurrentThreadId();
        grant_all();
        g_guardThread = 0;
    } else {
        uintptr_t b = g_base ? g_base : (uintptr_t)GetModuleHandleW(NULL);
        out("STOPPED: fault %08lX at %s+%llX - nothing more was given", (unsigned long)g_faultCode,
            g_faultAt >= b && g_faultAt < b + 0x8000000 ? "game" : "address",
            (unsigned long long)(g_faultAt >= b && g_faultAt < b + 0x8000000 ? g_faultAt - b : g_faultAt));
        g_addOk = false; g_namesOk = false; g_toNameOk = false;
    }
    flush_report();
    return 0;
}

BOOL WINAPI DllMain(HINSTANCE h, DWORD why, LPVOID) {
    if (why == DLL_PROCESS_ATTACH) { g_self = h; DisableThreadLibraryCalls(h); }
    return TRUE;
}
