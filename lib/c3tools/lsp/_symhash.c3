module c3tools::lsp::symcache;
import c3tools::ast;
import std::io;
import std::collections::list;
import std::hash::fnv32a;
import std::collections::map;
import std::bits;

struct SymbolItem2 @align(64)
{
    char[32] name;
    uint name_len;
    Fnv32a module_hash;  // module hash where symbol is defined

    bitstruct : ulong
    {
        uint name_offset : 0..31;  // from the beginning of SymbolCache.data
        SymbolKind kind : 32..39;  // kind of the symbol
        bool is_private : 40..40;  // symbol contains @private attribute
        bool is_conditional : 41..41;  // symbol contains @if() attribute
    }

    union ptr
    {
        AstTypeDef* type;  // can be used for keywords/builtins
        AstModule* mod;  // used for global module index
    }
}

$assert(SymbolItem2.sizeof == 64);
$assert(SymbolItem2.alignof == 64);

struct SymbolCache2 @align(64)
{
    SymbolItem2* items;
    uint items_len;
    uint items_capacity;
    float grow_factor;
    Allocator alloc;
}

// cacheline aligned
$assert(SymbolCache2.sizeof == 64);
$assert(SymbolCache2.alignof == 64);

<*
@require capacity >= 16
@require grow_factor > 0.05 && grow_factor <= 1.0
*>
fn void! SymbolCache2.init(&self, Allocator alloc, uint capacity, float grow_factor = 0.2)
{
    *self = {
        .items_capacity = capacity,
        .alloc = alloc,
        .grow_factor = grow_factor,
        .items = alloc.acquire(SymbolItem2.sizeof * capacity,ZERO,SymbolItem2.alignof)!,
    };
}

fn void SymbolCache2.free(&self)
{
    self.alloc.release(self.items, aligned: true);
    self.items = null;
}

macro uint SymbolCache2.len(&self) => self.items_len;

macro String SymbolItem2.str_view(&self)
{
    return (String)self.name[:self.name_len];
}

macro String! SymbolItem2.full_name(&self)
{
    if (self.name_len >= 31) return LspError.NAME_TOO_LONG?;
    return self.str_view();
}

macro uint copy_name(char[32]* buf, String name) @local
{
    uint len = (uint)min(name.len, 31);
    mem::copy(buf, name.ptr, len);
    (*buf)[31] = '\0';
    return len;
}

fn SymbolItem2*! SymbolCache2.add(&self, String name)
{
    char[32] buf @align(64);
    uint name_len = copy_name(&buf, name);

    if (self.items_len+1 == self.items_capacity) {
        self.grow(max(16, (uint)(self.items_capacity * self.grow_factor)))!;
    }

    SymbolItem2* items = self.items;

    uint pos = self._find_insert_position(&buf);
    return self._insert_item(&buf, name_len, pos);
}

fn void! SymbolCache2.grow(&self, uint nitems)
{
    assert(nitems > 0 && nitems <= 100000);

    usz new_size = (usz)self.items_capacity + (usz)nitems;
    self.items = self.alloc.resize(self.items, new_size * SymbolItem2.sizeof, SymbolItem2.alignof)!;

    // nullify new memory chunk
    for(usz i = self.items_capacity; i < new_size; i++) {
        self.items[i] = {};
    }
    self.items_capacity = (uint)new_size;
}

macro SymbolItem2* SymbolCache2._insert_item(&self, char[32]* name, uint name_len, uint insert_at) @private
{
    assert(insert_at <= self.items_len);
    assert(self.items_len < self.items_capacity, "overflow, you must grow SymbolCache");

    SymbolItem2* items = self.items;
    self.items_len++;

    for (int i = self.items_len - 1; i > insert_at; i--) {
        items[i] = items[i - 1];
    }
    SymbolItem2* it = &items[insert_at];

    mem::set(&it.name, 0, SymbolItem2.sizeof);
    mem::copy(&it.name, name, 32);
    assert(name_len > 0 && name_len < 32);
    it.name_len = name_len;
    return it;
}

