module test::c3tools::lsp::poscontext @test;
import c3tools::lsp;
import c3tools::ast;

fn void test_position()
{
    PositionContext ctx = { .cursor = {.line = 1, .col = 3} };
    test::eq(ctx.scope_line, 0);

    Token t = { .row = 0, .col = 0, .value = "{" };
    test::eq(t.value.len, 1);

    test::eq(ctx.decl_scope_found_pos(&t), false);

    t = { .row = 0, .col = 2 };
    test::eq(ctx.decl_scope_found_pos(&t), false);

    t = { .row = 0, .col = 4 };
    test::eq(ctx.decl_scope_found_pos(&t), false);

    t = { .row = 1, .col = 2 };
    test::eq(ctx.decl_scope_found_pos(&t), false);

    t = { .row = 1, .col = 3, .value = "" };
    test::eq(ctx.decl_scope_found_pos(&t), false);

    t = { .row = 1, .col = 3, .value = "{" };
    test::eq(ctx.decl_scope_found_pos(&t), false);

    t = { .row = 1, .col = 4, .value = "{" };
    test::eq(ctx.decl_scope_found_pos(&t), true);

    t = { .row = 2, .col = 0, .value = "{" };
    test::eq(ctx.decl_scope_found_pos(&t), true);

    t = { .row = 2, .col = 3, .value = "{" };
    test::eq(ctx.decl_scope_found_pos(&t), true);
}

fn void test_position_with_lexer()
{
    String code = `module foo;
fn void main() {
  return 0;
}
    `;

    Lexer lexer;
    lexer::init(&lexer, code);

    PositionContext ctx = { .cursor = {.line = 0, .col = 0} };
    Token t;
    while LOOP: (lexer.next_token()) {
        if (ctx.decl_scope_found_pos(&lexer.token)) break LOOP;
        t = lexer.token;
    }
    test::eq(t.value, "module");
}

fn void test_position_with_lexer_next_line()
{
    String code = `module foo;
fn void main() {
  return 0;
}
    `;

    Lexer lexer;
    lexer::init(&lexer, code);

    PositionContext ctx = { .cursor = {.line = 1, .col = 0} };
    Token t;
    while LOOP: (lexer.next_token()) {
        if (ctx.decl_scope_found_pos(&lexer.token)) break LOOP;
        t = lexer.token;
    }
    test::eq(t.value, "fn");
}

fn void test_position_with_lexer_next_line_space()
{
    String code = `module foo;
fn void main() {
  return 0;
}
    `;

    Lexer lexer;
    lexer::init(&lexer, code);

    PositionContext ctx = { .cursor = {.line = 1, .col = 2} };
    Token t;
    while LOOP: (lexer.next_token()) {
        if (ctx.decl_scope_found_pos(&lexer.token)) break LOOP;
        t = lexer.token;
    }
    test::eq(t.value, "fn");
}

fn void test_position_with_lexer_next_line_void()
{
    String code = `module foo;
fn void main() {
  return 0;
}
    `;
    Lexer lexer;
    lexer::init(&lexer, code);
    PositionContext ctx = { .cursor = {.line = 1, .col = 3} };
    Token t;
    while LOOP: (lexer.next_token()) {
        if (ctx.decl_scope_found_pos(&lexer.token)) break LOOP;
        t = lexer.token;
    }
    test::eq(t.value, "void");
}

fn void test_position_with_lexer_next_line_void_middle()
{
    String code = `module foo;
fn void main() {
  return 0;
}
    `;
    Lexer lexer;
    lexer::init(&lexer, code);
    PositionContext ctx = { .cursor = {.line = 1, .col = 5} };
    Token t;
    while LOOP: (lexer.next_token()) {
        if (ctx.decl_scope_found_pos(&lexer.token)) break LOOP;
        t = lexer.token;
    }
    test::eq(t.value, "void");
}

