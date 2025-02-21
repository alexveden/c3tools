module c3tools::lsp;
import c3tools::ast;
import std::io;
import std::collections::list;
import std::collections::map;

<*
 Open .c3 source file LSP representation
*>
struct Document
{
    // document URI for LSP (acts as a hashmap key)
    String uri;

    // source code of a file (will be dynamically changing)
    DString source;

    // document version according to LSP protocol
    uint version;

    // Current document AST
    Ast ast;

    // LSP Project
    LspProject* proj;

    DynamicArenaAllocator _allocator;
}

struct DocumentContext
{
    Position cursor;
    PositionLocation location;  // GLOBAL, LOCAL, DECL
    AstTypeDef* decl;  // pointer to decl type context, or null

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

fn Document Document.new_open(String uri, String full_source, LspProject* proj) @operator(construct)
{
    Document self = {
        .proj = proj,
    };

    // TODO: estimate average source size
    self._allocator.init(1024, allocator::heap());

    // Allocate AST first, it will fill the arena with local metadata
    self.ast = ast::parse(full_source, file_path: uri, allc: &self._allocator);

    // append uri, because uri arg might be a short-lived object from json request
    self.uri = uri.copy(&self._allocator);

    // NOTE: source is allocated in heap, not in arena + add extra space for editing
    self.source.new_init(capacity: full_source.len * 2, allocator: allocator::heap());
    self.source.append(full_source);

    return self;
}

<*
 Finds context around current cursor position

 @param pos "cursor position from LSP request (row,col - zero based)"
 @param allc "memory allocator, default = temp()"
*>
fn DocumentContext*! Document.find_context(&self, Position pos, Allocator allc = allocator::temp())
{
    uint line = pos.line + 1;
    AstModule* mod = null;

    for (AstModule* m = self.ast.modules; m != null; m = (AstModule*)self.ast.modules.next) {
        if (m.next != null && ((AstModule*)m.next).src_line <= line) {
            // finds a module for this line, inside a file
            continue;
        }

        mod = m;
        break;
    }

    assert(mod, "TODO: handle module not found");
    DocumentContext* ctx = allc.acquire(DocumentContext.sizeof, ZERO)!!;
    ctx.location = GLOBAL;
    ctx.local_sym.new_init(allocator: allc);
    ctx.tokens.new_init(allocator: allc);

    for (AstTypeDef* decl = mod.decls; decl != null; decl = (AstTypeDef*)decl.next) {
        bool is_local = false;
        for (AstNode* attr = decl.attributes; attr != null; attr = attr.next) {
            if (attr.value == "@local") {
                is_local = true;
                break;
            }
        }
        if (decl.src_line > line) break;

        assert(decl.src_line > 0);

        if (is_local) {
            DocumentLocalSymbol sym = {
                .symbol = decl.value,
                .type.decl = decl,
                .pos = {
                    .line = decl.src_line - 1,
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
            ctx.local_sym.push(sym);
        }

        // we might be inside of function/macro scope
        if (decl.next == null || ((AstTypeDef*)decl.next).src_line > line) {
            assert(ctx.decl == null);
            switch (decl.type) {
                case FN:
                case MACRO:
                    ctx.decl = decl;
                    self._process_scope_fn(ctx, (AstCallable*)decl, pos)!!;
                default:
                    break;
            }
        }

    }

    return ctx;
}

fn void! Document.save(&self, String full_sourse)
{
    // update full document structure?
    // trigger LspProject* document decls updates?

}

fn void! Document.change(&self, List(<DocChange>) changes)
{
    // update document scope structure

}

fn void Document.close(&self)
{
    // self.source has a separate allocator::heap()
    self.source.free();

    self._allocator.free();
}

fn void! Document._process_scope_fn(&self, DocumentContext* ctx, AstCallable* func, Position pos) @private
{
    uint line = pos.line + 1;

    String code_chunk = self.source.str_view()[func.istart .. func.iend];
    assert(code_chunk.starts_with("fn ") || code_chunk.starts_with("macro "), "fn/macro expected");
    assert(func.src_line <= line);
    code_chunk = self.source.str_view()[func.iscope_start .. func.iend];
    assert(code_chunk.starts_with("{"), "scope expected to start with {");

    // FIX: check if cursor didn't belong to signature
    if (line > func.src_line) {
        for (AstCallableParam* p = func.params; p != null; p = (AstCallableParam*)p.next) {
            DocumentLocalSymbol _sym = {
                .symbol = p.value,
                .type.param = p,
                .scope_depth = 1,
                .pos = {
                    .line = func.src_line - 1,
                    .col = 0
                },
                .kind = SymbolKind.PARAM,
            };
            ctx.local_sym.push(_sym);
        }
        ctx.location = PositionLocation.LOCAL;
    } else {
        ctx.location = PositionLocation.DECL;
        return;
    }

    // FIX: sync global line and code chunk line
    line = line - func.src_line; 

    Lexer lexer;
    NodeParserState state;
    lexer::init(&lexer, code_chunk);

    while LOOP: (lexer.next_token()) {
        Token* t = &lexer.token;
        // io::printfn("token: %s, row: %s, col: %s", t.type, t.row, t.col);
        if (t.row >= line) {
            if (t.row > line || t.col > pos.col + 1) {
                break LOOP;
            }
        }
        switch STATE: (state.check(t)) {
            case INVALID_TOKEN:  // initial state
                assert(t.type == LBRACE);
                assert(state.scope_depth == 1);
                nextcase STATE: state.transition(SCOPE);
            case SCOPE:  // general function scope
                switch (t.type) {
                    case RBRACE:
                        // scope exit, remove all variable of this scope
                        while (
                            ctx.local_sym.len() > 0 &&
                            ctx.local_sym[^1].scope_depth > state.scope_depth
                        ) {
                            ctx.local_sym.remove_last();
                        }
                        break;
                    default:
                        break;
                }
                break;
            default:
                unreachable();
        }
    }

}
