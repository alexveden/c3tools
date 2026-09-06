module c3tools::lsp;
import c3tools::ast;
import std::io;
import std::collections::list;
import std::collections::map;
import std::hash::fnv32a;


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

fn Document new_Document(String uri, String full_source, LspProject* proj)
{
    Document self = {
        .proj = proj,
    };

    // TODO: estimate average source size
    self._allocator.init(mem, 1024);

    // Allocate AST first, it will fill the arena with local metadata
    self.ast = ast::parse(full_source, file_path: uri, allc: &self._allocator);

    // append uri, because uri arg might be a short-lived object from json request
    self.uri = uri.copy(&self._allocator);

    // Should go as last allocation
    self.source.init(&self._allocator, (sz)full_source.len * 2);
    self.source.append(full_source);

    return self;
}

<*
 Finds context around current cursor position

 @param pos :"cursor position from LSP request (row,col - zero based)"
 @param allc :"memory allocator, default = temp()"
*>
fn PositionContext*? Document.find_context(&self, Position pos, Allocator allc = tmem)
{
    PositionContext* ctx = new_PositionContext(allc, pos);
    assert(ctx != null);

    ctx.process(self.source.str_view(), &self.ast, self.proj)!;
    defer catch ctx.free(allc);
    assert(ctx.location != NA);

    return ctx;
}

fn AstTypeDef*? Document.find_type(&self, String type_name, PositionContext* ctx) {
    // Look into module types first

    return null;
}


fn void? Document.save(&self, String full_sourse)
{
    // update full document structure?
    // trigger LspProject* document decls updates?

}

fn void? Document.change(&self, List{DocChange} changes)
{
    // update document scope structure

}

fn void Document.close(&self)
{
    self._allocator.free();
}


