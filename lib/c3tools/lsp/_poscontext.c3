module c3tools::lsp;
import c3tools::ast;
import std::io;
import std::collections::list;
import std::hash::fnv32a;
import std::collections::map;

struct PositionContext
{
    Position cursor;  // current cursor position
    PositionLocation location;  // GLOBAL, LOCAL, DECL
    AstTypeDef* decl;  // pointer to decl type context, or null
    uint _scope_line;  // scope adjusted line for valid symbol line numbers

    // There are could be multiple modules in a file, therefore we find one near cursor context
    DocumentLocalImport mod;  // module my_mod::name;
    List(<DocumentLocalImport>) imports;  // all imports of a module
    List(<DocumentLocalSymbol>) local_sym;  // local variables in the scope

    // Statement tokens around cursor ( typically from last '{' or ';' )
    List(<Token>) tokens;
}

struct DocumentLocalImport
{
    Fnv32a hash_full_name;  // hash of "std::io::path"
    Fnv32a hash_last_part;  // hash of "path"

    bitstruct : ulong
    {
        bool is_public : 1;  // import contains @public attribute
        bool is_conditional : 2;  // module contains @if() attribute
        bool is_benchmark : 3;  // module contains @benchmark() attribute
        bool is_test : 4;  // module contains @test() attribute
    }
}

$assert(DocumentLocalImport.sizeof == 16);
$assert(DocumentLocalImport.alignof == 8);

struct DocumentLocalSymbol
{
    Position pos;  // definition position in the doc
    String symbol;
    SymbolKind kind;
    uint scope_depth;
    union type
    {
        AstTypeDef* decl;  // set for decls, otherwise null
        String str;  // set for local vars, otherwise ""
        AstCallableParam* param;  // function parameter
    }
}

$assert(DocumentLocalSymbol.sizeof == 48);

fn PositionContext* PositionContext.new_init(Allocator allc, Position pos) @operator(construct)
{
    PositionContext* ctx = allc.acquire(PositionContext.sizeof, NO_ZERO)!!;
    *ctx = {
        .location = NA,
        .cursor = pos,
    };
    ctx.imports.new_init(initial_capacity: 32, allocator: allc);
    ctx.local_sym.new_init(initial_capacity: 32, allocator: allc);
    ctx.tokens.new_init(initial_capacity: 32, allocator: allc);
    return ctx;
}

fn void PositionContext.free(&self, Allocator allc)
{
    self.tokens.free();
    self.local_sym.free();
    self.imports.free();
    allc.release(self, false);
}

<*
 Processes a context around cursor + current module/imports + all local variables.

 @param [in] full_source_code "full source code of a file"
 @param [in] ast "current ast representing full_source_code"
 @param [in] proj "current project"
 @require ast != null
 @require full_source_code.len > 0
*>
fn void! PositionContext.process(&self, String full_source_code, Ast* ast, LspProject* proj)
{
    assert(self.location == NA, "double call?");

    self.location = GLOBAL;

    AstModule* mod = null;
    for (AstModule* m = ast.modules; m != null; m = (AstModule*)ast.modules.next) {
        if (m.next != null && ((AstModule*)m.next).src_line <= self.cursor.line) {
            // finds a module for this line, inside a file
            continue;
        }

        mod = m;
        break;
    }
    assert(mod, "TODO: handle module not found");

    for (AstTypeDef* decl = mod.decls; decl != null; decl = (AstTypeDef*)decl.next) {
        bool is_local = false;
        for (AstNode* attr = decl.attributes; attr != null; attr = attr.next) {
            if (attr.value == "@local") {
                is_local = true;
                break;
            }
        }
        if (decl.src_line > self.cursor.line) break;

        if (is_local) {
            DocumentLocalSymbol sym = {
                .symbol = decl.value,
                .type.decl = decl,
                .pos = {
                    .line = decl.src_line,
                    .col = 0
                },
            };
            switch (decl.type) {
                case FN:
                case MACRO:
                    sym.kind = SymbolKind.CALLABLE;
                case ENUM:
                case FAULT:
                case INTERFACE:
                case STRUCT:
                case UNION:
                case BITSTRUCT:
                case DEF:
                case DISTINCT:
                    sym.kind = SymbolKind.TYPE;
                case CONST:
                    sym.kind = SymbolKind.CONSTANT;
                case TYPE_IDENT:
                case TLOCAL:
                    sym.kind = SymbolKind.GLOBAL_VAR;
                default:
                    sym.kind = SymbolKind.NA;

            }
            self.local_sym.push(sym);
        }

        // we might be inside of function/macro scope
        if (decl.next == null || ((AstTypeDef*)decl.next).src_line > self.cursor.line) {
            assert(self.decl == null);
            switch (decl.type) {
                case FN:
                case MACRO:
                    self.decl = decl;
                    self._process_scope_fn(full_source_code, (AstCallable*)decl)!!;
                default:
                    break;
            }
        }

    }

    if(catch err = self.process_imports(mod, proj)) {
        log::debug("Context imports error: %s", err);
        return err?;
    }
}

