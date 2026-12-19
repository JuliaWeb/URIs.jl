module URIs

export URI,
       queryparams, queryparampairs, absuri, splitfilepath,
       escapeuri, unescapeuri, escapepath,
       resolvereference

import Base.==
import Serialization

_is_forbidden_ascii(c::Char) = c <= ' ' || c == '\x7f'

function _reject_forbidden_ascii(s::AbstractString, field::Symbol)
    if any(_is_forbidden_ascii, s)
        throw(ArgumentError("URI $field contains raw whitespace or control characters; see RFC 3986"))
    end
end

_is_ascii_digit(c::Char) = '0' <= c <= '9'
_is_ascii_alpha(c::Char) = 'A' <= c <= 'Z' || 'a' <= c <= 'z'
_is_hex_digit(c::Char) = _is_ascii_digit(c) || 'A' <= c <= 'F' || 'a' <= c <= 'f'
_is_unreserved(c::Char) = _is_ascii_alpha(c) || _is_ascii_digit(c) || c in "-._~"
_is_sub_delim(c::Char) = c in "!\$&'()*+,;="
_is_userinfo_char(c::Char) = _is_unreserved(c) || _is_sub_delim(c) || c == ':'
_is_reg_name_char(c::Char) = _is_unreserved(c) || _is_sub_delim(c)

function _is_valid_encoded_component(s::AbstractString, valid_ascii::F) where {F}
    i = firstindex(s)
    stop = lastindex(s)
    while i <= stop
        c = s[i]
        if c == '%'
            first_hex = nextind(s, i)
            first_hex <= stop || return false
            second_hex = nextind(s, first_hex)
            second_hex <= stop || return false
            _is_hex_digit(s[first_hex]) && _is_hex_digit(s[second_hex]) || return false
            i = nextind(s, second_hex)
        else
            isascii(c) && !valid_ascii(c) && return false
            i = nextind(s, i)
        end
    end
    return true
end

_is_valid_userinfo(s::AbstractString) = _is_valid_encoded_component(s, _is_userinfo_char)
function _is_valid_host(s::AbstractString)
    # The parser removes brackets from IP literals, so ':' distinguishes them
    # from registered names here.
    occursin(':', s) || return _is_valid_encoded_component(s, _is_reg_name_char)
    first(s) in "vV" && return occursin(r"^[vV][0-9A-Fa-f]+\.[-A-Za-z0-9._~!$&'()*+,;=:]+$", s)
    return _is_ipv6_literal(s)
end

# RFC 3986 section 3.2.2 IPv6address, with an optional RFC 6874 zone ID ("%25" and the
# zone). Scans bytes without allocating, so parsing an IPv6 URI stays allocation-free.
function _is_ipv6_literal(s::AbstractString)
    stop = ncodeunits(s)
    zone = findfirst("%25", s)
    if zone !== nothing
        last(zone) < stop || return false
        _is_valid_encoded_component(SubString(s, last(zone) + 1), _is_unreserved) || return false
        stop = first(zone) - 1
    end
    groups = 0
    compressed = false
    i = 1
    if stop >= 2 && codeunit(s, 1) == UInt8(':') && codeunit(s, 2) == UInt8(':')
        compressed = true
        i = 3
    end
    while i <= stop
        j = i
        while j <= stop && _is_hex_digit(Char(codeunit(s, j)))
            j += 1
        end
        if j <= stop && codeunit(s, j) == UInt8('.')
            # An IPv4 address can only end the address.
            _is_ipv4_address(s, i, stop) || return false
            groups += 2
            break
        end
        1 <= j - i <= 4 || return false
        groups += 1
        j > stop && break
        codeunit(s, j) == UInt8(':') || return false
        if j < stop && codeunit(s, j + 1) == UInt8(':')
            compressed && return false
            compressed = true
            i = j + 2
        else
            i = j + 1
            i > stop && return false
        end
    end
    # "::" stands for at least one zero group.
    return compressed ? groups <= 7 : groups == 8
end

# Bytes `start:stop` of `s` are dec-octet "." dec-octet "." dec-octet "." dec-octet,
# without leading zeros.
function _is_ipv4_address(s::AbstractString, start::Int, stop::Int)
    dots = value = digits = 0
    for k in start:stop
        b = codeunit(s, k)
        if UInt8('0') <= b <= UInt8('9')
            digits > 0 && value == 0 && return false
            value = 10 * value + (b - UInt8('0'))
            digits += 1
            value > 255 && return false
        elseif b == UInt8('.') && digits > 0
            dots += 1
            value = digits = 0
        else
            return false
        end
    end
    return dots == 3 && digits > 0
end

# `str` for an error message: everything from the authority up to the last '@' of the string,
# where a user name and password are, becomes "***". Using the last '@' also covers a password
# with a raw '/', '?', '#' or '@' in it.
function _redacted(str::AbstractString)
    # `findprev` rather than `findlast`, which passes the predicate on unspecialized and so is
    # not resolvable under `--trim`
    at = findprev(isequal('@'), str, lastindex(str))
    at === nothing && return String(str)
    slashes = findfirst("//", str)
    from = slashes === nothing || first(slashes) > at ? firstindex(str) : nextind(str, last(slashes))
    return string(SubString(str, firstindex(str), prevind(str, from)), "***", SubString(str, at))
end

const DEBUG_LEVEL = Ref(0)
include("debug.jl")
include("parseutils.jl")

struct ParseError <: Exception
    msg::String
end

