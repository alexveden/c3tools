module c3tools::lsp;

<*
 Kind of symbol of a project or document
*>
enum SymbolKind
{
    NA,  // ZII unknown kind
    MODULE,  // os::
    METHOD,  // struct fn Foo.bar() or self.bar() or Foo.@macro_callable
    FIELD,  // struct self.field
    CALLABLE,  // standalone some_fn() / @some_macro
    GLOBAL_VAR,  // global scope variable
    LOCAL_VAR,  // local_i
    LOCAL_INFER,  // if(try err = foo) / foreach(i, f : bar.items())
    LOCAL_OPTIONAL,  // if(catch err = foo)
    PARAM,  // function argument
    CONSTANT,  // FOO_BAR (may be owned by enum or fault)
    ENUM,  // MyEnum.BAR / MyFault.ANOTHER
    STRUCT,  // struct Name
    TYPE, // custom TypeName
    GENERIC, // generic type List(<int>)
    ARRAY,  // array or List or other collection of items
    BUILTIN, // represents builtin type/func/const/keyword
}

fault LspError {
    SYMBOL_NOT_FOUND,
    NAME_TOO_LONG,
}

enum PositionLocation {
    NA,  // unknown
    GLOBAL,  // global file scope
    DECL,  // inside type definition, struct/enum/... scope or fn/macro signature
    LOCAL, // inside function scope
}

struct Position
{
    uint line;
    uint col;
}
$assert(Position.sizeof == 8);

struct Range
{
    struct start
    {
        uint line;
        uint col;
    }

    struct end
    {
        uint line;
        uint col;
    }
}

struct DocChange
{
    String value;
    Range range;
}
