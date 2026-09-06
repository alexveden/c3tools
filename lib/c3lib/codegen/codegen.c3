<*
 Code generation tool for C3, mimics original code structure

 Example:

```c3

CodeGen* c = CodeGen{}.new_init();
defer c.free();

c.@module("myfoo @if(%d)", c.indent);
c.@import("std::io");

c.@struct("MyType @local") {
    c.wn("float a");
    c.wn("int b");
    c.@struct("substruct") {
        c.wn("float c");
    };
};

c.@fn("void my_foo() @test"){
    c.@if("x == 1") {
        c.wn("int b = %s", c.indent);
    };
    c.@return("0");
};

io::printfn("%s", c.buf.str_view());
```
*>
module c3lib::codegen;

struct CodeGen
{
    int indent;
    DString buf;
}

<*
 CodeGen constructor
*>
fn CodeGen* CodeGen.new_init(&self)
{
    self.buf.init(mem);
    return self;
}

<*
 CodeGen destructor
*>
fn void CodeGen.free(&self)
{
    self.buf.free();
}

<* Reset CodeGen buffer and state *>
fn void CodeGen.reset(&self)
{
    self.buf.clear();
}

<* Writes current indentation *>
macro void CodeGen._indent_spaces(&self) @private
{
    for (int i = 0; i < self.indent; i++) {
        self.buf.append(" ");
    }
}

<* Writes new code (with indentation) *>
macro void CodeGen.ws(&self, String format, args...)
{
    self._indent_spaces();
    self.buf.appendf(format, ...args);
}

<* Writes new code statement indent + code + ;\n *>
macro void CodeGen.wn(&self, String format, args...)
{
    self.ws(format, ...args);
    self.buf.append(";\n");
}

<* Gen c3 module statement *>
macro void CodeGen.@module(&self, String format, args...)
{
    self._indent_spaces();
    self.buf.append("module ");
    self.buf.appendf(format, ...args);
    self.buf.append(";\n");
}

<* Gen c3 import statement *>
macro void CodeGen.@import(&self, String format, args...)
{
    self._indent_spaces();
    self.buf.append("import ");
    self.buf.appendf(format, ...args);
    self.buf.append(";\n");
}

<* Gen c3 return statement *>
macro void CodeGen.@return(&self, String format, args...)
{
    self._indent_spaces();
    self.buf.append("return ");
    self.buf.appendf(format, ...args);
    self.buf.append(";\n");
}

<* Gen c3 if statement *>
macro void CodeGen.@if(&self, String format, args...; @body())
{
    self._indent_spaces();
    self.buf.append("if(");
    self.buf.appendf(format, ...args);
    self.buf.append(") {\n");
    self.indent += 4;
    @body();
    self.indent -= 4;
    self.ws("}\n");
}

<* Gen c3 function body and scope *>
macro void CodeGen.@fn(&self, String format, args...; @body())
{
    if (self.indent == 0) self.ws("\n");

    self._indent_spaces();
    self.buf.append("fn ");
    self.buf.appendf(format, ...args);
    self.buf.append("\n{\n");
    self.indent += 4;
    @body();
    self.indent -= 4;
    self.ws("}\n");
}

<* Gen c3 struct (support sub-structs as well) *>
macro void CodeGen.@struct(&self, String format, args...; @body())
{
    if (self.indent == 0) self.ws("\n");

    self._indent_spaces();
    self.buf.append("struct ");
    self.buf.appendf(format, ...args);
    self.buf.append("\n{\n");
    self.indent += 4;
    @body();
    self.indent -= 4;
    self.ws("}\n");
}
