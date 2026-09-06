module test::c3tools::lsp::document;
import c3tools::lsp;

fn Position resolve_src_pos(DString src) @private
{
    assert(src[0] == '\n', "ensure that test src code starts with new line, for convenience");
    int lpos = -1;
    int cpos = -1;

    int line = -1;
    int col = -1;

    @pool() {
        DString tmp = dstring::temp();
        foreach (c : src) {
            if (c == '\n') {
                line++;
                col = -1;
            } else if (c == '|') {
                assert(lpos == -1 && cpos == -1, "duplicate | in source");
                lpos = line;
                cpos = col;
                continue;
            }
            tmp.append_char(c);
            col++;
        }
        src.clear();
        src.append(tmp);
    };
    assert(lpos >= 0 && cpos >= 0, "| cursor place was not found");
    return (Position){ (uint)lpos, (uint)cpos };
}

module test::c3tools::lsp::document @test;
import c3tools::lsp @public;
import c3tools::ast;
import std::io;

const BASE_PROJ_PATH = "test/c3tools/lsp/lsp_test_proj/";

struct TestState @local
{
    Lsp lsp;
    TestFn setup_fn;
    TestFn teardown_fn;
}

TestState state = {
    .setup_fn = fn void () {
        state.lsp.new_init(BASE_PROJ_PATH, "")!!;

        assert(state.lsp.proj.modules.len() > 0);
        assert(state.lsp.proj.sym_proj.len() > 0);
    },
    .teardown_fn = fn void () {
        state.lsp.free();
    },
};

fn void test_init_lsp_proj()
{
    test::@setup(state.setup_fn, state.teardown_fn);
    String uri = "file://" +++ BASE_PROJ_PATH +++ "mod1.c3";
    String src = (String)file::load(mem, BASE_PROJ_PATH +++ "mod1.c3")!!;
    defer src.free(mem);

    Document doc = lsp::new_Document(uri, src, &state.lsp.proj);
    defer doc.close();

    test::eq(uri, doc.uri);
    test::ne(uri.ptr, doc.uri.ptr);
    test::eq(src, doc.source.str_view());
    test::eq(&state.lsp.proj, doc.proj);
}

fn void test_document_cursor()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
m|odule test::c3tools::lsp_test_mod1;
int global_int @local = 2;
fn int add(int a, int b) {
    return a + b;
}
    `
    );
    defer src.free();

    test::eq(true, src.str_view().contains("|"));
    Position cur = resolve_src_pos(src);
    test::eq(false, src.str_view().contains("|"));
    test::eq(cur.line, 0u);
    test::eq(cur.col, 1u);

    Document doc = lsp::new_Document("file://test.c3", src.str_view(), &state.lsp.proj);
    defer doc.close();

    test::eq(doc.ast.@node_len(doc.ast.modules), 1u);
    test::eq(doc.ast.@node_len(doc.ast.modules.decls), 2u);
}

fn void test_document_cursor_next_line()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
module test::c3tools::lsp_test_mod1;
int g|lobal_int @local = 2;
fn int add(int a, int b) {
    return a + b;
}
    `
    );
    defer src.free();

    test::eq(true, src.str_view().contains("|"));
    Position cur = resolve_src_pos(src);
    test::eq(false, src.str_view().contains("|"));
    test::eq(cur.line, 1u);
    test::eq(cur.col, 5u);
}

