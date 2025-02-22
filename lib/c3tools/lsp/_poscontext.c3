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

macro PositionContext.pop_local_symbols(&self, uint scope_depth)
{
    while (self.local_sym.len() > 0 && self.local_sym[^1].scope_depth > scope_depth) {
        self.local_sym.remove_last();
    }
}

macro PositionContext.push_local_symbols(&self, uint current_scope_depth)
{
    if (self.tokens.len() < 2) return;
    if (!self.is_variable_decl(&self.tokens[0])) return;
    log::trace("Processing local symbol");

    NodeParserState state;
    Token* tstart = &self.tokens[0];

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
                            nextcase STATE: state.transition(SCOPE);
                        }
                    case IMPLIES:
                        // => function
                        unreachable("TODO");
                    default:
                        break;
                }
                break;
            case SCOPE:  // general function scope
                // NOTE: this is a space before any first token
                if (self.is_variable_decl(t)) {
                    log::trace("Local variable found");
                    log::trace("%s", self.tokens);
                    nextcase STATE: state.transition(TYPE_IDENT);
                }
                switch (t.type) {
                    case LBRACE:
                        break;
                    case RBRACE:
                        // scope exit, remove all variable of this scope
                        self.pop_local_symbols(state.scope_depth);
                        break;
                    case IF:
                        nextcase STATE: state.transition(DO);
                    default:
                        break;
                }
                break;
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
            case DO: // code flow parsing for scope
                switch (t.type) {
                    case LBRACE:
                        self.tokens.clear();
                        state.transition(SCOPE);
                    case RBRACE:
                        // scope exit, remove all variable of this scope
                        self.pop_local_symbols(state.scope_depth);
                        nextcase;
                    case EOS:
                        state.transition(SCOPE);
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