fn void test_position_with_lexer_next_line_void_end()
{
    String code = `module foo;
fn void main() {
  return 0;
}
    `;
    Lexer lexer;
    lexer::init(&lexer, code);
    PositionContext ctx = { .cursor = {.line = 1, .col = 6} };
    Token t;
    while LOOP: (lexer.next_token()) {
        if (ctx.decl_scope_found_pos(&lexer.token)) break LOOP;
        t = lexer.token;
    }
    test::eq(t.value, "void");
}

fn void test_position_with_lexer_next_line_void_end_white()
{
    String code = `module foo;
fn void main() {
  return 0;
}
    `;
    Lexer lexer;
    lexer::init(&lexer, code);
    PositionContext ctx = { .cursor = {.line = 1, .col = 7} };
    Token t;
    while LOOP: (lexer.next_token()) {
        if (ctx.decl_scope_found_pos(&lexer.token)) break LOOP;
        t = lexer.token;
    }
    test::eq(t.value, "void");
}

fn void test_position_with_lexer_next_line_main()
{
    String code = `module foo;
fn void main() {
  return 0;
}
    `;
    Lexer lexer;
    lexer::init(&lexer, code);
    PositionContext ctx = { .cursor = {.line = 1, .col = 8} };
    Token t;
    while LOOP: (lexer.next_token()) {
        if (ctx.decl_scope_found_pos(&lexer.token)) break LOOP;
        t = lexer.token;
    }
    test::eq(t.value, "main");
}

fn void test_position_with_lexer_new_line()
{
    String code = `module foo;
fn void main() {
  return 0;
}
    `;
    Lexer lexer;
    lexer::init(&lexer, code);
    PositionContext ctx = { .cursor = {.line = 1, .col = 16} };
    Token t;
    while LOOP: (lexer.next_token()) {
        if (ctx.decl_scope_found_pos(&lexer.token)) break LOOP;
        t = lexer.token;
    }
    test::eq(t.value, "{");
}

fn void test_position_with_lexer_new_line_2()
{
    String code = `module foo;
fn void main() {
  return 0;
}
    `;
    Lexer lexer;
    lexer::init(&lexer, code);
    PositionContext ctx = { .cursor = {.line = 2, .col = 0} };
    Token t;
    while LOOP: (lexer.next_token()) {
        if (ctx.decl_scope_found_pos(&lexer.token)) break LOOP;
        t = lexer.token;
    }
    test::eq(t.value, "{");
}

fn void test_position_with_lexer_scope()
{
    String code = `fn void main() {
  return 0;
}
    `;
    Lexer lexer;
    lexer::init(&lexer, code);

    PositionContext ctx = { .cursor = {.line = 1, .col = 8} };

    AstTypeDef decl = {.src_line = 1};
    ctx.decl_scope_enter(&decl);
    test::eq(ctx.scope_line, 1);

    Token t;
    while LOOP: (lexer.next_token()) {
        if (ctx.decl_scope_found_pos(&lexer.token)) break LOOP;
        t = lexer.token;
    }
    test::eq(t.value, "main");

    ctx.decl_scope_exit();
    test::eq(ctx.scope_line, 0);
}

fn void test_position_while_symbols()
{
    String code = `while(String s = foo())`;
    Lexer lexer;
    lexer::init(&lexer, code);
    PositionContext ctx = {};
    ctx.tokens.new_init();
    ctx.local_sym.new_init();
    defer ctx.tokens.free();
    defer ctx.local_sym.free();

    while (lexer.next_token()) ctx.tokens.push(lexer.token);
    ctx.push_local_flow(7);

    test::eq(ctx.local_sym.len(), 1);
    test::eq(ctx.local_sym[0].symbol, "s");
    test::eq(ctx.local_sym[0].kind, SymbolKind.LOCAL_VAR);
    test::eq(ctx.local_sym[0].pos.line, 0);
    test::eq(ctx.local_sym[0].pos.col, 13);
    test::eq(ctx.local_sym[0].scope_depth, 7);
    test::eq(ctx.local_sym[0].type.str, "String");
}

