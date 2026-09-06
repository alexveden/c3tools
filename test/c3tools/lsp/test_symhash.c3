module test::c3tools::lsp::symcache;
import c3tools::lsp @public;
import std::bits;
import std::io;


fn int cmp_str(String a, String b)
{
    usz an = a.len;
    usz bn = b.len;
    if (an > bn) @swap(a, b);
    foreach (i, ac : a) {
        char bc = b[i];
        if (ac != bc) return an > bn ? bc - ac : ac - bc;
    }
    return (int)(an - bn);
}


module test::c3tools::lsp::symcache @test;
import std::io;
import c3tools::lsp @public;
import c3tools::lsp::symcache @public;
import c3tools::ast;
import std::hash::fnv32a;
import std::collections::list;
import std::math::random;
import std::sort;


fn void test_symhash()
{

    SymbolCache2 cache;
    cache.init(allocator::heap(), 16)!!;
    SymbolItem2* items = cache.items;
    defer cache.free();

    SymbolItem2* it = cache.add("foo")!!;
    test::eq(((ZString)&it.name).str_view(), "foo");
    test::eq(((ZString)&items[0].name).str_view(), "foo");

    it = cache.add("bar")!!;
    test::eq(((ZString)&it.name).str_view(), "bar");
    test::eq(((ZString)&items[0].name).str_view(), "bar");
    test::eq(((ZString)&items[1].name).str_view(), "foo");

    test::eq(cache.items_len, 2);
}

fn void test_symhash_cmp()
{
    SymbolItem2 it1;
    SymbolItem2 it2;

    // random::srand(7799);

    String ascii = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz:";

    for (int i = 0; i < 1000; i++) {
        mem::set(&it1.name, 0, $sizeof(it1.name));
        mem::set(&it2.name, 0, $sizeof(it1.name));

        int len = random::rand_in_range(1, $sizeof(it1.name) - 1);

        for (int z = 0; z < len; z++) {
            it1.name[z] = ascii[random::rand(ascii.len)];
        }
        for (int z = 0; z < len; z++) {
            it2.name[z] = ascii[random::rand(ascii.len)];
        }

        int str_res = symcache::cmp_str(((ZString)&it1.name).str_view(), ((ZString)&it2.name).str_view());
        int it_res = symcache::cmp_item(&it1.name, &it2.name);

        // all good let's continue
        if ((str_res == 0) && (it_res == 0)) continue;
        if (str_res > 0 && it_res > 0) continue;
        if (str_res < 0 && it_res < 0) continue;

        uint* ap = (uint*)&it1.name;
        uint* bp = (uint*)&it2.name;

        io::printfn("it1.name: %s", ((ZString)&it1.name).str_view());
        io::printfn("it2.name: %s", ((ZString)&it2.name).str_view());
        io::printfn("it1.name: %s", it1.name);
        io::printfn("it2.name: %s", it2.name);
        io::printfn("cmp_str res: %s", str_res);
        io::printfn("cmp_item res: %s", it_res);
        io::printfn("it1.int: %s", *ap);
        io::printfn("it2.int: %s", *bp);
        test::eq(1, 0);

    }
}

fn void test_symhash_starts_with()
{
    SymbolItem2 it1;
    SymbolItem2 it2;

    // random::srand(7799);

    String ascii = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz:";
    // String ascii = "123456789";

    for (int i = 0; i < 1000; i++) {
        mem::set(&it1.name, 0, $sizeof(it1.name));
        mem::set(&it2.name, 0, $sizeof(it1.name));

        int len = random::rand_in_range(1, $sizeof(it1.name) - 2);
        // int len = 3;

        it1.name_len = len;
        for (int z = 0; z < len; z++) {
            it1.name[z] = ascii[random::rand(ascii.len)];
        }

        int len2 = random::rand_in_range(1, len + 1);
        it2.name_len = len2;
        for (int z = 0; z < len2; z++) {
            it2.name[z] = it1.name[z];
        }

        bool has_str = it1.str_view().starts_with(it2.str_view());
        bool has_item = symcache::starts_with(&it1, &it2.name, it2.name_len);
        if (has_str == has_item) continue;  // all good

        io::printfn("i: %s", i);
        io::printfn("it1.name: %s", it1.str_view());
        io::printfn("it2.name: %s", it2.str_view());
        io::printfn("it1.name: %s", it1.name);
        io::printfn("it2.name: %s", it2.name);
        test::eq(1, 0);

    }
}

fn void test_symhash_find_iter()
{

    SymbolCache2 cache;
    cache.init(allocator::heap(), 16)!!;
    SymbolItem2* items = cache.items;
    defer cache.free();

    SymbolItem2* it = cache.add("aaa")!!;
    it = cache.add("bar")!!;
    it = cache.add("bar")!!;
    it = cache.add("baz")!!;

    test::eq(cache.len(), 4);

    SymbolItemIterator2 iter = cache.find("bar")!!;
    test::eq(iter.prev_item, null);
    test::eq(iter.cursor, 1);

    SymbolItem2* item = iter.next()!!;
    test::eq(item.str_view(), "bar");

    SymbolItem2* item2 = iter.next()!!;
    test::eq(item2.str_view(), "bar");

    // NOTE: `bar` is duplicated but different items!
    test::ne(item, item2);
    test::@error(iter.next(), LspError.SYMBOL_NOT_FOUND);
}

fn void test_add_sorting()
{

    SymbolCache2 cache;
    cache.init(allocator::heap(), 16)!!;
    SymbolItem2* items = cache.items;
    defer cache.free();

    cache.add("std::io::path")!!;
    cache.add("std::io")!!;
    cache.add("std")!!;
    cache.add("std::io")!!;
    cache.add("std::io::sys")!!;
    cache.add("std::sys")!!;
    cache.add("foo")!!;
    cache.add("aaa")!!;
    cache.add("std::io::path::foo")!!;
    cache.add("std::io::pathfoo")!!;

    test::eq(cache.len(), 10);

    List{String} names;
    names.new_init();
    defer names.free();

    for(uint i = 0; i < cache.len(); i++){
        names.push(items[i].str_view());
    }

    test::eq(cache.len(), names.len());
    test::eq(names[0], "aaa");
    test::eq(names[1], "foo");
    test::eq(names[2], "std");
    test::eq(names[3], "std::io");
    test::eq(names[4], "std::io");
    test::eq(names[5], "std::io::path");
    test::eq(names[6], "std::io::path::foo");
    test::eq(names[7], "std::io::pathfoo");
    test::eq(names[8], "std::io::sys");
    test::eq(names[9], "std::sys");

}

fn void test_grow()
{

    SymbolCache2 cache;
    cache.init(allocator::heap(), 16)!!;
    defer cache.free();


    DString symbol;
    defer symbol.free();
    for (int i = 100; i >= 0; i--){
        symbol.clear();
        symbol.appendf("%s", i*100);

        cache.add(symbol.str_view())!!;
    }


    List{String} names;
    names.new_init();
    defer names.free();

    for(uint i = 0; i < cache.len(); i++){
        names.push(cache.items[i].str_view());
    }
    quicksort(names, &cmp_str);

    test::eq(cache.len(), names.len());
    test::eq(cache.items_capacity, 115);

    for (int i = 100; i >= 0; i--){
        test::eq(names[i], cache.items[i].str_view());
    }
}