fn void test_document_context()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
module test::c3tools::lsp_test_mod1;
tlocal int foo @local = 2;
int gl|obal_int @local = 2;
fn int add(int a, int b) {
    return a + b;
}
    `
    );
    defer src.free();

    Position cur = resolve_src_pos(src);
    Document doc = lsp::new_Document("file://test.c3", src.str_view()[1..], &state.lsp.proj);
    defer doc.close();

    PositionContext* ctx = doc.find_context(cur)!!;
    test::ne(ctx, null);
    test::eq(ctx.location, PositionLocation.GLOBAL);
    test::eq(ctx.local_sym.len(), 2);
    test::eq(ctx.local_sym[0].symbol, "foo");
    test::ne(ctx.local_sym[0].type.decl, null);
    test::eq(ctx.local_sym[0].kind, SymbolKind.GLOBAL_VAR);
    test::eq(ctx.local_sym[0].pos.line, 1u);

    test::eq(ctx.local_sym[1].symbol, "global_int");
    test::ne(ctx.local_sym[1].type.decl, null);
    test::eq(ctx.local_sym[1].kind, SymbolKind.GLOBAL_VAR);
    test::eq(ctx.local_sym[1].pos.line, 2u);
}

fn void test_document_context_func()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
module test::c3tools::lsp_test_mod1;
fn int add(int a, int b) @local {
    re|turn a + b;
}
    `
    );
    defer src.free();

    Position cur = resolve_src_pos(src);
    Document doc = lsp::new_Document("file://test.c3", src.str_view()[1..], &state.lsp.proj);
    defer doc.close();

    PositionContext* ctx = doc.find_context(cur)!!;
    test::ne(ctx, null);
    test::eq(ctx.local_sym.len(), 3);
    test::eq(ctx.local_sym[0].symbol, "add");
    test::ne(ctx.local_sym[0].type.decl, null);
    test::eq(ctx.local_sym[0].kind, SymbolKind.CALLABLE);
    test::eq(ctx.local_sym[0].pos.line, 1u);
}

fn void test_document_context_macro()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
module test::c3tools::lsp_test_mod1;
macro int add(int a, int b) @local {
    ret|urn a + b;
}
    `
    );
    defer src.free();

    Position cur = resolve_src_pos(src);
    Document doc = lsp::new_Document("file://test.c3", src.str_view()[1..], &state.lsp.proj);
    defer doc.close();

    PositionContext* ctx = doc.find_context(cur)!!;
    test::ne(ctx, null);
    test::eq(ctx.local_sym.len(), 3);
    test::eq(ctx.local_sym[0].symbol, "add");
    test::ne(ctx.local_sym[0].type.decl, null);
    test::eq(ctx.local_sym[0].kind, SymbolKind.CALLABLE);
    test::eq(ctx.local_sym[0].pos.line, 1u);
}

fn void test_document_context_struct()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
module test::c3tools::lsp_test_mod1;
struct Foo @local {
}
|
    `
    );
    defer src.free();

    Position cur = resolve_src_pos(src);
    Document doc = lsp::new_Document("file://test.c3", src.str_view()[1..], &state.lsp.proj);
    defer doc.close();

    PositionContext* ctx = doc.find_context(cur)!!;
    test::ne(ctx, null);
    test::eq(ctx.location, PositionLocation.GLOBAL);
    test::eq(ctx.local_sym.len(), 1);
    test::eq(ctx.local_sym[0].symbol, "Foo");
    test::ne(ctx.local_sym[0].type.decl, null);
    test::eq(ctx.local_sym[0].kind, SymbolKind.TYPE);
    test::eq(ctx.local_sym[0].pos.line, 1u);
}

