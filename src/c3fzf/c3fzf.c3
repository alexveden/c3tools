module c3symbols;
import c3tools::ast @public;
import c3tools::lsp @public;
import c3tools::ast::lexer;
import std::io;
import c3lib::argparse;
import std::sort;
import std::collections::list;

struct FzfSettings
{
    String project_path;
    String stdlib_path;
    String module_filter;
    String type_filter;
    String item_filter;
    bool preview;
    int verbosity;
}

faultdef MODULE_NOT_FOUND, BAD_ARGUMENT;

struct ModuleDecl
{
    AstModule* mod;
    AstNode* decl;
}

fn int main(String[] args)
{
    // Defaults
    FzfSettings settings = {
        .stdlib_path = "",
        .project_path = ".",
        .module_filter = ".",
        .type_filter = "",
        .item_filter = "",
        .preview = false,
    };

    argparse::ArgParse agp = {
        .description = "c3 symbols fuzzy finder",
        .usage = "[options] [.|module_filter] [.|type_filter]",
        .options = {
            argparse::help_opt(),
            argparse::group_opt("Basic options"),
            {
                .long_name = "stdlib",
                .value = &settings.stdlib_path,
                .help = "stdlib path for std symbols"
            },
            {
                .long_name = "preview",
                .value = &settings.preview,
                .help = "preview symbols (requires full module name)"
            },
            {
                .long_name = "project",
                .value = &settings.project_path,
                .help = "project path"
            },
        },
    };

    if (catch err = agp.parse(args)) {
        agp.print_usage()!!;
        return 1;
    }

    if (agp.arguments.len > 0) settings.module_filter = agp.arguments[0];
    if (agp.arguments.len > 1) settings.type_filter = agp.arguments[1];

    if (catch err = find(&settings)) {
        return 1;
    }

    return 0;
}

fn void? find(FzfSettings* settings) @local
{
    if (settings.preview && settings.module_filter == ".") {
        io::printfn("You must pass full module name in a module filter argument, got .");
        return BAD_ARGUMENT~;
    }
    if (!settings.project_path) {
        io::printfn("project_path is not set");
        return BAD_ARGUMENT~;
    }

    path::Path proj_abs = path::tnew(settings.project_path).absolute(mem)!;
    settings.project_path = (String)proj_abs;
    defer proj_abs.free(mem);

    if (settings.stdlib_path) {
        path::Path std_abs = path::tnew(settings.stdlib_path).absolute(mem)!;
        settings.stdlib_path = (String)std_abs;
        std_abs.free(mem);
    }

    LspProject proj = project::new_LspProject(settings.project_path, settings.stdlib_path);
    defer proj.free();

    if (catch err = proj.load()) {
        io::printfn("c3 project load failed: %s", err);
        return err~;
    }

    proj.load_symbols()!;

    if (!settings.type_filter && !settings.preview) {
        return print_modules_list(settings, &proj);
    }

    List{ModuleDecl} declarations;
    declarations.init(mem, (sz)proj.modules.items_len);
    defer declarations.free();

    foreach (sym : proj.modules.iter_items()) {
        AstModule* m = sym.ptr.mod;

        if (settings.module_filter != ".") {
            if (settings.preview) {
                if (m.value != settings.module_filter) continue;
            } else {
                if (!m.value.contains(settings.module_filter)) continue;
            }
        }

        if (settings.type_filter == ".") {
            declarations.push((ModuleDecl){ .mod = m, .decl = null });
        }

        for LOOP: (AstTypeDef* decl = m.decls; decl != null; decl = (AstTypeDef*)decl.next) {
            if (settings.type_filter && settings.type_filter != ".") {
                if (!decl.value.contains(settings.type_filter)) continue;
            }

            for (AstNode* attr = decl.attributes; attr != null; attr = attr.next) {
                if (attr.value.starts_with("@local")) continue LOOP;
                if (attr.value.starts_with("@test")) continue LOOP;
            }

            declarations.push((ModuleDecl){ .mod = m, .decl = decl });
        }
    }

    if (declarations.size == 0) {
        io::printfn(
            "No declarations found with name: %s: %s", settings.module_filter, settings.type_filter
        );
        return MODULE_NOT_FOUND~;
    }

    sort::quicksort(declarations.entries[:declarations.size], &cmp_decl);
    if (settings.preview) {
        return print_preview(
            settings, &proj, declarations, is_full_preview: settings.type_filter != ""
        );
    } else {
        foreach (mdecl : declarations) {
            io::printfn(
                "%s %s %s",
                mdecl.mod.value,
                mdecl.decl == null ? "." : mdecl.decl.value,
                mdecl.decl == null ? "" : lexer::token_type_to_string(mdecl.decl.type)
            );
        }
    }
}