"""
    URI(; scheme="", host="", port="", etc...)
    URI(str) = parse(URI, str::String)
    URI(uri::URI; component=value, ...)

A type representing a URI (e.g. a URL). It can be constructed from a string or
from the component keyword arguments `scheme`, `userinfo`, `host`, `port`,
`path`, `query`, and `fragment`. Passing an existing `URI` as the first argument
copies it and replaces the components supplied as keywords. Set a component to
`nothing` to remove it. An empty string keeps the component present but empty,
including its delimiter where the URI syntax distinguishes those states (for
example, `query=""` adds `?`, while `query=nothing` removes it).

The `URI` constructors automatically escape provided `query` collections,
typically given as `"key"=>"value"::Pair` or `Dict("key"=>"value")`. For all
other components, manually percent-encode them before passing them to the `URI`
constructor. Multiple values for one query key can be provided as
`Dict("key"=>["value1", "value2"])`; the constructor percent-encodes only the
values passed as the `query` part.

When constructing a `URI` from a `String`, you need to ensure that the string is correctly percent encoded already.

The `URI` struct stores the component parts in the following `SubString` fields:
  * `scheme`, e.g. `"http"` or `"https"`
  * `userinfo`, e.g. `"username:password"`
  * `host` e.g. `"julialang.org"`
  * `port` e.g. `"80"` or `""`
  * `path` e.g `"/"`
  * `query` e.g. `"Foo=1&Bar=2"`
  * `fragment`

The `uri` field caches the original input string when one is available. It can
be empty for a URI built or updated from components. Use `string(uri)` to get
the complete URI string.

The `queryparams(::URI)` function returns a `Dict` containing the `query`.

Note that you manually need to percent decode the content of the individual component fields before you further use
their content, as they are returned in percent-encoded form.
"""
struct URI
    uri::String
    scheme::SubString{String}
    userinfo::SubString{String}
    host::SubString{String}
    port::SubString{String}
    path::SubString{String}
    query::SubString{String}
    fragment::SubString{String}
end

const absent = SubString("absent", 1, 0)

const emptyuri = (()->begin
    uri = ""
    return URI(uri, absent, absent, absent, absent, absent, absent, absent)
end)()

const nostring = ""

function URI(uri::URI; scheme::Union{Nothing,AbstractString}=uri.scheme,
                              userinfo::Union{Nothing,AbstractString}=uri.userinfo,
                              host::Union{Nothing,AbstractString}=uri.host,
                              port::Union{Nothing,Integer,AbstractString}=uri.port,
                              path::Union{Nothing,AbstractString}=uri.path,
                              query=uri.query,
                              fragment::Union{Nothing,AbstractString}=uri.fragment)

    scheme = something(scheme, absent)
    userinfo = something(userinfo, absent)
    host = something(host, absent)
    path = something(path, absent)
    fragment = something(fragment, absent)

    if port === nothing
        port = absent
    elseif port !== absent
        port = string(port)
    end
    querys = query === nothing ? absent : query isa AbstractString ? query : escapeuri(query)

    @require isempty(host) || host[end] != '/' "`host` must not end with '/'"
    @require !isabsent(host) || isabsent(port) "`port` requires an authority component"
    @require !isabsent(host) || isabsent(userinfo) "`userinfo` requires an authority component"
    @require isabsent(host) || isempty(path) || startswith(path, "/") "`path` with an authority component must be empty or start with '/'"
    @require !isabsent(host) || !startswith(path, "//") "`path` without an authority component must not start with '//'"

    # reject raw ASCII whitespace and control characters in all components
    !isabsent(scheme)    && _reject_forbidden_ascii(scheme, :scheme)
    !isabsent(userinfo)  && _reject_forbidden_ascii(userinfo, :userinfo)
    !isabsent(host)      && _reject_forbidden_ascii(host, :host)
    if port !== absent
        _reject_forbidden_ascii(port, :port)
    end
    !isabsent(path)      && _reject_forbidden_ascii(path, :path)
    !isabsent(querys)    && _reject_forbidden_ascii(querys, :query)
    !isabsent(fragment)  && _reject_forbidden_ascii(fragment, :fragment)
    !isabsent(userinfo) && !_is_valid_userinfo(userinfo) &&
        throw(ArgumentError("Invalid URI userinfo: characters other than unreserved, sub-delims and ':' must be percent-encoded"))
    !isabsent(host) && !_is_valid_host(host) &&
        throw(ArgumentError("Invalid URI host: $host"))
    port !== absent && !all(_is_ascii_digit, port) &&
        throw(ArgumentError("Invalid URI port: $port"))

    return URI(nostring, scheme, userinfo, host, port, path, querys, fragment)
end

URI(;kw...) = URI(emptyuri; kw...)
URI(str::AbstractString; kw...) = isempty(kw) ? parse(URI, str) : URI(URI(str); kw...)

# Kept for backwards compatibility with internal RegexAndMatchData helpers/tests;
# `parse_uri_reference` uses `_parse_uri_components` below and does not call PCRE2.
function uri_reference_regex_f()
    RegexAndMatchData(r"""^
    (?: ([^:/?#]+) :) ?                     # 1. scheme
    (?: // (?: ([^/?#@]*) @) ?              # 2. userinfo
           (?| (?: \[ ([^:\]]*:[^\]]*) \] ) # 3. host (ipv6)
             | ([^:/?#\[]*) )               # 3. host
           (?: : ([^/?#]*) ) ? ) ?          # 4. port
    ([^?#]*)                                # 5. path
    (?: \?([^#]*) ) ?                       # 6. query
    (?: [#](.*) ) ?                         # 7. fragment
    $"""x)