fn void test_document_context_enum()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
module test::c3tools::lsp_test_mod1;
enum Foo @local {
}
|
    `
    );
    defer src.free();

    Position cur = resolve_src_pos(src);
    Document doc = lsp::new_Document("file://test.c3", src.str_view()[1..], &state.lsp.proj);
    defer doc.close();

    PositionContext* ctx = doc.find_context(cur)!!;
    test::ne(ctx, null);
    test::eq(ctx.local_sym.len(), 1);
    test::eq(ctx.local_sym[0].symbol, "Foo");
    test::ne(ctx.local_sym[0].type.decl, null);
    test::eq(ctx.local_sym[0].kind, SymbolKind.TYPE);
    test::eq(ctx.local_sym[0].pos.line, 1u);
}
fn void test_document_context_fault()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
module test::c3tools::lsp_test_mod1;
fault Foo @local {
}
|
    `
    );
    defer src.free();

    Position cur = resolve_src_pos(src);
    Document doc = lsp::new_Document("file://test.c3", src.str_view()[1..], &state.lsp.proj);
    defer doc.close();

    PositionContext* ctx = doc.find_context(cur)!!;
    test::ne(ctx, null);
    test::eq(ctx.local_sym.len(), 1);
    test::eq(ctx.local_sym[0].symbol, "Foo");
    test::ne(ctx.local_sym[0].type.decl, null);
    test::eq(ctx.local_sym[0].kind, SymbolKind.TYPE);
    test::eq(ctx.local_sym[0].pos.line, 1u);
}
fn void test_document_context_interface()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
module test::c3tools::lsp_test_mod1;
interface Foo @local {
}
|
    `
    );
    defer src.free();

    Position cur = resolve_src_pos(src);
    Document doc = lsp::new_Document("file://test.c3", src.str_view()[1..], &state.lsp.proj);
    defer doc.close();

    PositionContext* ctx = doc.find_context(cur)!!;
    test::ne(ctx, null);
    test::eq(ctx.local_sym.len(), 1);
    test::eq(ctx.local_sym[0].symbol, "Foo");
    test::ne(ctx.local_sym[0].type.decl, null);
    test::eq(ctx.local_sym[0].kind, SymbolKind.TYPE);
    test::eq(ctx.local_sym[0].pos.line, 1u);
}
fn void test_document_context_union()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
module test::c3tools::lsp_test_mod1;
union Foo @local {
}
|
    `
    );
    defer src.free();

    Position cur = resolve_src_pos(src);
    Document doc = lsp::new_Document("file://test.c3", src.str_view()[1..], &state.lsp.proj);
    defer doc.close();

    PositionContext* ctx = doc.find_context(cur)!!;
    test::ne(ctx, null);
    test::eq(ctx.local_sym.len(), 1);
    test::eq(ctx.local_sym[0].symbol, "Foo");
    test::ne(ctx.local_sym[0].type.decl, null);
    test::eq(ctx.local_sym[0].kind, SymbolKind.TYPE);
    test::eq(ctx.local_sym[0].pos.line, 1u);
}
fn void test_document_context_bitstruct()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
module test::c3tools::lsp_test_mod1;
bitstruct Foo @local {
}
|
    `
    );
    defer src.free();

    Position cur = resolve_src_pos(src);
    Document doc = lsp::new_Document("file://test.c3", src.str_view()[1..], &state.lsp.proj);
    defer doc.close();

    PositionContext* ctx = doc.find_context(cur)!!;
    test::ne(ctx, null);
    test::eq(ctx.local_sym.len(), 1);
    test::eq(ctx.local_sym[0].symbol, "Foo");
    test::ne(ctx.local_sym[0].type.decl, null);
    test::eq(ctx.local_sym[0].kind, SymbolKind.TYPE);
    test::eq(ctx.local_sym[0].pos.line, 1u);
}
fn void test_document_context_def()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
module test::c3tools::lsp_test_mod1;
def Foo @local = int;
|
    `
    );
    defer src.free();

    Position cur = resolve_src_pos(src);
    Document doc = lsp::new_Document("file://test.c3", src.str_view()[1..], &state.lsp.proj);
    defer doc.close();

    PositionContext* ctx = doc.find_context(cur)!!;
    test::ne(ctx, null);
    test::eq(ctx.local_sym.len(), 1);
    test::eq(ctx.local_sym[0].symbol, "Foo");
    test::ne(ctx.local_sym[0].type.decl, null);
    test::eq(ctx.local_sym[0].kind, SymbolKind.TYPE);
    test::eq(ctx.local_sym[0].pos.line, 1u);
}
fn void test_document_context_distinct()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
module test::c3tools::lsp_test_mod1;
distinct Foo @local = int;
|
    `
    );
    defer src.free();

    Position cur = resolve_src_pos(src);
    Document doc = lsp::new_Document("file://test.c3", src.str_view()[1..], &state.lsp.proj);
    defer doc.close();

    PositionContext* ctx = doc.find_context(cur)!!;
    test::ne(ctx, null);
    test::eq(ctx.local_sym.len(), 1);
    test::eq(ctx.local_sym[0].symbol, "Foo");
    test::ne(ctx.local_sym[0].type.decl, null);
    test::eq(ctx.local_sym[0].kind, SymbolKind.TYPE);
    test::eq(ctx.local_sym[0].pos.line, 1u);
}
fn void test_document_context_const()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
module test::c3tools::lsp_test_mod1;
const FOO_CONST @local = 1;
|
    `
    );
    defer src.free();

    Position cur = resolve_src_pos(src);
    Document doc = lsp::new_Document("file://test.c3", src.str_view()[1..], &state.lsp.proj);
    defer doc.close();

    PositionContext* ctx = doc.find_context(cur)!!;
    test::ne(ctx, null);
    test::eq(ctx.local_sym.len(), 1);
    test::eq(ctx.local_sym[0].symbol, "FOO_CONST");
    test::ne(ctx.local_sym[0].type.decl, null);
    test::eq(ctx.local_sym[0].kind, SymbolKind.CONSTANT);
    test::eq(ctx.local_sym[0].pos.line, 1u);
}