macro int cmp_item(char[32]* a, char[32]* b) @private
{
    uint* ap = (uint*)a;
    uint* bp = (uint*)b;

    for (uint i = 0; i < 8; i++) {
        if (ap[i] == bp[i]) continue;

        // NOTE: convert little endian to big endian bits
        return (bswap(ap[i]) > bswap(bp[i])) ? 1 : -1;
    }
    return 0;
}

macro bool eq_item(char[32]* a, char[32]* b) @private
{
    ulong* ap = (ulong*)a;
    ulong* bp = (ulong*)b;

    for (uint i = 0; i < 4; i++) {
        if (ap[i] != bp[i]) return false;
    }
    return true;
}

macro bool starts_with(SymbolItem2* item, char[32]* needle, uint needle_len) @private
{
    if (needle_len > item.name_len) return false;

    uint* iti = (uint*)&item.name;
    uint* needlei = (uint*)needle;

    uint nsteps = needle_len / uint.sizeof;
    uint remainder = needle_len % uint.sizeof;

    for (uint i = 0; i < nsteps; i++) {
        if (iti[i] != needlei[i]) return false;
    }

    char* itc = &item.name[nsteps * uint.sizeof];
    char* needlec = &needle[0][nsteps * uint.sizeof];

    for (uint i = 0; i < remainder; i++) {
        if (itc[i] != needlec[i]) return false;
    }

    return true;
}

struct SymbolItemIterator2 @align(64)
{
    char[32] filter;
    SymbolCache2* collection;
    SymbolItem2* prev_item;
    uint cursor;
    uint items_len;
    bool starts_with;
    bool unique;
}

$assert(SymbolItemIterator2.sizeof == 64);
$assert(SymbolItemIterator2.alignof == 64);

macro SymbolItemIterator2! SymbolCache2.find(
    &self, String filter, bool starts_with = false, bool unique = false
)
{
    SymbolItemIterator2 it = { .starts_with = starts_with, .unique = unique };
    copy_name(&it.filter, filter);

    SymbolItem2* items = self.items;
    uint pos = self._find_insert_position(&it.filter);

    if (pos == self.items_len || !eq_item(&items[pos].name, &it.filter)) {
        return LspError.SYMBOL_NOT_FOUND?;
    }
    // it.item = &items[pos];
    it.cursor = pos;
    it.items_len = self.items_len;
    it.collection = self;

    return it;
}

macro SymbolItem2*! SymbolItemIterator2.next(&self)
{
    assert(self.items_len == self.collection.len(), "collection changed during iteration");

    SymbolItem2* items = self.collection.items;

    if (@unlikely(self.prev_item == null)) {
        // first call
        self.prev_item = &items[self.cursor];
        return self.prev_item;
    }

    for (uint i = self.cursor + 1; i < self.items_len; i++) {
        SymbolItem2* next = &items[i];

        if (!eq_item(&items[i].name, &self.filter)) {
            break;
        }

        self.prev_item = &items[self.cursor];
        self.cursor = i;
        return next;
    }

    return LspError.SYMBOL_NOT_FOUND?;
}

macro uint SymbolCache2._find_insert_position(&self, char[32]* name)
{
    SymbolItem2* items = self.items;

    if (self.items_len == 0) return 0;
    if (cmp_item(name, &items[0].name) < 0) return 0;
    if (cmp_item(name, &items[self.items_len - 1].name) > 0) return self.items_len;

    // finding insert position
    uint lo = 0;
    uint hi = self.items_len;
    while (lo < hi) {
        uint mid = (lo + hi) / 2;
        if (cmp_item(name, &items[mid].name) < 0) {
            hi = mid;
        } else {
            lo = mid + 1;
        }
    }
    uint pos = lo;
    // scroll up at the beginning of the same hash cluster
    // this allow us to loop through all hash collisions later
    while (pos > 0 && eq_item(&items[pos - 1].name, name)) {
        pos--;
    }

    return pos;
}