end

@inline function _uri_substr(str::Union{String, SubString{String}}, lo::Int, hi_excl::Int)::SubString{String}
    lo >= hi_excl && return SubString(str, 1, 0)
    return SubString(str, lo, prevind(str, hi_excl))
end

# Pure-Julia RFC 3986 Appendix B URI reference splitter.
# Avoids PCRE2 (`libpcre2-8`) overhead and dependency in trimmed/AOT builds.
function _parse_uri_components(str::Union{String, SubString{String}})::URI
    bytes = codeunits(str)
    n = length(bytes)
    pos = 1

    # 1. scheme: (?: ([^:/?#]+) :) ?
    scheme = absent
    i = 1
    @inbounds while i <= n
        b = bytes[i]
        if b == UInt8(':')
            if i > 1
                scheme = _uri_substr(str, 1, i)
                pos = i + 1
            end
            break
        elseif b == UInt8('/') || b == UInt8('?') || b == UInt8('#')
            break
        end
        i += 1
    end

    # 2-4. authority: (?: // (?: ([^/?#@]*) @)? (?: \[([^:\]]*:[^\]]*)\] | ([^:/?#\[]*)) (?: :([^/?#]*))? )?
    userinfo = absent
    host = absent
    port = absent
    if pos + 1 <= n && @inbounds(bytes[pos] == UInt8('/') && bytes[pos + 1] == UInt8('/'))
        pos += 2
        auth_end = pos
        @inbounds while auth_end <= n
            b = bytes[auth_end]
            (b == UInt8('/') || b == UInt8('?') || b == UInt8('#')) && break
            auth_end += 1
        end

        # Optional userinfo up to the first '@' in authority.
        j = pos
        @inbounds while j < auth_end
            if bytes[j] == UInt8('@')
                userinfo = _uri_substr(str, pos, j)
                pos = j + 1
                break
            end
            j += 1
        end

        # Host: bracketed IPv6/IPvFuture containing ':', or reg-name up to ':' / '['.
        if pos < auth_end && @inbounds(bytes[pos] == UInt8('['))
            has_colon = false
            rbrack = 0
            k = pos + 1
            @inbounds while k < auth_end
                b = bytes[k]
                if b == UInt8(']')
                    rbrack = k
                    break
                elseif b == UInt8(':')
                    has_colon = true
                end
                k += 1
            end
            if rbrack > 0 && has_colon
                host = _uri_substr(str, pos + 1, rbrack)
                pos = rbrack + 1
            else
                # Leaves '[' for path so the authority/path check below rejects it.
                host = SubString(str, 1, 0)
            end
        else
            k = pos
            @inbounds while k < auth_end
                b = bytes[k]
                (b == UInt8(':') || b == UInt8('[')) && break
                k += 1
            end
            host = _uri_substr(str, pos, k)
            pos = k
        end

        # Optional port starting with ':'.
        if pos < auth_end && @inbounds(bytes[pos] == UInt8(':'))
            port = _uri_substr(str, pos + 1, auth_end)
            pos = auth_end
        end
    end

    # 5. path: ([^?#]*)
    j = pos
    @inbounds while j <= n
        b = bytes[j]
        (b == UInt8('?') || b == UInt8('#')) && break
        j += 1
    end
    path = _uri_substr(str, pos, j)
    pos = j

    # 6. query: (?: \?([^#]*) )?
    query = absent
    if pos <= n && @inbounds(bytes[pos] == UInt8('?'))
        pos += 1
        j = pos
        @inbounds while j <= n && bytes[j] != UInt8('#')
            j += 1
        end
        query = _uri_substr(str, pos, j)
        pos = j
    end

    # 7. fragment: (?: #(.*) )?
    fragment = absent
    if pos <= n && @inbounds(bytes[pos] == UInt8('#'))
        fragment = _uri_substr(str, pos + 1, n + 1)
    end

    return URI(str, scheme, userinfo, host, port, path, query, fragment)
end


"""
https://tools.ietf.org/html/rfc3986#section-3
"""
function parse_uri(str::AbstractString; kw...)
    uri = parse_uri_reference(str; kw...)
    if isempty(uri.scheme)
        throw(URIs.ParseError("URI without scheme: $(_redacted(str))"))
    end
    return uri
end

"""
https://tools.ietf.org/html/rfc3986#section-4.1
"""
function parse_uri_reference(str::Union{String, SubString{String}};
                             strict = false)
    try
        _reject_forbidden_ascii(str, :uri)
    catch e
        # Keep this path concrete for ahead-of-time compilation. Reading an
        # ArgumentError's abstractly typed message makes the compiler retain
        # generic string conversion even though _reject_forbidden_ascii owns it.
        e isa ArgumentError && throw(ParseError(
            "URI uri contains raw whitespace or control characters; see RFC 3986",
        ))
        rethrow()
    end
    isvalid(str) || throw(ParseError("URI contains invalid character"))
    uri = _parse_uri_components(str)
    if !isabsent(uri.userinfo) && !_is_valid_userinfo(uri.userinfo)
        throw(ParseError("Invalid URI userinfo in $(_redacted(str))"))
    end
    # The host or port of a malformed authority can hold part of a password, so these
    # messages show the redacted string rather than the component.
    if !isabsent(uri.host) && !_is_valid_host(uri.host)
        throw(ParseError("Invalid URI host in $(_redacted(str))"))
    end
    if !isabsent(uri.port) && !all(_is_ascii_digit, uri.port)
        throw(ParseError("Invalid URI port in $(_redacted(str))"))
    end
    # After an authority the path is empty or starts with '/' (RFC 3986 section 3.3). The
    # pattern leaves the rest of an authority it cannot split in the path instead, as in
    # `http://[localhost]/` (host "") or `http://[::1]x/` (host "::1").
    if !isabsent(uri.host) && !isempty(uri.path) && !startswith(uri.path, '/')
        throw(ParseError("Invalid URI authority in $(_redacted(str))"))
    end
    if strict
        ensurevalid(uri)
        uristring(uri) == str || throw(ParseError("URI does not round-trip: $(_redacted(str))"))
    end
    return uri
