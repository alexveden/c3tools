module c3tools::lsp::log;
import std::io;

macro void error(String format, ...)
{
    io::eprintfn("ERROR - (%s:%d) ", $$FILE, $$LINE);
    io::eprintfn(format, ...$vaarg);
}

macro void debug(String format, ...)
{
    io::eprintfn("DEBUG - (%s:%d) ", $$FILE, $$LINE);
    io::eprintfn(format, ...$vaarg);
}

macro void trace(String format, ...)
{
    io::eprintfn("TRACE - (%s:%d) ", $$FILE, $$LINE);
    io::eprintfn(format, ...$vaarg);
}
