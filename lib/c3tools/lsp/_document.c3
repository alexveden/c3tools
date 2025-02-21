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
    Range cursor;
    uint cursor_offset;  // offset in bytes from the start
    int expr_type;  // assignment, call, typedef

    //Collection of symbols for open document, from the beginning to the cursor
    List(<DocumentLocalSymbol>) local_sym;
}

struct DocumentLocalSymbol
{
    String symbol;
    SymbolKind kind;
    AstTypeDef* type_def;  // set for decls, otherwise null
    String type_str;  // set for local vars, otherwise ""
    Position pos; // definition position in the doc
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
    ctx.local_sym.new_init(allocator: allc);

    for(AstTypeDef* decl = mod.decls; decl != null; decl = (AstTypeDef*)decl.next) {
        bool is_local = false;
        for(AstNode* attr = decl.attributes; attr != null; attr = decl.next) {
            if (attr.value == "@local") {
                is_local = true;
                break;
            }
        }
        if (!is_local) continue;
        if (decl.src_line > line) break;          

        assert(decl.src_line > 0);

        DocumentLocalSymbol sym = {
            .symbol = decl.value,
            .type_def = decl,
            .pos = {decl.src_line - 1, 0},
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