fn void test_document_context_only_local_included()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
module test::c3tools::lsp_test_mod1;
tlocal int foo @private = 2;
int global_int = 2;
fn int add(int a, int b) {
    return a + b;
}
|
    `
    );
    defer src.free();

    Position cur = resolve_src_pos(src);
    Document doc = lsp::new_Document("file://test.c3", src.str_view()[1..], &state.lsp.proj);
    defer doc.close();

    PositionContext* ctx = doc.find_context(cur)!!;
    test::ne(ctx, null);
    test::eq(ctx.local_sym.len(), 0);
}

fn void test_document_context_inside_function()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
module test::c3tools::lsp_test_mod1;
int global_int @local = 2;
fn int add(int a, int b) @local {
    ret|urn a + b;
}

    `
    );
    defer src.free();

    Position cur = resolve_src_pos(src);
    Document doc = lsp::new_Document("file://test.c3", src.str_view()[1..], &state.lsp.proj);
    defer doc.close();

    PositionContext* ctx = doc.find_context(cur)!!;
    test::ne(ctx, null);
    test::eq(ctx.location, PositionLocation.LOCAL);
    test::eq(ctx.local_sym.len(), 4);

    test::eq(ctx.local_sym[0].symbol, "global_int");
    test::ne(ctx.local_sym[0].type.decl, null);
    test::eq(ctx.local_sym[0].kind, SymbolKind.GLOBAL_VAR);
    test::eq(ctx.local_sym[0].pos.line, 1u);

    test::eq(ctx.local_sym[1].symbol, "add");
    test::ne(ctx.local_sym[1].type.decl, null);
    test::eq(ctx.local_sym[1].kind, SymbolKind.CALLABLE);
    test::eq(ctx.local_sym[1].pos.line, 2u);

    test::eq(ctx.local_sym[2].symbol, "a");
    test::ne(ctx.local_sym[2].type.param, null);
    test::eq(ctx.local_sym[2].kind, SymbolKind.PARAM);
    test::eq(ctx.local_sym[2].pos.line, 2u);

    test::eq(ctx.local_sym[3].symbol, "b");
    test::ne(ctx.local_sym[3].type.param, null);
    test::eq(ctx.local_sym[3].kind, SymbolKind.PARAM);
    test::eq(ctx.local_sym[3].pos.line, 2u);
}