end

# The parser matches against `String` memory, so copy other string types.
parse_uri_reference(str; strict = false) =
    parse_uri_reference(String(str); strict)

Base.parse(::Type{URI}, str::AbstractString) = parse_uri_reference(str)

"""
    tryparse(URI, str::AbstractString) -> Union{URI,Nothing}

Parse `str` as a URI reference. Return `nothing` instead of throwing a
`URIs.ParseError` when parsing fails.

Like `parse(URI, str)`, this accepts both absolute URIs and relative URI
references.
"""
function Base.tryparse(::Type{URI}, str::AbstractString)
    try
        return parse(URI, str)
    catch e
        e isa ParseError && return nothing
        rethrow()
    end
end

function ensurevalid(uri::URI)
    # https://tools.ietf.org/html/rfc3986#section-3.1
    # ALPHA *( ALPHA / DIGIT / "+" / "-" / "." ), spelled out because Julia
    # regexes match Unicode letters with [[:alpha:]].
    if !(uri.scheme === absent ||
         occursin(r"^[A-Za-z][A-Za-z0-9+\-.]*$", uri.scheme))
        throw(ParseError("Invalid URI scheme: $(uri.scheme)"))
    end
    # https://tools.ietf.org/html/rfc3986#section-3.2.2
    # unreserved / pct-encoded / sub-delims
    if !(uri.host === absent ||
         occursin(r"^[:[:alnum:]\-._~%!$&'()*+,;=]+$", uri.host))
        throw(ParseError("Invalid URI host: $(uri.host)"))
    end
    # https://tools.ietf.org/html/rfc3986#section-3.2.3
    # "port number in decimal"
    if !(uri.port === absent || occursin(r"^\d+$", uri.port))
        throw(ParseError("Invalid URI port: $(uri.port)"))
    end

    # https://tools.ietf.org/html/rfc3986#section-3.3
    # unreserved / pct-encoded / sub-delims / ":" / "@"
    if !(uri.path === absent ||
         occursin(r"^[/[:alnum:]\-._~%!$&'()*+,;=:@]*$", uri.path))
        throw(ParseError("Invalid URI path: $(uri.path)"))
    end

    # Strict parsing also rejects '=', ';' and '%' in a host, which the
    # reg-name rule of RFC 3986 allows.
    if !(uri.host === absent) &&
        (occursin("=", uri.host) ||
         occursin(";", uri.host) ||
         occursin("%", uri.host))
        throw(ParseError("Invalid URI host: $(uri.host)"))
    end
end

"""
https://tools.ietf.org/html/rfc3986#section-4.3
"""
isabsolute(uri::URI) =
    !isempty(uri.scheme) &&
     isempty(uri.fragment) &&
    (isempty(uri.host) || isempty(uri.path) || isabspath(uri))

"""
https://tools.ietf.org/html/rfc7230#section-5.3.1
https://tools.ietf.org/html/rfc3986#section-3.3
"""
isabspath(uri::URI) = startswith(uri.path, "/") && !startswith(uri.path, "//")

==(a::URI,b::URI) = a.scheme      == b.scheme      &&
                    a.host        == b.host        &&
                    normalport(a) == normalport(b) &&
                    a.path        == b.path        &&
                    a.query       == b.query       &&
                    a.fragment    == b.fragment    &&
                    a.userinfo    == b.userinfo

# Hash what `==` compares, so equal URIs work as `Dict` keys and `Set` members.
Base.hash(u::URI, h::UInt) = hash((u.scheme, u.host, normalport(u), u.path,
                                   u.query, u.fragment, u.userinfo), hash(URI, h))

normalport(uri::URI) = uri.scheme == "http"  && uri.port == "80" ||
                       uri.scheme == "https" && uri.port == "443" ?
                       absent : uri.port

hoststring(h) = ':' in h ? "[$h]" : h

function Base.show(io::IO, uri::URI)
    print(io, "URI(")
    show(io, string(uri))
    print(io, ")")
end

showparts(io::IO, uri::URI) =
    print(io, "URI(\"", uri.uri, "\"\n",
              "    scheme = \"", uri.scheme, "\"",
                       uri.scheme === absent ? " (absent)" : "", ",\n",
              "    userinfo = \"", uri.userinfo, "\"",
                       uri.userinfo === absent ? " (absent)" : "", ",\n",
              "    host = \"", uri.host, "\"",
                       uri.host === absent ? " (absent)" : "", ",\n",
              "    port = \"", uri.port, "\"",
                       uri.port === absent ? " (absent)" : "", ",\n",
              "    path = \"", uri.path, "\"",
                       uri.path === absent ? " (absent)" : "", ",\n",
              "    query = \"", uri.query, "\"",
                       uri.query === absent ? " (absent)" : "", ",\n",
              "    fragment = \"", uri.fragment, "\"",
                       uri.fragment === absent ? " (absent)" : "", ")\n")

