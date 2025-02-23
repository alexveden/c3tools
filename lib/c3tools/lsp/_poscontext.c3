module c3tools::lsp;
import c3tools::ast;
import std::io;
import std::collections::list;
import std::collections::map;

struct PositionContext
{
    Position cursor;
    PositionLocation location;  // GLOBAL, LOCAL, DECL
    AstTypeDef* decl;  // pointer to decl type context, or null
    uint scope_line;

    //Collection of symbols for open document, from the beginning to the cursor
    List(<DocumentLocalSymbol>) local_sym;

    // Statement tokens around cursor ( typically from last '{' or ';' )
    List(<Token>) tokens;
}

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

fn PositionContext* PositionContext.new_init(Allocator allc, Position pos) @operator(construct){
    PositionContext* ctx = allc.acquire(PositionContext.sizeof, NO_ZERO)!!;
    *ctx = {
        .location = GLOBAL,
        .cursor = pos, 
    };

    ctx.local_sym.new_init(allocator: allc);
    ctx.tokens.new_init(allocator: allc);
    return ctx;
}

fn void PositionContext.free(&self, Allocator allc) {
    self.tokens.free();
    self.local_sym.free();
    allc.release(self, false);
}

macro PositionContext.pop_local_symbols(&self, uint scope_depth)
{
    while (self.local_sym.len() > 0 && self.local_sym[^1].scope_depth > scope_depth) {
        self.local_sym.remove_last();
    }
}

macro PositionContext.push_local_flow(&self, uint current_scope_depth)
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
                            if (self.tokens[(usz)tvar_idx-1].type == CATCH) kind = SymbolKind.LOCAL_OPTIONAL;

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
                            log::trace("Processing local symbol: %s %s", _sym.type.str, _sym.symbol);
                            self.local_sym.push(_sym);
                        }
                        state.transition(SCOPE);
                    case IDENT:
                    case CT_IDENT:
                        if(tvar_idx == -1) tvar_idx = (int)i;
                        // WARNING: tstart must be always an ident 
                        // Short Token.values (],{,},=>, etc) allocated separately! and not in code!
                        if (i > 0 && tstart == null && self.tokens[i-1].type == EQ) {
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
                        if(tstart == null) continue;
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
                        log::trace("Processing local symbol: %s %s", _sym.type.str, _sym.symbol);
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

macro PositionContext.push_local_symbols(&self, uint current_scope_depth)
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
                        log::trace("Processing local symbol: %s %s", _sym.type.str, _sym.symbol);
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

macro PositionContext.push_params_symbols(&self, AstCallable* func)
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

macro bool PositionContext.is_variable_decl(&self, Token* t)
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

macro bool PositionContext.is_code_flow(&self, Token* t)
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
macro void PositionContext.decl_scope_enter(&self, AstTypeDef* decl)
{
    assert(decl.src_line <= self.cursor.line);
    self.scope_line = decl.src_line;
}

<*
 Exits from scope, if it didn't match the cursor position
*>
macro PositionContext.decl_scope_exit(&self)
{
    self.scope_line = 0;
    // clear all non local symbols
    self.pop_local_symbols(0);
}

macro bool PositionContext.decl_scope_found_pos(&self, Token* t)
{
    assert(self.cursor.line >= self.scope_line);

    // restore original source code line
    t.row += self.scope_line;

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
    log::trace("Checking function scope: %s", func.value);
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
                            log::trace("{} scope enter");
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
                    log::trace("Local variable found");
                    log::trace("%s", self.tokens);
                    nextcase STATE: state.transition(TYPE_IDENT);
                } else if (self.is_code_flow(t)) {
                    // code flow statement while (try String s = some.call())
                    state.initial_token = t.type;
                    scope_mark = state.scope_depth;
                    log::trace("Statement: %s", t.type);
                    nextcase STATE: state.transition(DO);
                } else if (t.type == RBRACE) {
                    // scope exit, remove all variable of this scope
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
                            log::trace("%s ( scope end )", state.initial_token);
                            log::trace("Tokens\n%s\n------", self.tokens);
                            self.push_local_flow(state.scope_depth + 1);
                            self.tokens.clear();
                        }
                    case RBRACE:
                        // scope exit, remove all variable of this scope
                        if (scope_mark == state.scope_depth) {
                            self.pop_local_symbols(state.scope_depth);
                            nextcase EOS;
                        }
                    case EOS:
                        if (state.initial_token != FOR) {
                            // handle for(;;) properly
                            self.tokens.clear();
                            state.transition(SCOPE);
                        }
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