fn void test_document_context_inside_global_func()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
module test::c3tools::lsp_test_mod1;
int global_int @local = 2;
fn int add(int a, int b) {
    ret|urn a + b;
}

    `
    );
    defer src.free();

    Position cur = resolve_src_pos(src);
    Document doc = lsp::new_Document("file://test.c3", src.str_view()[1..], &state.lsp.proj);
    defer doc.close();

    PositionContext* ctx = doc.find_context(cur)!!;
    test::ne(ctx, null);
    test::eq(ctx.location, PositionLocation.LOCAL);
    test::eq(ctx.local_sym.len(), 3);

    test::eq(ctx.local_sym[0].symbol, "global_int");
    test::ne(ctx.local_sym[0].type.decl, null);
    test::eq(ctx.local_sym[0].kind, SymbolKind.GLOBAL_VAR);
    test::eq(ctx.local_sym[0].pos.line, 1u);

    test::eq(ctx.local_sym[1].symbol, "a");
    test::ne(ctx.local_sym[1].type.param, null);
    test::eq(ctx.local_sym[1].kind, SymbolKind.PARAM);
    test::eq(ctx.local_sym[1].pos.line, 2u);

    test::eq(ctx.local_sym[2].symbol, "b");
    test::ne(ctx.local_sym[2].type.param, null);
    test::eq(ctx.local_sym[2].kind, SymbolKind.PARAM);
    test::eq(ctx.local_sym[2].pos.line, 2u);
}

fn void test_document_context_func_local_variable()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
module test::c3tools::lsp_test_mod1;
int global_int @local = 2;
fn int add(int a, int b) {
    int z = 2;
    ret|urn a + b;
}

    `
    );
    defer src.free();

    Position cur = resolve_src_pos(src);
    Document doc = lsp::new_Document("file://test.c3", src.str_view()[1..], &state.lsp.proj);
    defer doc.close();

    PositionContext* ctx = doc.find_context(cur)!!;
    test::ne(ctx, null);
    test::eq(ctx.location, PositionLocation.LOCAL);
    test::eq(ctx.local_sym.len(), 4);

    test::eq(ctx.local_sym[0].symbol, "global_int");
    test::ne(ctx.local_sym[0].type.decl, null);
    test::eq(ctx.local_sym[0].kind, SymbolKind.GLOBAL_VAR);
    test::eq(ctx.local_sym[0].pos.line, 1u);

    test::eq(ctx.local_sym[1].symbol, "a");
    test::ne(ctx.local_sym[1].type.param, null);
    test::eq(ctx.local_sym[1].kind, SymbolKind.PARAM);
    test::eq(ctx.local_sym[1].pos.line, 2u);

    test::eq(ctx.local_sym[2].symbol, "b");
    test::ne(ctx.local_sym[2].type.param, null);
    test::eq(ctx.local_sym[2].kind, SymbolKind.PARAM);
    test::eq(ctx.local_sym[2].pos.line, 2u);

    test::eq(ctx.local_sym[3].symbol, "z");
    test::eq(ctx.local_sym[3].kind, SymbolKind.LOCAL_VAR);
    test::eq(ctx.local_sym[3].type.str, "int");
    test::eq(ctx.local_sym[3].pos.line, 3u);
    test::eq(ctx.local_sym[3].pos.col, 8u);
}

fn void test_document_context_func_local_variable_type_parsing()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
module test::c3tools::lsp_test_mod1;

fn int add() {
    int z = 2;
    int[9] f = 2;
    List{int} x = 2;
    var $foo = 4;
    $Typeof(z) zoo = 4;
    $MyType ctvar = 2; 
    ret|urn a + b;
}

    `
    );
    defer src.free();

    Position cur = resolve_src_pos(src);
    Document doc = lsp::new_Document("file://test.c3", src.str_view()[1..], &state.lsp.proj);
    defer doc.close();

    PositionContext* ctx = doc.find_context(cur)!!;
    test::ne(ctx, null);
    test::eq(ctx.location, PositionLocation.LOCAL);
    test::eq(ctx.local_sym.len(), 6);

    test::eq(ctx.local_sym[0].symbol, "z");
    test::eq(ctx.local_sym[0].kind, SymbolKind.LOCAL_VAR);
    test::eq(ctx.local_sym[0].type.str, "int");
    test::eq(ctx.local_sym[0].pos.line, 3u);

    test::eq(ctx.local_sym[1].symbol, "f");
    test::eq(ctx.local_sym[1].kind, SymbolKind.LOCAL_VAR);
    test::eq(ctx.local_sym[1].type.str, "int[9]");
    test::eq(ctx.local_sym[1].pos.line, 4u);

    test::eq(ctx.local_sym[2].symbol, "x");
    test::eq(ctx.local_sym[2].kind, SymbolKind.LOCAL_VAR);
    test::eq(ctx.local_sym[2].type.str, "List{int}");
    test::eq(ctx.local_sym[2].pos.line, 5u);

    test::eq(ctx.local_sym[3].symbol, "$foo");
    test::eq(ctx.local_sym[3].kind, SymbolKind.LOCAL_VAR);
    test::eq(ctx.local_sym[3].type.str, "var");
    test::eq(ctx.local_sym[3].pos.line, 6u);

    test::eq(ctx.local_sym[4].symbol, "zoo");
    test::eq(ctx.local_sym[4].kind, SymbolKind.LOCAL_VAR);
    test::eq(ctx.local_sym[4].type.str, "$Typeof(z)");
    test::eq(ctx.local_sym[4].pos.line, 7u);

    test::eq(ctx.local_sym[5].symbol, "ctvar");
    test::eq(ctx.local_sym[5].kind, SymbolKind.LOCAL_VAR);
    test::eq(ctx.local_sym[5].type.str, "$MyType");
    test::eq(ctx.local_sym[5].pos.line, 8u);
}

fn void test_scope_context()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
module test::c3tools::lsp_test_mod1;
int global_int @local = 2;
fn int add(int a, int b) {
    int z|oo = 2;
    return a + b;
}

    `
    );
    defer src.free();

    Position cur = resolve_src_pos(src);
    Document doc = lsp::new_Document("file://test.c3", src.str_view()[1..], &state.lsp.proj);
    defer doc.close();

    PositionContext* ctx = doc.find_context(cur)!!;
    test::ne(ctx, null);
    test::eq(ctx.location, PositionLocation.LOCAL);
    test::eq(ctx.local_sym.len(), 3);
    test::eq(ctx.tokens.len(), 2);
    test::eq(ctx.tokens[0].value, "int");
    test::eq(ctx.tokens[1].value, "zoo");
}