showparts(uri::URI) = showparts(stdout, uri)

Base.print(io::IO, u::URI) = print(io, string(u))

Base.string(u::URI) = u.uri === nostring ? uristring(u) : u.uri

# Serialization copies each `SubString`, which loses the identity of the `absent`
# sentinel (#75), so absent components are written as `nothing`. The leading `Int`
# marker tells this format apart from URIs.jl <= 1.7.0 streams, which start with a `String`.
const SERIALIZATION_VERSION = 1

function Serialization.serialize(s::Serialization.AbstractSerializer, uri::URI)
    Serialization.serialize_type(s, URI)
    Serialization.serialize(s, SERIALIZATION_VERSION)
    Serialization.serialize(s, uri.uri)
    for c in (uri.scheme, uri.userinfo, uri.host, uri.port, uri.path, uri.query, uri.fragment)
        Serialization.serialize(s, isabsent(c) ? nothing : c)
    end
    return nothing
end

function Serialization.deserialize(s::Serialization.AbstractSerializer, ::Type{URI})
    marker = Serialization.deserialize(s)
    if marker isa Integer
        marker == SERIALIZATION_VERSION || throw(ErrorException(
            "unsupported URI serialization format $marker, expected at most $SERIALIZATION_VERSION; a newer version of URIs.jl is required to read this stream"))
        uri = Serialization.deserialize(s)::String
        return URI(uri, ntuple(_ -> something(Serialization.deserialize(s), absent)::SubString{String}, 7)...)
    end
    # URIs.jl <= 1.7.0 wrote all eight fields, with absent components as "". Read
    # them all to keep the stream aligned; reparsing the cached string restores
    # empty components, and the fields cover a string the parser now rejects.
    uri = marker::String
    fields = ntuple(_ -> Serialization.deserialize(s)::SubString{String}, 7)
    parsed = isempty(uri) ? nothing : tryparse(URI, uri)
    parsed === nothing || return parsed
    return URI(uri, map(c -> isempty(c) ? absent : c, fields)...)
end

#isabsent(ui) = isempty(ui) && !(ui === blank)
isabsent(ui) = ui === absent

function formaturi(io::IO,
                   scheme::AbstractString,
                   userinfo::AbstractString,
                   host::AbstractString,
                   port::AbstractString,
                   path::AbstractString,
                   query::AbstractString,
                   fragment::AbstractString)

    isempty(scheme)      || print(io, scheme, isabsent(host) ?
                                           ":" : "://")
    isempty(scheme) && !isabsent(host) && print(io, "//")
    isabsent(userinfo)   || print(io, userinfo, "@")
    isempty(host)        || print(io, hoststring(host))
    isabsent(port)       || print(io, ":", port)
    isempty(path)        || print(io, path)
    isabsent(query)      || print(io, "?", query)
    isabsent(fragment)   || print(io, "#", fragment)

    return io
end

uristring(a...) = String(take!(formaturi(IOBuffer(), a...)))

function uristring(u::URI)
    io = IOBuffer()
    formaturi(io, u.scheme, u.userinfo, u.host, u.port,
              u.path, u.query, u.fragment)
    return String(take!(io))
end

"""
    queryparams(::URI) -> Dict
    queryparams(query_str::AbstractString) -> Dict

Returns a `Dict` containing the `query` parameter string parsed according to
the key=value pair formatting convention.

Note that duplicate query param values are not supported; if needed, use `queryparampairs`.

Note that this is not part of the formal URI grammar, merely a common parsing
convention — see [RFC 3986](https://tools.ietf.org/html/rfc3986#section-3.4).
"""
queryparams(uri::URI) = queryparams(uri.query)

function queryparams(q::AbstractString)
    params = Dict{String,String}()
    for entry in split(q, "&"; keepempty=false)
        pair = _queryparampair(entry)
        params[pair.first] = pair.second
    end
    return params
end

"""
    queryparampairs(::URI) -> Vector{Pair{String, String}}
    queryparampairs(query_str::AbstractString) -> Vector{Pair{String, String}}

Identical to `queryparams`, but returns a `Vector{Pair{String, String}}` containing the `query` parameter string parsed according to
the key=value pair formatting convention.

Note that this is not part of the formal URI grammar, merely a common parsing
convention — see [RFC 3986](https://tools.ietf.org/html/rfc3986#section-3.4).
"""
queryparampairs(uri::URI) = queryparampairs(uri.query)

function queryparampairs(q::AbstractString)
    params = Pair{String,String}[]
    for entry in split(q, "&"; keepempty=false)
        push!(params, _queryparampair(entry))
    end
    return params
end

function _queryparampair(entry::AbstractString)
    separator = findfirst('=', entry)
    if separator === nothing
        key = String(entry)
        value = ""
    else
        key = separator == firstindex(entry) ? "" :
            String(SubString(entry, firstindex(entry), prevind(entry, separator)))
        value = separator == lastindex(entry) ? "" :
            String(SubString(entry, nextind(entry, separator)))
    end
    return unescapeuri(decodeplus(key)) => unescapeuri(decodeplus(value))
end