fn void test_position_while_with_label()
{
    String code = `while LABEL: (String s = foo())`;
    Lexer lexer;
    lexer::init(&lexer, code);
    PositionContext ctx = {};
    ctx.tokens.new_init();
    ctx.local_sym.new_init();
    defer ctx.tokens.free();
    defer ctx.local_sym.free();

    while (lexer.next_token()) ctx.tokens.push(lexer.token);
    ctx.push_local_flow(7);

    test::eq(ctx.local_sym.len(), 1);
    test::eq(ctx.local_sym[0].symbol, "s");
    test::eq(ctx.local_sym[0].kind, SymbolKind.LOCAL_VAR);
    test::eq(ctx.local_sym[0].pos.line, 0);
    test::eq(ctx.local_sym[0].pos.col, 21);
    test::eq(ctx.local_sym[0].scope_depth, 7);
    test::eq(ctx.local_sym[0].type.str, "String");
}

fn void test_position_while_with_try()
{
    String code = `while (try String s = foo())`;
    Lexer lexer;
    lexer::init(&lexer, code);
    PositionContext ctx = {};
    ctx.tokens.new_init();
    ctx.local_sym.new_init();
    defer ctx.tokens.free();
    defer ctx.local_sym.free();

    while (lexer.next_token()) ctx.tokens.push(lexer.token);
    ctx.push_local_flow(7);

    test::eq(ctx.local_sym.len(), 1);
    test::eq(ctx.local_sym[0].symbol, "s");
    test::eq(ctx.local_sym[0].kind, SymbolKind.LOCAL_VAR);
    test::eq(ctx.local_sym[0].pos.line, 0);
    test::eq(ctx.local_sym[0].scope_depth, 7);
    test::eq(ctx.local_sym[0].type.str, "String");
}

fn void test_position_while_with_catch()
{
    String code = `while (catch String s = foo())`;
    Lexer lexer;
    lexer::init(&lexer, code);
    PositionContext ctx = {};
    ctx.tokens.new_init();
    ctx.local_sym.new_init();
    defer ctx.tokens.free();
    defer ctx.local_sym.free();

    while (lexer.next_token()) ctx.tokens.push(lexer.token);
    ctx.push_local_flow(7);

    test::eq(ctx.local_sym.len(), 1);
    test::eq(ctx.local_sym[0].symbol, "s");
    test::eq(ctx.local_sym[0].kind, SymbolKind.LOCAL_VAR);
    test::eq(ctx.local_sym[0].pos.line, 0);
    test::eq(ctx.local_sym[0].scope_depth, 7);
    test::eq(ctx.local_sym[0].type.str, "String");
}

fn void test_position_while_with_catch_double_variable()
{
    String code = `while (catch String s = foo(), int z = bar())`;
    Lexer lexer;
    lexer::init(&lexer, code);
    PositionContext ctx = {};
    ctx.tokens.new_init();
    ctx.local_sym.new_init();
    defer ctx.tokens.free();
    defer ctx.local_sym.free();

    while (lexer.next_token()) ctx.tokens.push(lexer.token);
    ctx.push_local_flow(7);

    test::eq(ctx.local_sym.len(), 2);
    test::eq(ctx.local_sym[0].symbol, "s");
    test::eq(ctx.local_sym[0].kind, SymbolKind.LOCAL_VAR);
    test::eq(ctx.local_sym[0].pos.line, 0);
    test::eq(ctx.local_sym[0].scope_depth, 7);
    test::eq(ctx.local_sym[0].type.str, "String");

    test::eq(ctx.local_sym[1].symbol, "z");
    test::eq(ctx.local_sym[1].kind, SymbolKind.LOCAL_VAR);
    test::eq(ctx.local_sym[1].pos.line, 0);
    test::eq(ctx.local_sym[1].scope_depth, 7);
    test::eq(ctx.local_sym[1].type.str, "int");
}