/*
*
*                  PRIVATE METHODS
*
*/

fn void! PositionContext.process_imports(&self, AstModule* mod, LspProject* proj)
{

}

fn void PositionContext.pop_local_symbols(&self, uint scope_depth) @private
{
    log::trace("pop_local_symbols with scope_depth > %s", scope_depth);
    while (self.local_sym.len() > 0 && self.local_sym[^1].scope_depth > scope_depth) {
        self.local_sym.remove_last();
    }
}

fn void PositionContext.push_local_flow(&self, uint current_scope_depth) @private
{
    assert(self.tokens.len() >= 3);
    assert(self.is_code_flow(&self.tokens[0]));

    // TODO: flow variables cases
    // for(int i = 0;;)
    // for(int i = 0, usz j;;)
    // foreach(i, val = foo)
    // foreach(i, val = foo.items())
    // foreach(i, &val = foo.items())
    // if LABEL: (try some = foo())
    // if LABEL: (catch err = bar)
    // switch (try some)

    NodeParserState state;
    Token* tstart = null;
    int tvar_idx = -1;
    foreach (i, &t : self.tokens) {

        switch STATE: (state.check(t)) {
            case INVALID_TOKEN:
                // initial state
                nextcase STATE: state.transition(VAR);
            case VAR:
                // if LABEL: (
                if (t.type == LPAREN) {
                    state.transition(SCOPE);
                }
            case SCOPE:
                // inside ( ... )
                if (state.scope_depth != 1) continue;
                switch (t.type) {
                    case TRY:
                    case CATCH:
                        tstart = null;
                        tvar_idx = -1;
                        nextcase STATE: state.transition(TRY);
                    case CT_TYPEOF:
                    case CT_TYPE_IDENT:
                    case TYPE_IDENT:
                        tstart = t;
                        nextcase STATE: state.transition(TYPE_IDENT);
                    default:
                        break;
                }
            case TRY:
                // while (try a = foo(), int b = foo())
                // while (catch b = foo())
                // while (try b = foo())
                if (state.scope_depth > 1) continue;

                switch (t.type) {
                    // while (try String s =) // explicit type, use general parser
                    case CT_TYPEOF:
                    case CT_TYPE_IDENT:
                    case TYPE_IDENT:
                        tstart = t;
                        nextcase STATE: state.transition(TYPE_IDENT);
                    case RPAREN:
                        if (state.scope_depth != 0) continue;
                        nextcase;
                    case COMMA:
                        if (tvar_idx > 0 && tstart) {
                            SymbolKind kind = SymbolKind.LOCAL_INFER;
                            if (self.tokens[(usz)tvar_idx - 1].type == CATCH) kind = SymbolKind.LOCAL_OPTIONAL;

                            assert(tstart.offset < t.offset, "type is before ident");
                            assert(t.offset - tstart.offset < 100, "string must be close");
                            DocumentLocalSymbol _sym = {
                                .symbol = self.tokens[tvar_idx].value,
                                .type.str = (String)(tstart.value.ptr)[:t.offset - tstart.offset],
                                .scope_depth = current_scope_depth,
                                .pos = {
                                    .line = t.row,
                                    .col = t.col
                                },
                                .kind = kind,
                            };
                            log::trace(
                                "Processing local symbol: %s %s", _sym.type.str, _sym.symbol
                            );
                            self.local_sym.push(_sym);
                        }
                        state.transition(SCOPE);
                    case IDENT:
                    case CT_IDENT:
                        if (tvar_idx == -1) tvar_idx = (int)i;
                        // WARNING: tstart must be always an ident
                        // Short Token.values (],{,},=>, etc) allocated separately! and not in code!
                        if (i > 0 && tstart == null && self.tokens[i - 1].type == EQ) {
                            // if (catch err = <t>)
                            tstart = t;
                        }
                    default:
                        break;
                }

            case TYPE_IDENT:
                if (state.scope_depth != 1) continue;

                switch (t.type) {
                    case COMMA:
                        // while (int a = 1, int b = foo())
                        state.transition(SCOPE);
                    case IDENT:
                    case CT_IDENT:
                        if (tstart == null) continue;
                        SymbolKind kind = SymbolKind.LOCAL_VAR;
                        if (tstart.type == CT_TYPEOF) kind = SymbolKind.LOCAL_INFER;

                        assert(tstart.offset < t.offset, "type is before ident");
                        assert(t.offset - tstart.offset < 100, "string must be close");
                        DocumentLocalSymbol _sym = {
                            .symbol = t.value,
                            .type.str = (String)(tstart.value.ptr)[:t.offset - tstart.offset - 1],
                            .scope_depth = current_scope_depth,
                            .pos = {
                                .line = t.row,
                                .col = t.col
                            },
                            .kind = kind,
                        };
                        log::trace(
                            "New local symbol: type=%s name=%s depth=%s",
                            _sym.type.str,
                            _sym.symbol,
                            current_scope_depth
                        );
                        self.local_sym.push(_sym);
                        tstart = null;
                    default:
                        break;
                }
            default:
                unreachable();

        }
    }
}