# Validate known URI formats
const uses_authority = ["https", "http", "ws", "wss", "hdfs", "ftp", "gopher", "nntp", "telnet", "imap", "wais", "file", "mms", "shttp", "snews", "prospero", "rtsp", "rtspu", "rsync", "svn", "svn+ssh", "sftp" ,"nfs", "git", "git+ssh", "ldap", "s3", "ssh", "gemini"]
const non_hierarchical = ["gopher", "hdl", "mailto", "news", "telnet", "wais", "imap", "snews", "sip", "sips"]
const uses_query = ["http", "wais", "imap", "https", "shttp", "mms", "gopher", "rtsp", "rtspu", "sip", "sips", "ldap", "gemini", "ws", "wss", "mailto"]
const uses_fragment = ["hdfs", "ftp", "hdl", "http", "gopher", "news", "nntp", "wais", "https", "shttp", "snews", "file", "prospero", "gemini"]

"checks if a `URI` is valid"
function Base.isvalid(uri::URI)
    sch = lowercase(uri.scheme)
    isempty(sch) && throw(ArgumentError("can not validate relative URI"))
    if ((sch in non_hierarchical) && (i = findfirst(isequal('/'), uri.path); i !== nothing && i > 1)) ||       # path hierarchy not allowed
       (!(sch in uses_query) && !isempty(uri.query)) ||                    # query component not allowed
       (!(sch in uses_fragment) && !isempty(uri.fragment)) ||              # fragment identifier component not allowed
       (!(sch in uses_authority) && (!isempty(uri.host) || ("" != uri.port) || !isempty(uri.userinfo))) # authority component not allowed
        return false
    end
    return true
end

# RFC3986 Unreserved Characters (and '~' Unsafe per RFC1738).
@inline issafe(c::Char) = c == '-' ||
                          c == '.' ||
                          c == '_' ||
                          (isascii(c) && (isletter(c) || isnumeric(c)))

"""
    escapeuri(x)

Apply URI percent-encoding to escape special characters in `x`.
"""
function escapeuri end

# Percent-encode every UTF-8 byte of `c`, even when the character is unreserved.
escapeuri(c::Char) = escapeuri(string(c), _ -> false)

@inline hexdigit(b::UInt8) = b < 0xa ? UInt8('0') + b : UInt8('A') + (b - 0xa)

# `safe` judges each character; an unsafe character, or a byte that is not UTF-8,
# is percent-encoded byte by byte. Writing bytes keeps this method resolvable under
# `--trim`; `join` over a generator reaches `Base.AnnotatedString`, which trimming
# cannot resolve.
function escapeuri(str::AbstractString, safe::Function=issafe)
    s = str isa Union{String,SubString{String}} ? str : String(codeunits(str))
    bytes = codeunits(s)
    firstescape = 1
    # Built-in policies keep only ASCII bytes, so their safe prefix can be copied.
    if s isa String && (safe === issafe || safe === ispathsafe)
        while firstescape <= length(bytes) && safe(Char(bytes[firstescape]))
            firstescape += 1
        end
        firstescape > length(bytes) && return s
    end
    out = UInt8[]
    sizehint!(out, length(bytes))
    for i in 1:(firstescape - 1)
        push!(out, bytes[i])
    end
    i = firstescape
    while i <= length(bytes)
        b = bytes[i]
        if b < 0x80
            safe(Char(b)) ? push!(out, b) : push!(out, UInt8('%'), hexdigit(b >> 4), hexdigit(b & 0xf))
            i += 1
            continue
        end
        c, next = iterate(s, i)
        keep = isvalid(c) && safe(c)
        for j in i:(next - 1)
            b = bytes[j]
            keep ? push!(out, b) : push!(out, UInt8('%'), hexdigit(b >> 4), hexdigit(b & 0xf))
        end
        i = next
    end
    return String(out)
end

escapeuri(bytes::Vector{UInt8}) = bytes
escapeuri(v::Number) = escapeuri(string(v))
escapeuri(v::Symbol) = escapeuri(string(v))

"""
    escapeuri(key, value)
    escapeuri(query_vals)

Percent-encode and concatenate a value pair(s) as they would conventionally be
encoded within the query part of a URI.
"""
escapeuri(key, value) = string(escapeuri(key), "=", escapeuri(value))
escapeuri(key, values::Vector) = escapeuri(key => v for v in values)
escapeuri(nt::NamedTuple) = escapeuri(pairs(nt))
escapeuri(p::Pair) = escapeuri((p,))
# Fallback method that expects the query argument to iterate key-value pairs
escapeuri(query) = isempty(query) ? absent : join((escapeuri(k, v) for (k,v) in query), "&")

decodeplus(q) = findfirst('+', q) === nothing ? q : replace(q, '+' => ' ')

"""
    unescapeuri(str)

Percent-decode a string according to the URI escaping rules. Each `%` must be
followed by two hexadecimal digits, or `unescapeuri` throws an `ArgumentError`.
"""
function unescapeuri(str::Union{String,SubString{String}})
    i = findfirst('%', str)
    i === nothing && return str
    bytes = codeunits(str)
    n = length(bytes)
    # Only ASCII %HH sequences change. Copy all other bytes verbatim, including
    # bytes that aren't valid UTF-8. Each escape shortens the result by two.
    # Skip two bytes after each % when sizing the output, so even a malformed
    # sequence like %%% cannot count as three escapes and undersize the buffer.
    len = n
    k = i
    while k <= n - 2
        if bytes[k] == UInt8('%')
            len -= 2
            k += 2
        end
        k += 1
    end
    out = Base.StringVector(len)
    copyto!(out, 1, bytes, 1, i - 1)
    j = i
    while i <= n
        b = bytes[i]
        if b == UInt8('%')
            i <= n - 2 || _invalid_percent_escape(str, i)
            hi = _hex_value(bytes[i + 1])
            lo = _hex_value(bytes[i + 2])
            (hi == 0xff || lo == 0xff) && _invalid_percent_escape(str, i)
            b = (hi << 4) | lo
            i += 2
        end
        out[j] = b
        i += 1
        j += 1
    end
    return String(out)