// Sort the tests by their name in ascending order.
fn int cmp_str(String a, String b)
{
    sz an = a.len;
    sz bn = b.len;
    if (an > bn) @swap(a, b);
    foreach (i, ac : a) {
        char bc = b[i];
        if (ac != bc) return (int)(an > bn ? bc - ac : ac - bc);
    }
    return (int)(an - bn);
}

fn void? print_modules_list(FzfSettings* settings, LspProject* proj) @local
{
    List{String} modules;
    modules.init(mem, (sz)proj.modules.len());
    defer modules.free();

    foreach (mod : proj.modules.iter_names()) {
        if (settings.module_filter != ".") {
            if (!mod.contains(settings.module_filter)) continue;
        }

        modules.push(mod);
    }
    if (modules.size == 0) {
        io::printfn("No modules found with name: %s", settings.module_filter);
        return MODULE_NOT_FOUND~;
    }

    sort::quicksort(modules.entries[:modules.size], &cmp_str);

    foreach (m : modules) {
        io::printf("%s\n", m);
    }
}

macro void print_nodes(String format, AstNode* ast_nodes, String sep = "")
{
    for (AstNode* node = ast_nodes; node != null; node = node.next) {
        io::printf(format, node.value);
        if (node.next) {
            io::print(sep);
        }
    }
}

fn void print_decl_def(AstTypeDef* d, bool is_full_preview)
{
    assert(d.type == TokenType.DEF);

    io::printf("def %s = ", d.value);
    print_nodes("%s", d.ftype, sep: " ");
    io::printfn(";");
}

fn void print_decl_distinct(AstTypeDef* d, bool is_full_preview)
{
    assert(d.type == TokenType.DISTINCT);

    io::printf("distinct %s = ", d.value);
    print_nodes("%s", d.ftype);
    io::printfn(";");
}

fn void print_decl_const(AstTypeDef* d, bool is_full_preview)
{
    assert(d.type == TokenType.CONST);

    io::printf("const ");
    print_nodes("%s", d.ftype);
    io::printfn(" %s;", d.value);
}

fn void print_decl_enum(AstTypeDefEnumerable* d, bool is_full_preview)
{
    assert(d.type == TokenType.ENUM || d.type == TokenType.FAULT);

    if (is_full_preview) {
        io::print("\n");
        print_docs(d.docs);
    }

    io::printf("%s %s ", lexer::token_type_to_string(d.type), d.value);
    if (is_full_preview) {
        io::printfn("{");
        print_nodes("    %s,\n", d.values);
        io::printfn("}");
    } else {
        io::printfn("{ ... }");
    }
}

fn void print_decl_struct(AstTypeDefStructural* d, bool is_full_preview, uint indent = 0)
{
    if (is_full_preview && indent == 0) {
        io::print("\n");
        print_docs(d.docs);
    }

    DString idt = dstring::temp();
    for (uint i = 0; i < indent; i++) {
        idt.append(" ");
    }
    io::printf("%s%s %s ", idt.str_view(), lexer::token_type_to_string(d.type), d.value);

    if (is_full_preview) {
        print_nodes("%s ", d.attributes, sep: " ");
        io::printfn("{");
        for (AstTypeDef* node = d.members; node != null; node = (AstTypeDef*)node.next) {
            if (node.type == TokenType.STRUCT ||
                node.type == TokenType.BITSTRUCT ||
                node.type == TokenType.UNION) {
                print_decl_struct((AstTypeDefStructural*)node, true, indent + 4);
            } else {
                io::printf("%s    ", idt.str_view());
                print_nodes("%s", node.ftype);
                io::printf(" %s;\n", node.value);
            }
        }
        io::printfn("%s}", idt.str_view());
    } else {
        io::printfn("{ ... }");
    }
}

fn void print_docs(AstDoc* docs)
{
    if (!docs) return;

    io::printf(docs.value);
    for (AstDocContract* node = docs.contracts; node != null; node = (AstDocContract*)node.next) {
        io::printf("\n%s ", node.value);

        for (AstNode* contr = node.items; contr != null; contr = contr.next) {
            if (contr.type == TokenType.STRING || contr.type == TokenType.RAW_STRING) io::print(" ");
            io::printf("%s", contr.value);
        }
    }
    if (docs.contracts) io::print("\n");
    io::printfn("*>");
}

