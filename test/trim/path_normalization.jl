using URIs

function @main(args::Vector{String})::Cint
    length(args) == 2 || return 2
    path, expected = args
    URIs.normpath(path) == expected || return 1
    URIs.normpath(URI(; scheme="file", path)).path == expected || return 1
    if startswith(path, "/")
        base = URI("http://example.test/base/file")
        joinpath(base, path).path == expected || return 1
        resolvereference(base, URI(; path)).path == expected || return 1
    end
    # Also exercise RFC 3986 unreserved encoding and query-pair encoding under --trim=safe.
    escapeuri("a~b/c", c -> URIs.issafe(c) || c == '~') == "a~b%2Fc" || return 1
    escapeuri("a~b/c", URIs.isunreserved) == "a~b%2Fc" || return 1
    escapeuri(["k" => "v 1", "p" => path]) == "k=v%201&p=" * escapeuri(path) || return 1
    escapeuri("tag", ["x y", "z"]) == "tag=x%20y&tag=z" || return 1
    query = "p=" * escapeuri(path)
    URI(; scheme="https", host="example.test", path="/q", query=["p" => path]).query == query || return 1
    queryparams(query)["p"] == path || return 1
    uri = URI("/q?" * query * "&&p=a+b#end")
    queryparampairs(uri) == ["p" => path, "p" => "a b"] || return 1
    queryparams(uri)["p"] == "a b" || return 1
    return 0
end