fn void PositionContext.push_local_symbols(&self, uint current_scope_depth) @private
{
    if (self.tokens.len() < 3) return;
    if (!self.is_variable_decl(&self.tokens[0])) return;

    NodeParserState state;
    Token* tstart = &self.tokens[0];

    // TODO: int a, b, s definition case!

    foreach (i, &t : self.tokens) {
        switch STATE: (state.check(t)) {
            case INVALID_TOKEN:
                nextcase STATE: state.transition(TYPE_IDENT);
            case TYPE_IDENT:
                if (state.scope_depth != 0) continue;
                switch (t.type) {
                    case IDENT:
                    case CT_IDENT:
                        assert(tstart.value.ptr < t.value.ptr, "type is before ident");
                        assert(t.value.ptr - tstart.value.ptr < 100, "string must be close");
                        DocumentLocalSymbol _sym = {
                            .symbol = t.value,
                            .type.str = (String)(tstart.value.ptr)[:t.value.ptr - tstart.value.ptr - 1],
                            .scope_depth = current_scope_depth,
                            .pos = {
                                .line = t.row,
                                .col = t.col
                            },
                            .kind = SymbolKind.LOCAL_VAR,
                        };
                        log::trace(
                            "New local symbol: type=%s name=%s depth=%s",
                            _sym.type.str,
                            _sym.symbol,
                            current_scope_depth
                        );
                        self.local_sym.push(_sym);
                        return;
                    default:
                        break;
                }
            default:
                unreachable();

        }
    }
}

fn void PositionContext.push_params_symbols(&self, AstCallable* func) @private
{
    for (AstCallableParam* p = func.params; p != null; p = (AstCallableParam*)p.next) {
        DocumentLocalSymbol _sym = {
            .symbol = p.value,
            .type.param = p,
            .scope_depth = 1,
            .pos = {
                .line = func.src_line,
                .col = 0
            },
            .kind = SymbolKind.PARAM,
        };
        self.local_sym.push(_sym);
    }
}

macro bool PositionContext.is_variable_decl(&self, Token* t) @private
{
    switch (t.type) {
        case TYPE_IDENT:
        case VAR:
        case CT_TYPE_IDENT:
        case CT_TYPEOF:
            return true;
        default:
            return false;
    }
}