fn void print_decl_callable(AstCallable* d, bool is_full_preview)
{
    assert(d != null);
    if (is_full_preview) {
        io::printf("\n");
        print_docs(d.docs);
    }

    if (d.type == TokenType.FN) {
        io::printf("fn    ");
    } else if (d.type == TokenType.MACRO) {
        io::printf("macro ");
    } else {
        unreachable();
    }

    if (is_full_preview && d.ftype) {
        print_nodes("%s", d.ftype);
        if (d.ftype.value) io::printf(" ");
    }

    print_nodes("%s", d.name, sep: ".");

    io::printf("(");
    for (AstCallableParam* node = d.params; node != null; node = (AstCallableParam*)node.next) {
        if (is_full_preview) {
            if (node.param_type) {
                io::printf("%s", node.param_type.value);
                if (node.param_type.next && node.param_type.next.value != "=") {
                    print_nodes("%s", node.param_type.next);
                }
                io::print(" ");
            }
        }

        io::printf("%s", node.value);

        if (is_full_preview && node.param_type) {
            if (node.param_type.next && node.param_type.next.value == "=") {
                print_nodes("%s", node.param_type.next);
            }
        }
        if (node.next) {
            io::printf(", ");
        }
    }
    io::printf(")");

    if (is_full_preview) {
        if (d.attributes) {
            print_nodes(" %s", d.attributes, sep: " ");
        }
        io::printfn(" {} ");
    } else {
        io::printf("\n");
    }
}

fn String strip_path(FzfSettings* settings, String path)
{
    String result = path;
    if (settings.project_path && path.starts_with(settings.project_path)) {
        result = path[settings.project_path.len..];
    }

    if (settings.stdlib_path && path.starts_with(settings.stdlib_path)) {
        result = path[settings.stdlib_path.len..];
    }

    if (result && result[0] == '/') result = result[1..];

    return result;
}

fn void? print_preview(
    FzfSettings* settings, LspProject* proj, List{ModuleDecl} declarations, bool is_full_preview
) @local
{
    SymbolItem* sym = proj.modules.first(settings.module_filter);
    if (sym == null) {
        io::printfn("module not found: %s", settings.module_filter);
        return;
    }

    io::printfn("module %s;\n", sym.ptr.mod.value);
    if (sym.ptr.mod.docs) {
        io::printf(sym.ptr.mod.docs.value);
        io::printfn("*>");
    }
    io::printfn("/*             FILES           */");

    for (sym = proj.modules.first(settings.module_filter);
         sym != null;
         sym = proj.modules.next(sym)) {
        AstModule* mod = sym.ptr.mod;

        io::printf("// %s", mod.value);
        for (AstNode* node = mod.attributes; node != null; node = node.next) {
            io::printf(" %s", node.value);
        }

        io::printf(" at: %s:%d\n", strip_path(settings, mod.file_path), mod.src_line);
    }

    io::printfn("\n\n/*             TYPES           */");
    foreach (d : declarations) {
        if (d.decl == null) continue;

        if (d.decl.type == TokenType.DEF) {
            print_decl_def((AstTypeDef*)d.decl, is_full_preview);
        } else if (d.decl.type == TokenType.DISTINCT) {
            print_decl_distinct((AstTypeDef*)d.decl, is_full_preview);
        } else if (d.decl.type == TokenType.ENUM || d.decl.type == TokenType.FAULT) {
            print_decl_enum((AstTypeDefEnumerable*)d.decl, is_full_preview);
        } else if (d.decl.type == TokenType.CONST) {
            print_decl_const((AstTypeDef*)d.decl, is_full_preview);
        } else if (d.decl.type == TokenType.STRUCT ||
                   d.decl.type == TokenType.BITSTRUCT ||
                   d.decl.type == TokenType.UNION) {
            print_decl_struct((AstTypeDefStructural*)d.decl, is_full_preview);
        } else {
            continue;
        }
    }

    io::printfn("\n\n/*             CALLABLE           */");
    foreach (d : declarations) {
        if (d.decl == null) continue;

        if (d.decl.type == TokenType.FN || d.decl.type == TokenType.MACRO) {
            print_decl_callable((AstCallable*)d.decl, is_full_preview);
        }
    }
}

fn int cmp_decl(ModuleDecl a, ModuleDecl b) @private
{
    if (a.decl == null || b.decl == null) {
        // synth module-wide decl filter
        if (a.decl == null && b.decl != null) return -1;
        if (a.decl != null && b.decl == null) return 1;
        return 0;
    }

    if (a.decl.type == b.decl.type) {
        return cmp_str(a.decl.value, b.decl.value);
    }

    bool a_callable = a.decl.type == TokenType.FN || a.decl.type == TokenType.MACRO;
    bool b_callable = b.decl.type == TokenType.FN || b.decl.type == TokenType.MACRO;
    bool a_named = a.decl.type == TokenType.STRUCT ||
                   a.decl.type == TokenType.DEF ||
                   a.decl.type == TokenType.DISTINCT;
    bool b_named = b.decl.type == TokenType.STRUCT ||
                   b.decl.type == TokenType.DEF ||
                   b.decl.type == TokenType.DISTINCT;

    if ((a_callable && b_callable) || (a_named && b_named)) {
        return cmp_str(a.decl.value, b.decl.value);
    }
    return (int)a.decl.type - (int)b.decl.type;
}