fn void test_scope_context_call()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
module test::c3tools::lsp_test_mod1;
int global_int @local = 2;
fn int add(int a, int b) {
    int zoo = a|dd(2,4);
    return a + b;
}

    `
    );
    defer src.free();

    Position cur = resolve_src_pos(src);
    Document doc = lsp::new_Document("file://test.c3", src.str_view()[1..], &state.lsp.proj);
    defer doc.close();

    PositionContext* ctx = doc.find_context(cur)!!;
    test::ne(ctx, null);
    test::eq(ctx.location, PositionLocation.LOCAL);
    test::eq(ctx.local_sym.len(), 3);
    test::eq(ctx.tokens.len(), 4);
    test::eq(ctx.tokens[0].value, "int");
    test::eq(ctx.tokens[1].value, "zoo");
    test::eq(ctx.tokens[2].value, "=");
    test::eq(ctx.tokens[3].value, "add");
}

fn void test_document_context_local_scope_not_counts()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
module test::c3tools::lsp_test_mod1;
int global_int @local = 2;
fn int add(int a, int b) {
    if(a > 0) {
        int z = 2;
    }
    ret|urn a + b;
}

    `
    );
    defer src.free();

    Position cur = resolve_src_pos(src);
    Document doc = lsp::new_Document("file://test.c3", src.str_view()[1..], &state.lsp.proj);
    defer doc.close();

    PositionContext* ctx = doc.find_context(cur)!!;
    test::ne(ctx, null);
    test::eq(ctx.location, PositionLocation.LOCAL);
    test::eq(ctx.local_sym.len(), 3);

    test::eq(ctx.local_sym[0].symbol, "global_int");
    test::ne(ctx.local_sym[0].type.decl, null);
    test::eq(ctx.local_sym[0].kind, SymbolKind.GLOBAL_VAR);
    test::eq(ctx.local_sym[0].pos.line, 1u);

    test::eq(ctx.local_sym[1].symbol, "a");
    test::ne(ctx.local_sym[1].type.param, null);
    test::eq(ctx.local_sym[1].kind, SymbolKind.PARAM);
    test::eq(ctx.local_sym[1].pos.line, 2u);

    test::eq(ctx.local_sym[2].symbol, "b");
    test::ne(ctx.local_sym[2].type.param, null);
    test::eq(ctx.local_sym[2].kind, SymbolKind.PARAM);
    test::eq(ctx.local_sym[2].pos.line, 2u);
}