end

unescapeuri(str::AbstractString) = occursin('%', str) ? unescapeuri(String(str)) : str

@inline _hex_value(b::UInt8) = 0x30 <= b <= 0x39 ? b - 0x30 : 0x61 <= (b | 0x20) <= 0x66 ? (b | 0x20) - 0x57 : 0xff

@noinline function _invalid_percent_escape(str, i)
    # Show up to two complete characters after the percent sign.
    escape = SubString(str, i, min(nextind(str, i, 2), lastindex(str)))
    throw(ArgumentError("invalid percent escape: $(repr(escape))"))
end

ispathsafe(c::Char) = c == '/' || issafe(c)
"""
    escapepath(path)

Escape the path portion of a URI, given the string `path` containing embedded
`/` characters which separate the path segments.
"""
escapepath(path) = escapeuri(path, ispathsafe)

"""
    URIs.splitpath(path|uri; rstrip_empty_segment=true)

Splits the path into component segments based on `/`, according to
http://tools.ietf.org/html/rfc3986#section-3.3. Any fragment and query parts of
the string are ignored if present.

An `AbstractString` argument is treated as a path, not as a complete URI. Wrap
a complete URI string in `URI(...)` to split only its path component.

A final empty path segment (trailing '/') is removed, if present. This is
technically incompatible with the segment grammar of RFC3986, but it seems to
be a common recommendation to make paths with and without a trailing slash
equivalent. To preserve any final empty path segment, set
`rstrip_empty_segment=false`.

# Examples

```jldoctest
julia> URIs.splitpath(URI("http://example.com/foo/bar?a=b&c=d")) == ["foo", "bar"]
true

julia> URIs.splitpath("/foo/bar/") == ["foo", "bar"]
true
```
"""
splitpath(uri::URI; kws...) = splitpath(uri.path; kws...)

splitpath(path::AbstractString; rstrip_empty_segment::Bool=true) =
    _splitpath(path; rstrip_empty_segment).segments

function splitfilepath(path::AbstractString; rstrip_empty_segment::Bool=true)
    (isrootless, segs) = _splitpath(path; rstrip_empty_segment)
    isabs = ! isrootless
    @static if Sys.iswindows()
        if isabs
            seg1 = segs[1] * Base.Filesystem.path_separator # drive with root
            segs = segs[2:end]
            pushfirst!(segs, seg1)
        end
    else
        seg1 = Base.Filesystem.path_separator
        isabs && pushfirst!(segs, seg1)
    end
    segs
end

function splitfilepath(a::URI; kwargs...)
    a.scheme == "file" || throw(ArgumentError("splitfilepath requires a file URI, not scheme $(repr(String(a.scheme)))"))
    splitfilepath(a.path; kwargs...)
end

function _splitpath(path::AbstractString; rstrip_empty_segment::Bool=true)
    segments = String[]
    n = ncodeunits(path)
    n > 0 || return (; isrootless=true, segments)
    isrootless = path[1] != '/'
    i = isrootless ? 0 : 1
    start_ind = i + 1
    while true
        nexti = nextind(path, i)
        if nexti > n
            break
        end
        c = path[nexti]
        if c in ('?', '#')
            break
        end
        if c == '/'
            push!(segments, path[start_ind:i])
            start_ind = nexti + 1
        end
        i = nexti
    end
    push!(segments, path[start_ind:i])
    if rstrip_empty_segment && !isempty(segments) && isempty(segments[end])
        # Trailing slashes do not introduce a final segment by default.  This is
        # technically incompatible with the grammar of RFC3986, but seems to be
        # a common convention, and was present in URIs 1.0
        pop!(segments)
    end
    return (; isrootless, segments)
end

"""
    URIs.normpath(url)

Normalize the path portion of a URI by removing dot segments. This function
corresponds to the `remove_dot_segments` function described in Sec. 5.2.4 of
IETF RFC 3986.

Only complete `.` and `..` segments are removed. Other names, including `...`
and percent-encoded dots, are preserved; repeated slashes remain significant.

Refer to:
* https://tools.ietf.org/html/rfc3986#section-5.2.4
"""
normpath(url::URI) =
    URI(scheme=url.scheme, userinfo=url.userinfo, host=url.host, port=url.port,
        path=normpath(url.path), query=url.query, fragment=url.fragment)

