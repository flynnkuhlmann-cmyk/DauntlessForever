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
static char g_out[65536];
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
struct Found {
    void* comps[16]; int nComps;      // live player shield components
    void* cell[24]; int nCell;        // live objects of a Bastion / Revenant class that belong to a player
    void* other[12]; int nOther;      // the same, not found to belong to a player (listed in the report, not used)
    bool bastion;
};

// ---------------------------------------------------------------- which omnicell (v8, v9)
// The omnicell is not read from the loadout (its layout is unknown); instead the scan looks for live objects whose
// class name says Bastion or Revenant (the omnicell's abilities and passives, made when it is equipped) and that
// belong to a player character or player state. Class names are checked once per class (cached by pointer).
enum { C_BASTION = 1, C_REVENANT = 2, C_PLAYER = 4, C_SKIP = 8, C_LEVEL = 16, C_ROLE = 32, C_KNOWN = 128 };
static const uintptr_t Actor_Owner = 0xE0;   // AActor::Owner (UE4SS member offsets, Dec 18 log)
static const int kCache = 1 << 16;
static void* g_cacheKey[kCache]; static uint8_t g_cacheVal[kCache];
static void lower(wchar_t* w) { for (; *w; w++) if (*w >= L'A' && *w <= L'Z') *w += 32; }
static uint8_t class_flags(void* cls) {
    uintptr_t h = ((uintptr_t)cls >> 4) * 0x9E3779B97F4A7C15ull; int i = (int)(h >> 48) & (kCache - 1);
    for (int n = 0; n < 64; n++, i = (i + 1) & (kCache - 1)) {
        if (g_cacheKey[i] == cls) return g_cacheVal[i];
        if (!g_cacheKey[i]) {
            wchar_t w[256]; fname_text((void*)((uintptr_t)cls + A::Object_Name), w, 256); lower(w);
            uint8_t v = C_KNOWN;
            if (wcsstr(w, L"bastion")) v |= C_BASTION;
            if (wcsstr(w, L"revenant")) v |= C_REVENANT;
            if (wcsstr(w, L"playercharacter") || wcsstr(w, L"playerstate") || wcsstr(w, L"playercontroller")) v |= C_PLAYER;
            if (!wcscmp(w, L"level")) v |= C_LEVEL;
            if (wcsstr(w, L"player_role_bp")) v |= C_ROLE;   // v9: the omnicell's role actor (bastion_player_role_bp_C)
            if (wcsstr(w, L"widget") || wcsstr(w, L"_ui") || wcsstr(w, L"ui_") || wcsstr(w, L"icon") || wcsstr(w, L"texture") ||
                wcsstr(w, L"material") || wcsstr(w, L"sound") || wcsstr(w, L"niagara") || wcsstr(w, L"particle") ||
                !wcscmp(w, L"class") || wcsstr(w, L"generatedclass") || wcscmp(w, L"function") == 0 || wcsstr(w, L"property"))
                v |= C_SKIP;
            g_cacheKey[i] = cls; g_cacheVal[i] = v; return v;
        }
    }
    return C_KNOWN | C_SKIP;                       // table crowded here: treat as uninteresting
}
static bool outer_is_player(void* o) {
    void* x = at<void*>((uintptr_t)o + A::Object_Outer);
    for (int d = 0; x && d < 10; d++, x = at<void*>((uintptr_t)x + A::Object_Outer)) {
        void* c = at<void*>((uintptr_t)x + A::Object_Class);
        if (c && (class_flags(c) & C_PLAYER)) return true;
    }
    return false;
}
// v9: an actor placed in the level (outer = Level) belongs to whoever its Owner chain leads to. The Bastion role
// actor (bastion_player_role_bp_C) is such an actor and is the only Bastion object there is on the start platform
// (Dec 18 log); the player's Bastion ability only appears when the fight starts.
static void* actor_owner(void* o) {
    void* outer = at<void*>((uintptr_t)o + A::Object_Outer);
    void* oc = outer ? at<void*>((uintptr_t)outer + A::Object_Class) : 0;
    if (!oc || !(class_flags(oc) & C_LEVEL)) return 0;
    void* ow = at<void*>((uintptr_t)o + Actor_Owner);
    return readable((uintptr_t)ow, 0x28) ? ow : 0;
}
static bool owned_by_player(void* o) {
    void* x = actor_owner(o);
    for (int d = 0; x && d < 4; d++) {
        void* c = at<void*>((uintptr_t)x + A::Object_Class);
        if (!readable((uintptr_t)c, 0x28)) return false;
        if (class_flags(c) & C_PLAYER) return true;
        void* nx = at<void*>((uintptr_t)x + Actor_Owner);
        if (!readable((uintptr_t)nx, 0x28)) return false;
        x = nx;
    }
    return false;
}
static bool belongs_to_player(void* o) { return outer_is_player(o) || owned_by_player(o); }
static void check_cell(void* o, void* cls, Found* f) {
    uint8_t fl = class_flags(cls);
    if (!(fl & (C_BASTION | C_REVENANT)) || (fl & C_SKIP)) return;
    if (name_starts(o, L"Default__")) return;
    if (!belongs_to_player(o)) {
        // a role actor with no readable owner still counts (solo: it is yours); listed so the log shows it
        if ((fl & C_ROLE) && !actor_owner(o) && (fl & C_BASTION)) f->bastion = true;
        if (f->nOther < 12) f->other[f->nOther++] = o;
        return;
    }
    if (fl & C_BASTION) f->bastion = true;
    if (f->nCell < 24) f->cell[f->nCell++] = o;
}
static void* g_addShieldFn = 0, *g_shieldClass = 0, *g_stringLib = 0;   // these live as long as the game: found once
static void scan_one(void* o, void* ctx) {
    Found* f = (Found*)ctx;
    void* cls = at<void*>((uintptr_t)o + A::Object_Class); if (!cls) return;
    check_cell(o, cls, f);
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
struct Source { const char* name; const wchar_t* tag; float priority, duration, max; bool onlyWithBastion; };
static const int kN = 4;
static const Source kSources[kN] = {
    { "Skarn lantern",     L"Shield.Source.SkarnLantern",     10.f, 25.f, 600.f },
    { "Frostwulf unique",  L"Shield.Source.FrostwolfWeapons", 50.f, 25.f, 600.f },
    { "Conservation cell", L"Shield.Source.ConservationCell", 50.f, 60.f, 500.f },
    { "Bastion",           L"Shield.Source.Bastion",          50.f, 25.f, 500.f, true },   // ShieldWatch v11b, Dec 18; only with Bastion equipped (v8)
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

// ---------------------------------------------------------------- v10 test: what shows which gear is worn
// Lists, one line per class, every live object that belongs to a player (its outer chain or, for an actor in the
// level, its Owner chain leads to the player character, state or controller), plus actors in the level whose class
// names a shield source or omnicell. Compared between a run with the shield gear and one without, it shows what
// to look for to give each source only when its gear is worn.
struct Survey { int n; int total; void* cls[160]; int count[160]; char line[160][260]; };
static bool source_word(void* cls) {
    wchar_t w[256]; fname_text((void*)((uintptr_t)cls + A::Object_Name), w, 256); lower(w);
    static const wchar_t* words[] = { L"skarn", L"lantern", L"conserv", L"frost", L"wolf", L"bastion", L"revenant", L"shield", L"omnicell" };
    for (const wchar_t* x : words) if (wcsstr(w, x)) return true;
    return false;
}
static void survey_one(void* o, void* ctx) {
    Survey* sv = (Survey*)ctx;
    void* cls = at<void*>((uintptr_t)o + A::Object_Class); if (!cls) return;
    uint8_t fl = class_flags(cls);
    if (fl & C_LEVEL) return;
    bool mine = belongs_to_player(o);
    bool levelActor = actor_owner(o) != 0 || (at<void*>((uintptr_t)o + A::Object_Outer) &&
                      (class_flags(at<void*>((uintptr_t)at<void*>((uintptr_t)o + A::Object_Outer) + A::Object_Class)) & C_LEVEL));
    if (!mine && !(levelActor && source_word(cls))) return;
    if (name_starts(o, L"Default__")) return;
    sv->total++;
    for (int i = 0; i < sv->n; i++) if (sv->cls[i] == cls) { sv->count[i]++; return; }
    if (sv->n >= 160) return;
    int i = sv->n++;
    sv->cls[i] = cls; sv->count[i] = 1;
    wchar_t w[128]; char cn[128], on[128], ow[128] = "";
    fname_text((void*)((uintptr_t)cls + A::Object_Name), w, 128); narrow(w, cn, 128);
    void* outer = at<void*>((uintptr_t)o + A::Object_Outer);
    if (outer) { fname_text((void*)((uintptr_t)outer + A::Object_Name), w, 128); narrow(w, on, 128); } else strcpy(on, "-");
    if (void* x = actor_owner(o)) { fname_text((void*)((uintptr_t)x + A::Object_Name), w, 128); narrow(w, ow, 128); }
    snprintf(sv->line[i], 260, "%s%s in %s%s%s", mine ? "" : "(not the player's) ", cn, on, ow[0] ? " owner " : "", ow);
}
static void survey() {
    static Survey sv; memset(&sv, 0, sizeof(sv));
    for_each_object(survey_one, &sv);
    out("gear check: %d object(s) of the player, %d kind(s)%s", sv.total, sv.n, sv.n >= 160 ? " (list cut at 160)" : "");
    for (int i = 0; i < sv.n; i++) out("  x%d  %s", sv.count[i], sv.line[i]);
}

static void grant_all() {
    g_outN = 0; g_out[0] = 0;
    if (!g_base) g_base = (uintptr_t)GetModuleHandleW(NULL);
    Found f; memset(&f, 0, sizeof(f));
    int num = for_each_object(scan_one, &f);
    out("objects scanned: %d, AddShield %s, string library %s, player shield components: %d",
        num, g_addShieldFn ? "found" : "NOT found", g_stringLib ? "found" : "NOT found", f.nComps);
    for (int i = 0; i < f.nCell + f.nOther; i++) {
        void* ob = i < f.nCell ? f.cell[i] : f.other[i - f.nCell];
        char line[600]; int k = 0; wchar_t w[128]; char a[128];
        fname_text((void*)((uintptr_t)ob + A::Object_Name), w, 128); narrow(w, a, 128);
        k += snprintf(line + k, sizeof(line) - k, "omnicell object%s: %s (", i < f.nCell ? "" : " (not found to be the player's)", a);
        fname_text((void*)((uintptr_t)at<void*>((uintptr_t)ob + A::Object_Class) + A::Object_Name), w, 128); narrow(w, a, 128);
        k += snprintf(line + k, sizeof(line) - k, "%s)", a);
        if (void* ow = actor_owner(ob)) {
            fname_text((void*)((uintptr_t)ow + A::Object_Name), w, 128); narrow(w, a, 128);
            k += snprintf(line + k, sizeof(line) - k, " owner %s", a);
        }
        void* x = at<void*>((uintptr_t)ob + A::Object_Outer);
        for (int d = 0; x && d < 4 && k < 500; d++, x = at<void*>((uintptr_t)x + A::Object_Outer)) {
            fname_text((void*)((uintptr_t)x + A::Object_Name), w, 128); narrow(w, a, 128);
            k += snprintf(line + k, sizeof(line) - k, " in %s", a);
        }
        out("%s", line);
    }
    out("Bastion equipped: %s", f.bastion ? "yes (Bastion's 500 is given too)" : "no (Bastion's 500 is left out)");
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

    for (int c = 0; c < f.nComps; c++) {
        void* comp = f.comps[c];
        float before = cached_of(comp);
        for (int i = 0; i < kN; i++) {
            const Source& s = kSources[i];
            if (s.onlyWithBastion && !f.bastion) continue;
            alignas(16) uint8_t parms[0x400]; memset(parms, 0, sizeof(parms));
            TagContainer tc;
            tc.GameplayTags.Data = g_tags[i]; tc.GameplayTags.Num = 1; tc.GameplayTags.Max = 1;
            tc.ParentTags.Data = g_parents;   tc.ParentTags.Num = 2;   tc.ParentTags.Max = 2;
            *(float*)(parms + g_add.p[0].offset) = s.max;        // value: the whole limit, the game clamps it
            *(float*)(parms + g_add.p[1].offset) = s.priority;
            memcpy(parms + g_add.p[2].offset, &tc, sizeof(tc));
            *(float*)(parms + g_add.p[3].offset) = s.duration;
            *(float*)(parms + g_add.p[4].offset) = s.max;
            // p[5] = false (as the game's first gift of a source), p[6] = true (as every gift with an amount)
            parms[g_add.p[6].offset + g_add.p[6].boolByte] |= g_add.p[6].boolMask;
            process_event(comp, g_add.fn, parms);
        }
        float after = cached_of(comp);
        wchar_t on[128]; fname_text((void*)((uintptr_t)at<void*>((uintptr_t)comp + A::Object_Outer) + A::Object_Name), on, 128);
        char o8[128]; narrow(on, o8, 128);
        out("%s: AddShield called for Skarn lantern, Frostwulf unique, Conservation cell%s; shield %.0f -> %.0f", o8, f.bastion ? ", Bastion" : "", before, after);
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
        survey();               // v10 test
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