fn void test_document_context_local_scope_returned()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
module test::c3tools::lsp_test_mod1;
int global_int @local = 2;
fn int add(int a, int b) {
    if(a > 0) {
        int z = 2;
        ret|urn a + b;
    }
    return a;
}

    `
    );
    defer src.free();

    Position cur = resolve_src_pos(src);
    Document doc = lsp::new_Document("file://test.c3", src.str_view()[1..], &state.lsp.proj);
    defer doc.close();

    PositionContext* ctx = doc.find_context(cur)!!;
    test::ne(ctx, null);
    test::eq(ctx.location, PositionLocation.LOCAL);
    log::trace("%s", ctx.tokens);
    test::eq(ctx.local_sym.len(), 4);

    test::eq(ctx.local_sym[0].symbol, "global_int");
    test::ne(ctx.local_sym[0].type.decl, null);
    test::eq(ctx.local_sym[0].kind, SymbolKind.GLOBAL_VAR);
    test::eq(ctx.local_sym[0].pos.line, 1u);
    test::eq(ctx.local_sym[0].scope_depth, 0u);

    test::eq(ctx.local_sym[1].symbol, "a");
    test::ne(ctx.local_sym[1].type.param, null);
    test::eq(ctx.local_sym[1].kind, SymbolKind.PARAM);
    test::eq(ctx.local_sym[1].pos.line, 2u);
    test::eq(ctx.local_sym[1].scope_depth, 1u);

    test::eq(ctx.local_sym[2].symbol, "b");
    test::ne(ctx.local_sym[2].type.param, null);
    test::eq(ctx.local_sym[2].kind, SymbolKind.PARAM);
    test::eq(ctx.local_sym[2].pos.line, 2u);
    test::eq(ctx.local_sym[2].scope_depth, 1u);

    test::eq(ctx.local_sym[3].symbol, "z");
    test::eq(ctx.local_sym[3].kind, SymbolKind.LOCAL_VAR);
    test::eq(ctx.local_sym[3].type.str, "int");
    test::eq(ctx.local_sym[3].pos.line, 4u);
    test::eq(ctx.local_sym[3].pos.col, 12u);
    test::eq(ctx.local_sym[3].scope_depth, 2u);
}

fn void test_document_context_while_loop()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
module test::c3tools::lsp_test_mod1;
fn int add() {
    while(int i = foo()) {
        uint z = 2;
        ret|urn a + b;
    }
    uint x = 2;
    return a;
}

    `
    );
    defer src.free();

    Position cur = resolve_src_pos(src);
    Document doc = lsp::new_Document("file://test.c3", src.str_view()[1..], &state.lsp.proj);
    defer doc.close();

    PositionContext* ctx = doc.find_context(cur)!!;
    test::ne(ctx, null);
    test::eq(ctx.location, PositionLocation.LOCAL);
    log::trace("%s", ctx.tokens);
    test::eq(ctx.local_sym.len(), 2);

    test::eq(ctx.local_sym[0].symbol, "i");
    test::eq(ctx.local_sym[0].kind, SymbolKind.LOCAL_VAR);
    test::eq(ctx.local_sym[0].pos.line, 2u);
    test::eq(ctx.local_sym[0].pos.col, 14u);
    test::eq(ctx.local_sym[0].type.str, "int");
    test::eq(ctx.local_sym[0].scope_depth, 2u);

    test::eq(ctx.local_sym[1].symbol, "z");
    test::eq(ctx.local_sym[1].kind, SymbolKind.LOCAL_VAR);
    test::eq(ctx.local_sym[1].type.str, "uint");
    test::eq(ctx.local_sym[1].pos.line, 3u);
    test::eq(ctx.local_sym[1].pos.col, 13u);
    test::eq(ctx.local_sym[1].scope_depth, 2u);
}

fn void test_document_context_while_loop_exist_not_included()
{
    test::@setup(state.setup_fn, state.teardown_fn);

    DString src = dstring::new(mem, 
        `
module test::c3tools::lsp_test_mod1;
fn int add() {
    uint y = 2;
    while(int i = foo()) {
        uint z = 2;
        return a + b;
    }
    uint x = 2;
    retu|rn a;
}

    `
    );
    defer src.free();

    Position cur = resolve_src_pos(src);
    Document doc = lsp::new_Document("file://test.c3", src.str_view()[1..], &state.lsp.proj);
    defer doc.close();

    PositionContext* ctx = doc.find_context(cur)!!;
    test::ne(ctx, null);
    test::eq(ctx.location, PositionLocation.LOCAL);
    test::eq(ctx.local_sym.len(), 2);

    test::eq(ctx.local_sym[0].symbol, "y");
    test::eq(ctx.local_sym[0].kind, SymbolKind.LOCAL_VAR);
    test::eq(ctx.local_sym[0].pos.line, 2u);
    test::eq(ctx.local_sym[0].type.str, "uint");
    test::eq(ctx.local_sym[0].scope_depth, 1u);

    test::eq(ctx.local_sym[1].symbol, "x");
    test::eq(ctx.local_sym[1].kind, SymbolKind.LOCAL_VAR);
    test::eq(ctx.local_sym[1].pos.line, 7u);
    test::eq(ctx.local_sym[1].type.str, "uint");
    test::eq(ctx.local_sym[1].scope_depth, 1u);

}