function normpath(p::AbstractString)
    str = String(p)
    n = ncodeunits(str)
    # An unchanged String needs neither an output buffer nor a copy.
    dot = findfirst('.', str)
    while dot !== nothing
        if dot == 1 || codeunit(str, dot - 1) == UInt8('/')
            after = dot + 1
            after <= n && codeunit(str, after) == UInt8('.') && (after += 1)
            (after > n || codeunit(str, after) == UInt8('/')) && break
        end
        dot = findnext('.', str, dot + 1)
    end
    dot === nothing && return str

    input = SubString(str)
    output = UInt8[]
    sizehint!(output, ncodeunits(input))

    # RFC 3986 section 5.2.4. Views advance through the input; the output
    # buffer only appends segments or removes their bytes, keeping work linear.
    while !isempty(input)
        input = if startswith(input, "./")
            SubString(input, 3)
        elseif startswith(input, "../")
            SubString(input, 4)
        elseif startswith(input, "/./")
            SubString(input, 3)
        elseif input == "/."
            SubString(input, 1, 1)
        elseif startswith(input, "/../") || input == "/.."
            while !isempty(output) && pop!(output) != UInt8('/')
            end
            input == "/.." ? SubString(input, 1, 1) : SubString(input, 4)
        elseif input == "." || input == ".."
            break
        else
            next_slash = findnext(isequal('/'), input, nextind(input, 1))
            if next_slash === nothing
                _append_codeunits!(output, input)
                break
            end
            _append_codeunits!(output, SubString(input, 1, prevind(input, next_slash)))
            SubString(input, next_slash)
        end
    end
    return String(output)
end

# `append!(out, codeunits(s))` checks `out` and `s` for aliasing through `objectid`, which
# hashes all of `s`'s parent string, so appending segment by segment that way is quadratic.
function _append_codeunits!(out::Vector{UInt8}, s::SubString{String})
    for i in 1:ncodeunits(s)
        push!(out, codeunit(s, i))
    end
    return out
end

absuri(u, context) = absuri(URI(u), URI(context))

"""
    absuri(uri::Union{URI,AbstractString}, context::Union{URI,AbstractString}) -> URI

Construct an absolute URI, using `uri.path` and `uri.query` and filling in
other components from `context`.
"""
function absuri(uri::URI, context::URI)

    if !isempty(uri.host)
        return uri
    end

    @assert !isempty(context.scheme)
    @assert !isempty(context.host)
    @assert isempty(uri.port)

    return URI(context; path=uri.path, query=uri.query)
end

"""
    joinpath(uri::URI, parts::String...) -> URI

Join the path component of URI and other parts.

This follows filesystem-style path joining and appends a relative part to the
current path. Use [`resolvereference`](@ref) when resolving a URI reference
against a base URI, where the last path segment can be replaced.

If `uri` has no authority (host) component, the resulting path must not begin
with `"//"`, since such a URI cannot be represented (RFC 3986 Section 3.3);
an `ArgumentError` is thrown in that case.
"""
function Base.joinpath(uri::URI, parts::String...)
    path = uri.path
    for p in parts
        if startswith(p, '/')
            path = p
        elseif isempty(path) || endswith(path, '/')
            path *= p
        else
            path *= "/" * p
        end
    end

    if isempty(uri.path) && !startswith(path, "/")
        path = "/" * path
    end
    path = normpath(path)
    if isabsent(uri.host) && startswith(path, "//")
        throw(ArgumentError("URI without authority (host) cannot have a path " *
                            "beginning with \"//\" (RFC 3986 Section 3.3): $(repr(path))"))
    end
    return URI(uri; path=path)
end

"""
    resolvereference(base::Union{URI,AbstractString}, ref::Union{URI,AbstractString}) -> URI

Resolve a URI reference `ref` relative to the absolute base URI `base`,
complying with [RFC 3986 Section 5.2](https://tools.ietf.org/html/rfc3986#section-5.2).

If `ref` is an absolute URI, return `ref` unchanged.

# Examples

```jldoctest; setup = :(using URIs)
julia> u = resolvereference("http://example.org/foo/bar/", "/baz/")
URI("http://example.org/baz/")

julia> resolvereference(u, "./hello/world")
URI("http://example.org/baz/hello/world")

julia> resolvereference(u, "http://localhost:8000")
URI("http://localhost:8000")
```
"""
function resolvereference(base::URI, ref::URI)
    # In the case where the second URI is absolute, we just return the
    # reference URI. Refer to https://tools.ietf.org/html/rfc3986#section-5.2.2
    #
    # We also default to just returning the reference when the base URI is
    # non-absolute.
    if isempty(base.scheme) || !isempty(ref.scheme)
        return ref
    end

    # RFC 3986 tests whether a component is defined, not whether it is empty:
    # `//host` replaces the whole authority, userinfo included, and `?`
    # replaces the base query with an empty one.
    userinfo, host, port, path, query = if !isabsent(ref.host)
        ref.userinfo, ref.host, ref.port, ref.path, ref.query
    else
        path, query = if isempty(ref.path)
            base.path, isabsent(ref.query) ? base.query : ref.query
        else
            path = startswith(ref.path, "/") ? ref.path : resolveref_merge(base, ref)
            path, ref.query
        end
        base.userinfo, base.host, base.port, path, query
    end

    path = normpath(path)
    scheme = base.scheme
    fragment = ref.fragment

    return URI(;
        scheme=scheme,
        userinfo=userinfo,
        host=host,
        port=port,
        path=path,
        query=query,
        fragment=fragment
    )
end

resolvereference(base, ref) = resolvereference(URI(base), URI(ref))

"""
    resolveref_merge(base, ref)

Implementation of the "merge" routine described in RFC 3986 Sec. 5.2.3 for merging
a relative-path reference with the path of the base URI.
"""
function resolveref_merge(base, ref)
    if !isabsent(base.host) && isempty(base.path)
        "/" * ref.path
    else
        last_slash = findprev("/", base.path, lastindex(base.path))
        if last_slash === nothing
            ref.path
        else
            last_slash = first(last_slash)
            base.path[1:last_slash] * ref.path
        end
    end
end


Base.download(uri::URI, args...) = download(uristring(uri), args...)


include("deprecate.jl")
include("utils.jl")

end # module