fn void test_position_while_typeof()
{
    String code = `while ($typeof(x) z = foo())`;
    Lexer lexer;
    lexer::init(&lexer, code);
    PositionContext ctx = {};
    ctx.tokens.new_init();
    ctx.local_sym.new_init();
    defer ctx.tokens.free();
    defer ctx.local_sym.free();

    while (lexer.next_token()) ctx.tokens.push(lexer.token);
    ctx.push_local_flow(7);

    test::eq(ctx.local_sym.len(), 1);
    test::eq(ctx.local_sym[0].symbol, "z");
    test::eq(ctx.local_sym[0].kind, SymbolKind.LOCAL_INFER);
    test::eq(ctx.local_sym[0].pos.line, 0);
    test::eq(ctx.local_sym[0].scope_depth, 7);
    test::eq(ctx.local_sym[0].type.str, "$typeof(x)");

}

fn void test_position_while_ct_type()
{
    String code = `while ($MyType z = foo())`;
    Lexer lexer;
    lexer::init(&lexer, code);
    PositionContext ctx = {};
    ctx.tokens.new_init();
    ctx.local_sym.new_init();
    defer ctx.tokens.free();
    defer ctx.local_sym.free();

    while (lexer.next_token()) ctx.tokens.push(lexer.token);
    ctx.push_local_flow(7);

    test::eq(ctx.local_sym.len(), 1);
    test::eq(ctx.local_sym[0].symbol, "z");
    test::eq(ctx.local_sym[0].kind, SymbolKind.LOCAL_VAR);
    test::eq(ctx.local_sym[0].pos.line, 0);
    test::eq(ctx.local_sym[0].scope_depth, 7);
    test::eq(ctx.local_sym[0].type.str, "$MyType");

}

fn void test_position_while_no_type()
{
    String code = `while (z = foo())`;
    Lexer lexer;
    lexer::init(&lexer, code);
    PositionContext ctx = {};
    ctx.tokens.new_init();
    ctx.local_sym.new_init();
    defer ctx.tokens.free();
    defer ctx.local_sym.free();

    while (lexer.next_token()) ctx.tokens.push(lexer.token);
    ctx.push_local_flow(7);

    test::eq(ctx.local_sym.len(), 0);
}

fn void test_position_if_try_infer()
{
    String code = `if (try z = foo())`;
    Lexer lexer;
    lexer::init(&lexer, code);
    PositionContext ctx = {};
    ctx.tokens.new_init();
    ctx.local_sym.new_init();
    defer ctx.tokens.free();
    defer ctx.local_sym.free();

    while (lexer.next_token()) ctx.tokens.push(lexer.token);
    ctx.push_local_flow(7);

    test::eq(ctx.local_sym.len(), 1);
    test::eq(ctx.local_sym[0].symbol, "z");
    test::eq(ctx.local_sym[0].kind, SymbolKind.LOCAL_INFER);
    test::eq(ctx.local_sym[0].pos.line, 0);
    test::eq(ctx.local_sym[0].scope_depth, 7);
    test::eq(ctx.local_sym[0].type.str, "foo()");
}

fn void test_position_if_catch_with_comma()
{
    String code = `if (int a = 2, catch z = foo())`;
    Lexer lexer;
    lexer::init(&lexer, code);
    PositionContext ctx = {};
    ctx.tokens.new_init();
    ctx.local_sym.new_init();
    defer ctx.tokens.free();
    defer ctx.local_sym.free();

    while (lexer.next_token()) ctx.tokens.push(lexer.token);
    ctx.push_local_flow(7);

    test::eq(ctx.local_sym.len(), 2);
    test::eq(ctx.local_sym[0].symbol, "a");
    test::eq(ctx.local_sym[0].kind, SymbolKind.LOCAL_VAR);
    test::eq(ctx.local_sym[0].pos.line, 0);
    test::eq(ctx.local_sym[0].scope_depth, 7);
    test::eq(ctx.local_sym[0].type.str, "int");

    test::eq(ctx.local_sym[1].symbol, "z");
    test::eq(ctx.local_sym[1].kind, SymbolKind.LOCAL_OPTIONAL);
    test::eq(ctx.local_sym[1].pos.line, 0);
    test::eq(ctx.local_sym[1].scope_depth, 7);
    test::eq(ctx.local_sym[1].type.str, "foo()");
}