macro bool PositionContext.is_code_flow(&self, Token* t) @private
{
    switch (t.type) {
        case IF:
        case WHILE:
        case FOR:
            return true;
        default:
            return false;
    }
}

<*
 Enters type/fn scope, at given position. Returns true - is inside {} scope otherwise false when declation part.
*>
macro void PositionContext.decl_scope_enter(&self, AstTypeDef* decl) @private
{
    assert(decl.src_line <= self.cursor.line);
    self._scope_line = decl.src_line;
}

<*
 Exits from scope, if it didn't match the cursor position
*>
macro PositionContext.decl_scope_exit(&self) @private
{
    self._scope_line = 0;
    // clear all non local symbols
    self.pop_local_symbols(0);
}

fn bool PositionContext.decl_scope_found_pos(&self, Token* t) @private
{
    assert(self.cursor.line >= self._scope_line);

    // restore original source code line
    t.row += self._scope_line;

    if (t.row >= self.cursor.line) {
        if (t.row == self.cursor.line) {
            return t.col > self.cursor.col;
        } else {
            return true;
        }
    }
    return false;
}

fn void! PositionContext._process_scope_fn(&self, String source, AstCallable* func) @private
{
    log::trace("Resolving function scope: %s", func.value);
    Lexer lexer;
    NodeParserState state;
    String code_chunk = source[func.istart .. func.iend];
    lexer::init(&lexer, code_chunk);

    self.decl_scope_enter(func);
    self.location = PositionLocation.DECL;
    uint scope_mark = 0;

    while LOOP: (lexer.next_token()) {
        Token* t = &lexer.token;

        if (self.decl_scope_found_pos(t)) {
            // We have found the cursor position, we will retain current state
            return;
        }

        // Store series of tokens until next statement
        self.tokens.push(*t);

        switch STATE: (state.check(t)) {
            case INVALID_TOKEN:  // initial state
                assert(t.type == FN || t.type == MACRO, "fn or macro expected");
                nextcase STATE: state.transition(VAR);
            case VAR:  // general function declaration
                switch (t.type) {
                    case LBRACE:
                        // state.last_token != TYPE_IDENT  <<< check for new generic decl
                        if (state.scope_depth == 1 && state.last_token != TYPE_IDENT) {
                            log::trace("fn/macro {} scope enter");
                            self.tokens.clear();
                            self.location = PositionLocation.LOCAL;
                            self.push_params_symbols(func);
                            state.transition(SCOPE);
                        }
                    case IMPLIES:
                        // => function
                        unreachable("TODO");
                    default:
                        break;
                }
                break;
            case SCOPE:  // general function scope
                if (self.is_variable_decl(t)) {
                    log::trace("Local variable found at line: %s", t.row);
                    nextcase STATE: state.transition(TYPE_IDENT);
                } else if (self.is_code_flow(t)) {
                    // code flow statement while (try String s = some.call())
                    state.initial_token = t.type;
                    scope_mark = state.scope_depth;
                    log::trace("Statement: %s at line: %s", t.type, t.row);
                    nextcase STATE: state.transition(DO);
                } else if (t.type == RBRACE) {
                    // scope exit, remove all variable of this scope
                    self.tokens.clear();
                    self.pop_local_symbols(state.scope_depth);
                }
            case TYPE_IDENT:
                // possible variable definition
                switch (t.type) {
                    case EOS:
                        self.push_local_symbols(state.scope_depth);
                        self.tokens.clear();
                        state.transition(SCOPE);
                    default:
                        break;
                }
            case DO:  // code flow parsing for scope
                switch (t.type) {
                    case LBRACE:
                        self.tokens.clear();
                        state.transition(SCOPE);
                    case RPAREN:
                        if (scope_mark == state.scope_depth) {
                            self.push_local_flow(state.scope_depth + 1);
                            self.tokens.clear();
                        }
                    case RBRACE:
                        unreachable("unexpected");
                    default:
                        break;
                }
            default:
                unreachable();
        }
    }

    // Scope was ended, likely the cursor is out of last }
    self.decl_scope_exit();
}
