using Test
using Serialization

mutable struct URLTest
    name::String
    url::String
    isconnect::Bool
    expecteduri::URI
    shouldthrow::Bool
end

struct Offset
    off::UInt16
    len::UInt16
end

function parse_connect_target(target)
    t = parse(URI, "dummy://$target")
    if !isempty(t.userinfo) ||
       !isempty(t.path) ||
        isempty(t.host) ||
        isempty(t.port)

        throw(URIs.ParseError(""))
    end
    return t.host, t.port
end

function offset_uri(uri, offset)
    if offset == Offset(0,0)
        return SubString(uri, 1, 0)
    else
        return SubString(uri, offset.off, offset.off + offset.len-1)
    end
end

function URLTest(nm::String, url::String, isconnect::Bool, shouldthrow::Bool)
    URLTest(nm, url, isconnect, URI(""), shouldthrow)
end

function URLTest(nm::String, url::String, isconnect::Bool, offsets::NTuple{7, Offset}, shouldthrow::Bool)
    uri = URI(url, (offset_uri(url, o) for o in offsets)...)
    URLTest(nm, url, isconnect, uri, shouldthrow)
end

urls = [("hdfs://user:password@hdfshost:9000/root/folder/file.csv#frag", ["root", "folder", "file.csv"]),
            ("https://user:password@httphost:9000/path1/path2;paramstring?q=a&p=r#frag", ["path1", "path2;paramstring"]),
            ("https://user:password@httphost:9000/path1/path2?q=a&p=r#frag", ["path1","path2"]),
            ("https://user:password@httphost:9000/path1/path2;paramstring#frag", ["path1","path2;paramstring"]),
            ("https://user:password@httphost:9000/path1/path2#frag", ["path1","path2"]),
            ("file:///path/to/file/with%3fshould%3dwork%23fine", ["path","to","file","with%3fshould%3dwork%23fine"]),
            ("ftp://ftp.is.co.za/rfc/rfc1808.txt", ["rfc","rfc1808.txt"]),
            ("http://www.ietf.org/rfc/rfc2396.txt", ["rfc","rfc2396.txt"]),
            ("ldap://[2001:db8::7]/c=GB?objectClass?one", ["c=GB"]),
            ("mailto:John.Doe@example.com", ["John.Doe@example.com"]),
            ("news:comp.infosystems.www.servers.unix", ["comp.infosystems.www.servers.unix"]),
            ("tel:+1-816-555-1212", ["+1-816-555-1212"]),
            ("telnet://192.0.2.16:80/", []),
            ("urn:oasis:names:specification:docbook:dtd:xml:4.1.2", ["oasis:names:specification:docbook:dtd:xml:4.1.2"])
            ]

urltests = URLTest[
    URLTest("proxy request"
     ,"http://hostname/"
     ,false
         ,(Offset(1, 4) # UF_SCHEMA
         ,Offset(0, 0) # UF_USERINFO
         ,Offset(8, 8) # UF_HOST
         ,Offset(0, 0) # UF_PORT
         ,Offset(16, 1) # UF_PATH
         ,Offset(0, 0) # UF_QUERY
         ,Offset(0, 0) # UF_FRAGMENT
         )
     ,false
     ), URLTest("proxy request with port"
     ,"http://hostname:444/"
     ,false
         ,(Offset(1, 4) # UF_SCHEMA
         ,Offset(0, 0) # UF_USERINFO
         ,Offset(8, 8) # UF_HOST
         ,Offset(17, 3) # UF_PORT
         ,Offset(20, 1) # UF_PATH
         ,Offset(0, 0) # UF_QUERY
         ,Offset(0, 0) # UF_FRAGMENT
         )
     ,false
     ), URLTest("CONNECT request"
     ,"hostname:443"
     ,true
         ,(Offset(0, 0) # UF_SCHEMA
         ,Offset(0, 0) # UF_USERINFO
         ,Offset(1, 8) # UF_HOST
         ,Offset(10, 3) # UF_PORT
         ,Offset(0, 0) # UF_PATH
         ,Offset(0, 0) # UF_QUERY
         ,Offset(0, 0) # UF_FRAGMENT
         )
     ,false
     ), URLTest("proxy ipv6 request"
     ,"http://[1:2::3:4]/"
     ,false
         ,(Offset(1, 4) # UF_SCHEMA
         ,Offset(0, 0) # UF_USERINFO
         ,Offset(9, 8) # UF_HOST
         ,Offset(0, 0) # UF_PORT
         ,Offset(18, 1) # UF_PATH
         ,Offset(0, 0) # UF_QUERY
         ,Offset(0, 0) # UF_FRAGMENT
         )
     ,false
     ), URLTest("proxy ipv6 request with port"
     ,"http://[1:2::3:4]:67/"
     ,false
         ,(Offset(1, 4) # UF_SCHEMA
         ,Offset(0, 0) # UF_USERINFO
         ,Offset(9, 8) # UF_HOST
         ,Offset(19, 2) # UF_PORT
         ,Offset(21, 1) # UF_PATH
         ,Offset(0, 0) # UF_QUERY
         ,Offset(0, 0) # UF_FRAGMENT
         )
     ,false
     ), URLTest("CONNECT ipv6 address"
     ,"[1:2::3:4]:443"
     ,true
         ,(Offset(0, 0) # UF_SCHEMA
         ,Offset(0, 0) # UF_USERINFO
         ,Offset(2, 8) # UF_HOST
         ,Offset(12, 3) # UF_PORT
         ,Offset(0, 0) # UF_PATH
         ,Offset(0, 0) # UF_QUERY
         ,Offset(0, 0) # UF_FRAGMENT
         )
     ,false
     ), URLTest("ipv4 in ipv6 address"
     ,"http://[2001:0000:0000:0000:0000:0000:1.9.1.1]/"
     ,false
         ,(Offset(1, 4) # UF_SCHEMA
         ,Offset(0, 0) # UF_USERINFO
         ,Offset(9,37) # UF_HOST
         ,Offset(0, 0) # UF_PORT
         ,Offset(47, 1) # UF_PATH
         ,Offset(0, 0) # UF_QUERY
         ,Offset(0, 0) # UF_FRAGMENT
         )
     ,false
     ), URLTest("extra ? in query string"
     ,"http://a.tbcdn.cn/p/fp/2010c/??fp-header-min.css,fp-base-min.css,fp-channel-min.css,fp-product-min.css,fp-mall-min.css,fp-category-min.css,fp-sub-min.css,fp-gdp4p-min.css,fp-css3-min.css,fp-misc-min.css?t=20101022.css"
     ,false
         ,(Offset(1, 4) # UF_SCHEMA
         ,Offset(0, 0) # UF_USERINFO
         ,Offset(8,10) # UF_HOST
         ,Offset(0, 0) # UF_PORT
         ,Offset(18,12) # UF_PATH
         ,Offset(31,187) # UF_QUERY
         ,Offset(0, 0) # UF_FRAGMENT
         )
     ,false
     ), URLTest("space URL encoded"
     ,"/toto.html?toto=a%20b"
     ,false
         ,(Offset(0, 0) # UF_SCHEMA
         ,Offset(0, 0) # UF_USERINFO
         ,Offset(0, 0) # UF_HOST
         ,Offset(0, 0) # UF_PORT
         ,Offset(1,10) # UF_PATH
         ,Offset(12,10) # UF_QUERY
         ,Offset(0, 0) # UF_FRAGMENT
         )
     ,false
     ), URLTest("URL fragment"
     ,"/toto.html#titi"
     ,false
         ,(Offset(0, 0) # UF_SCHEMA
         ,Offset(0, 0) # UF_USERINFO
         ,Offset(0, 0) # UF_HOST
         ,Offset(0, 0) # UF_PORT
         ,Offset(1,10) # UF_PATH
         ,Offset(0, 0) # UF_QUERY
         ,Offset(12, 4) # UF_FRAGMENT
         )
     ,false
     ), URLTest("complex URL fragment"
     ,"http://www.webmasterworld.com/r.cgi?f=21&d=8405&url=http://www.example.com/index.html?foo=bar&hello=world#midpage"
     ,false
     ,(Offset(  1,  4) # UF_SCHEMA
      ,Offset(  0,  0) # UF_USERINFO
      ,Offset(  8, 22) # UF_HOST
      ,Offset(  0,  0) # UF_PORT
      ,Offset( 30,  6) # UF_PATH
      ,Offset( 37, 69) # UF_QUERY
      ,Offset(107,  7) # UF_FRAGMENT
      )
     ,false
     ), URLTest("complex URL from node js url parser doc"
     ,"http://host.com:8080/p/a/t/h?query=string#hash"
     ,false
     ,(   Offset(1, 4) # UF_SCHEMA
         ,Offset(0, 0) # UF_USERINFO
         ,Offset(8, 8) # UF_HOST
         ,Offset(17, 4) # UF_PORT
         ,Offset(21, 8) # UF_PATH
         ,Offset(30,12) # UF_QUERY
         ,Offset(43, 4) # UF_FRAGMENT
         )
         ,false
     ), URLTest("complex URL with basic auth from node js url parser doc"
     ,"http://a:b@host.com:8080/p/a/t/h?query=string#hash"
     ,false
     ,(   Offset(1, 4) # UF_SCHEMA
         ,Offset(8, 3) # UF_USERINFO
         ,Offset(12, 8) # UF_HOST
         ,Offset(21, 4) # UF_PORT
         ,Offset(25, 8) # UF_PATH
         ,Offset(34,12) # UF_QUERY
         ,Offset(47, 4) # UF_FRAGMENT
         )
        ,false
     ), URLTest("double @"
     ,"http://a:b@@hostname:443/"
     ,false
     ,true
     ), URLTest("proxy empty host"
     ,"http://:443/"
     ,false
     ,true
     ), URLTest("proxy empty port"
     ,"http://hostname:/"
     ,false
     ,true
     ), URLTest("CONNECT with basic auth"
     ,"a:b@hostname:443"
     ,true
     ,true
     ), URLTest("CONNECT empty host"
     ,":443"
     ,true
     ,true
     ), URLTest("CONNECT empty port"
     ,"hostname:"
     ,true
     ,true
     ), URLTest("CONNECT with extra bits"
     ,"hostname:443/"
     ,true
     ,true
     ), URLTest("space in URL"
     ,"/foo bar/"
     ,false
     ,true # s_dead
     ), URLTest("proxy basic auth with space url encoded"
     ,"http://a%20:b@host.com/"
     ,false
         ,(Offset(1, 4) # UF_SCHEMA
          ,Offset(8, 6) # UF_USERINFO
          ,Offset(15, 8) # UF_HOST
          ,Offset(0, 0) # UF_PORT
          ,Offset(23, 1) # UF_PATH
          ,Offset(0, 0) # UF_QUERY
          ,Offset(0, 0) # UF_FRAGMENT
         )
     ,false
     ), URLTest("carriage return in URL"
     ,"/foo\rbar/"
     ,false
     ,true # s_dead
     ), URLTest("proxy double : in URL"
     ,"http://hostname::443/"
     ,false
     ,true # s_dead
     ), URLTest("proxy basic auth with double :"
     ,"http://a::b@host.com/"
     ,false
         ,(Offset(1, 4) # UF_SCHEMA
         ,Offset(8, 4) # UF_USERINFO
         ,Offset(13, 8) # UF_HOST
         ,Offset(0, 0) # UF_PORT
         ,Offset(21, 1) # UF_PATH
         ,Offset(0, 0) # UF_QUERY
         ,Offset(0, 0) # UF_FRAGMENT
         )
     ,false
     ), URLTest("line feed in URL"
     ,"/foo\nbar/"
     ,false
     ,true # s_dead
     ), URLTest("proxy empty basic auth"
     ,"http://@hostname/fo"
     ,false
         ,(Offset(1, 4) # UF_SCHEMA
         ,Offset(0, 0) # UF_USERINFO
         ,Offset(9, 8) # UF_HOST
         ,Offset(0, 0) # UF_PORT
         ,Offset(17, 3) # UF_PATH
         ,Offset(0, 0) # UF_QUERY
         ,Offset(0, 0) # UF_FRAGMENT
         )
     ,false
     ), URLTest("proxy line feed in hostname"
     ,"http://host\name/fo"
     ,false
     ,true # s_dead
     ), URLTest("proxy % in hostname"
     ,"http://host%name/fo"
     ,false
     ,true # s_dead
     ), URLTest("proxy ; in hostname"
     ,"http://host;ame/fo"
     ,false
     ,true # s_dead
     ), URLTest("proxy basic auth with unreservedchars"
     ,"http://a!;-_!=+\$@host.com/"
     ,false
         ,(Offset(1, 4) # UF_SCHEMA
         ,Offset(8, 9) # UF_USERINFO
         ,Offset(18, 8) # UF_HOST
         ,Offset(0, 0) # UF_PORT
         ,Offset(26, 1) # UF_PATH
         ,Offset(0, 0) # UF_QUERY
         ,Offset(0, 0) # UF_FRAGMENT
         )
     ,false
     ), URLTest("proxy only empty basic auth"
     ,"http://@/fo"
     ,false
     ,true # s_dead
     ), URLTest("proxy only basic auth"
     ,"http://toto@/fo"
     ,false
     ,true # s_dead
     ), URLTest("proxy = in URL"
     ,"http://host=ame/fo"
     ,false
     ,true # s_dead
     ), URLTest("ipv6 address with Zone ID"
     ,"http://[fe80::a%25eth0]/"
     ,false
         ,(Offset(1, 4) # UF_SCHEMA
         ,Offset(0, 0) # UF_USERINFO
         ,Offset(9,14) # UF_HOST
         ,Offset(0, 0) # UF_PORT
         ,Offset(24, 1) # UF_PATH
         ,Offset(0, 0) # UF_QUERY
         ,Offset(0, 0) # UF_FRAGMENT
         )
     ,false
     ), URLTest("ipv6 address with Zone ID, but '%' is not percent-encoded"
     ,"http://[fe80::a%eth0]/"
     ,false
     ,true
     ), URLTest("ipv6 address ending with '%'"
     ,"http://[fe80::a%]/"
     ,false
     ,true # s_dead
     ), URLTest("ipv6 address with Zone ID including bad character"
     ,"http://[fe80::a%\$HOME]/"
     ,false
     ,true # s_dead
     ), URLTest("just ipv6 Zone ID"
     ,"http://[%eth0]/"
     ,false
     ,true # s_dead
     ), URLTest("tab in URL"
     ,"/foo\tbar/"
     ,false
     ,true
     ), URLTest("form feed in URL"
     ,"/foo\fbar/"
     ,false
     ,true
     )
]

@testset "URI" begin
    @testset "Constructors" begin
        @test string(URI("")) == ""
        @test URI(scheme="http", host="google.com") == URI("http://google.com")
        @test URI(scheme="http", host="google.com", path="/") == URI("http://google.com/")
        @test URI(scheme="http", host="google.com", userinfo="user") == URI("http://user@google.com")
        @test URI(scheme="http", host="google.com", path="/user") == URI("http://google.com/user")
        @test URI(scheme="http", host="google.com", query=Dict("key"=>"value")) == URI("http://google.com?key=value")
        @test URI(scheme="http", host="google.com", query=Dict()) |> string == "http://google.com"
        @test URI(scheme="http", host="google.com", path="/", fragment="user") == URI("http://google.com/#user")

        @test URI(URI("http://google.com/user")) == URI("http://google.com/user")
        @test URI(URI("http://google.com/user"); query=["key" => "value"]) == URI("http://google.com/user?key=value")
        @test URI("http://google.com/user"; query=["key" => "value"]) == URI("http://google.com/user?key=value")
        @test URI("http://google.com/user"; query="key" => "value") == URI("http://google.com/user?key=value")

        # `nothing` removes a component, while `""` keeps an empty component.
        source = URI("custom://user@example.com:8080/page?query#fragment")
        @test URI(source; scheme=nothing) == URI("//user@example.com:8080/page?query#fragment")
        @test URI(source; userinfo=nothing) == URI("custom://example.com:8080/page?query#fragment")
        @test URI(source; userinfo=nothing, host=nothing, port=nothing) == URI("custom:/page?query#fragment")
        @test URI(source; port=nothing) == URI("custom://user@example.com/page?query#fragment")
        @test URI(source; path=nothing) == URI("custom://user@example.com:8080?query#fragment")
        @test URI(source; query=nothing) == URI("custom://user@example.com:8080/page#fragment")
        @test URI(source; fragment=nothing) == URI("custom://user@example.com:8080/page?query")
        @test string(URI("https://example.com/page?query#fragment"; query="", fragment="")) == "https://example.com/page?#"
        @test URI(URI("#fragment")) == URI("#fragment")

        # Generic URI syntax permits authorities for arbitrary schemes.
        @test URI(URI("postgresql://localhost:5432/postgres"); userinfo="user:password") ==
              URI("postgresql://user:password@localhost:5432/postgres")

        # Precondition error messages refer to the function and component names (#26, #32).
        @test_throws ArgumentError("URI() requires `path` with an authority component must be empty or start with '/'") URI(; scheme="https", host="example.com", path="relative")
    end

    @testset "URIs.splitpath" begin
        @test URIs.splitpath("") == []
        @test URIs.splitpath("/") == []
        @test URIs.splitpath("a") == ["a"]
        @test URIs.splitpath("/a") == ["a"]
        @test URIs.splitpath("/a/bb/ccc") == ["a", "bb", "ccc"]
        # Support for stripping ? and # sufficies.
        # Shouldn't arise if used with url.path, where this part of the parsing
        # will already be done.
        @test URIs.splitpath("/a/b?query") == ["a", "b"]
        @test URIs.splitpath("/a/b#query/c") == ["a", "b"]
        @test URIs.splitpath("/a/b#frag") == ["a", "b"]

        # Support for non-ASCII code points — may arise after percent decoding
        @test URIs.splitpath("/α") == ["α"]
        @test URIs.splitpath("α/ββ/γγγ") == ["α", "ββ", "γγγ"]

        # Trailing slash handling
        @test URIs.splitpath("/a/") == ["a"]
        @test URIs.splitpath("/a/", rstrip_empty_segment=false) == ["a", ""]

        # URIs can be provided
        @test URIs.splitpath(URI("http://example.com/a/bb?query#frag")) == ["a", "bb"]
        @test URIs.splitpath(URI("http://example.com/a/bb/"),
                             rstrip_empty_segment=false) == ["a", "bb", ""]

        # Other cases
        @testset "$url - $splpath" for (url, splpath) in urls
            u = parse(URI, url)
            @test string(u) == url
            @test isvalid(u)
            @test URIs.splitpath(u) == splpath
        end
    end


    @static if Sys.iswindows()
    @testset "splitpath" begin
        @test URIs.splitpath(URI("file:///c:/foo/bar").path) == ["c:", "foo", "bar"]
        @test URIs.splitpath(URI("file:/c:/foo/bar").path) == ["c:", "foo", "bar"]
        @test URIs.splitpath(URI("file:c:/foo/bar").path) == ["c:", "foo", "bar"]
    end
    else
    @testset begin
        @test URIs.splitpath("foo/bar") == ["foo", "bar"]
        @test URIs.splitpath("/foo/bar") == ["foo", "bar"]
    end
    end

    @testset "splitfilepath" begin
        @static if Sys.iswindows()
            data = [
                (; url=URI("file:///c:/foo/bar"), urlpath="/c:/foo/bar", fspath="c:\\foo\\bar", fs_segs=["c:\\", "foo", "bar"]),
                (; url=URI("file:/c:/foo/bar"), urlpath="/c:/foo/bar", fspath="c:\\foo\\bar", fs_segs=["c:\\", "foo", "bar"]),
                (; url=URI("file:c:/foo/bar"), urlpath="c:/foo/bar", fspath="c:foo\\bar", fs_segs= ["c:", "foo", "bar"])
            ]
        else
            data = [
                (; url=URI("file:///foo/bar"), urlpath="/foo/bar", fspath="/foo/bar", fs_segs=["/", "foo", "bar"]),
                (; url=URI("file:/foo/bar"), urlpath="/foo/bar", fspath="/foo/bar", fs_segs=["/", "foo", "bar"]),
                (; url=URI("file:foo/bar"), urlpath="foo/bar", fspath="foo/bar", fs_segs= ["foo", "bar"])
            ]
        end
        for (url, urlpath, fspath, fs_segs) in data
            @test URI(url).path == urlpath
            @test splitfilepath(urlpath) == fs_segs
            @test Base.Filesystem.joinpath(fs_segs...) == fspath

            @test splitfilepath(url) == fs_segs
        end
        @test_throws ArgumentError splitfilepath(URI("http://foo.com"))
    end

    @testset "Parse" begin
        @test parse(URI, "hdfs://user:password@hdfshost:9000/root/folder/file.csv") == URI(host="hdfshost", path="/root/folder/file.csv", scheme="hdfs", port=9000, userinfo="user:password")
        @test parse(URI, "ssh://testuser@test.com") == URI(scheme = "ssh",  host="test.com", userinfo="testuser")
        @test parse(URI, "http://google.com:80/some/path") == URI(scheme="http", host="google.com", path="/some/path")

        @test parse(URI, "https://user:password@httphost:9000/path1/path2;paramstring?q=a&p=r#frag").userinfo == "user:password"

        @test false == isvalid(parse(URI, "file:///path/to/file/with?should=work#fine"))
        @test true == isvalid(parse(URI, "file:///path/to/file/with%3fshould%3dwork%23fine"))
        # Queries in WebSocket (RFC 6455) and mailto (RFC 6068) URIs; schemes are
        # case-insensitive (RFC 3986 section 3.1).
        @test isvalid(URI("wss://example.com/chat?token=abc"))
        @test isvalid(URI("ws://example.com/?x=1"))
        @test !isvalid(URI("wss://example.com/chat#frag"))
        @test isvalid(URI("mailto:a@example.com?subject=hi"))
        @test isvalid(URI("HTTPS://example.com/?q=1#f"))
        @test !isvalid(URI("FILE:///path/to/file/with?should=work#fine"))

        @test parse(URI, "s3://bucket/key") == URI(host="bucket", path="/key", scheme="s3")

        @test sprint(show, parse(URI, "http://google.com")) == "URI(\"http://google.com\")"
        # `show` prints a string literal that evaluates back to the same URI
        graph = URI("https://graph.example/users?\$select=id&q=\"a\\b\"")
        @test sprint(show, graph) == "URI(\"https://graph.example/users?\\\$select=id&q=\\\"a\\\\b\\\"\")"
        @test eval(Meta.parse(sprint(show, graph))) == graph
        # `print` and interpolation still write the URI itself
        @test "$graph" == sprint(print, graph) == "https://graph.example/users?\$select=id&q=\"a\\b\""

        @test tryparse(URI, "http://google.com") == URI("http://google.com")
        @test tryparse(URI, "../relative/path") == URI("../relative/path")
        @test tryparse(URI, "http://example.com/\rheader") === nothing

        # Other string types are parsed through a `String` copy.
        @test URI(Test.GenericString("http://example.com/a?b")) == URI("http://example.com/a?b")
        @test_throws URIs.ParseError URIs.parse_uri_reference(Test.GenericString("http://🍕.com"); strict=true)
    end

    @testset "Equality and hashing" begin
        parsed = URI("http://example.com/x")
        for other in (URI(; scheme="http", host="example.com", path="/x"), URI("http://example.com:80/x"))
            @test isequal(parsed, other)
            @test hash(parsed) == hash(other)
        end
        @test URI(; scheme="http", host="example.com", path="/x") in Set([parsed])
        @test Dict(parsed => 1)[URI("http://example.com:80/x")] == 1
    end

    @testset "Characters" begin
        @test escapeuri(Char(1)) == "%01"
        @test escapeuri('a') == "%61"
        @test escapeuri('α') == escapeuri("α") == "%CE%B1"

        @test escapeuri(Dict("key1"=>"value1", "key2"=>["value2", "value3"])) == "key2=value2&key2=value3&key1=value1"

        @test escapeuri("abcdef αβ 1234-=~!@#\$()_+{}|[]a;") == "abcdef%20%CE%B1%CE%B2%201234-%3D%7E%21%40%23%24%28%29_%2B%7B%7D%7C%5B%5Da%3B"
        @test unescapeuri(escapeuri("abcdef 1234-=~!@#\$()_+{}|[]a;")) == "abcdef 1234-=~!@#\$()_+{}|[]a;"
        @test unescapeuri(escapeuri("👽")) == "👽"
        @test unescapeuri("α%20β%CE%B3") == "α βγ"
        @test unescapeuri(SubString("prefixα%20β%CE%B3", 7)) == "α βγ"
        @test unescapeuri("%00a%25%32%30%ff") == "\0a%20\xff"
        @test unescapeuri("\xff%2f\xfe%00") == "\xff/\xfe\0"
        plain = SubString("prefixαβ", 7)
        @test unescapeuri(plain) === plain
        @test unescapeuri(SubString("x%41%42y", 2, 7)) == "AB"
        @test_throws ArgumentError unescapeuri(SubString("x%41y", 2, 3))
        @test queryparampairs("a%2Bb=c+d%26e%3Df&%61=%2520") == ["a+b" => "c d&e=f", "a" => "%20"]
        # Other string types, such as the InlineStrings that CSV.jl returns
        @test unescapeuri(Test.GenericString("α%20β%CE%B3")) == "α βγ"
        @test unescapeuri(Test.GenericString("α β")) == "α β"
        @test_throws ArgumentError unescapeuri(Test.GenericString("50%"))
        for byte in UInt8(0):UInt8(255)
            digits = string(byte; base=16, pad=2)
            @test codeunits(unescapeuri("%" * digits)) == [byte]
            @test codeunits(unescapeuri("%" * uppercase(digits))) == [byte]
        end
        @test_throws ArgumentError unescapeuri("%")
        @test_throws ArgumentError unescapeuri("%a")
        @test_throws ArgumentError unescapeuri("50%")
        @test_throws ArgumentError queryparams("q=50%")
        @test_throws ArgumentError unescapeuri("%gg")
        @test_throws ArgumentError unescapeuri("%20prefix%%%%%%")
        err = try
            unescapeuri("α%é1end")
        catch e
            e
        end
        @test err isa ArgumentError
        @test err.msg == "invalid percent escape: \"%é1\""
        # Only two hex digits: whitespace was skipped ("% A" gave "\n"), and
        # bytes that are not UTF-8 threw InvalidCharError.
        for bad in ("% A", "%+A", "%\r3", "%-0", "%\xff\xfe", "%\xf0\x80\x9f\x98a", "%é1", "%1é")
            @test_throws ArgumentError unescapeuri(bad)
        end

        @test escapeuri("a~b/c", c -> c == '~' || URIs.issafe(c)) == "a~b%2Fc"
        @test URIs.isunreserved('~')
        @test !URIs.issafe('~')
        @test all(URIs.isunreserved, "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        @test !any(URIs.isunreserved, " /:?#[]@!\$&'()*+,;=%é")
        unreserved_plain = "AZaz09-._~"
        @test escapeuri(unreserved_plain, URIs.isunreserved) === unreserved_plain
        @test escapeuri("a~b/c 1", URIs.isunreserved) == "a~b%2Fc%201"
        @test escapeuri("k", String[]) === URIs.absent
        @test escapeuri("k", ["a b", "c~d"]) == "k=a%20b&k=c%7Ed"
        @test escapeuri("tag", [["x y", "z"], ["~"]]) == "tag=x%20y&tag=z&tag=%7E"
        @test escapeuri((:key => i for i in 1:2)) == "key=1&key=2"
        @test escapeuri(Pair{String,String}[]) === URIs.absent
        @test escapeuri(["a" => "1 2", "b" => "c/d"]) == "a=1%202&b=c%2Fd"
        # `safe` judges whole characters, so a kept non-ASCII character is unchanged
        @test escapeuri("αβ", c -> true) == escapeuri("αβ", isvalid) == "αβ"
        @test escapeuri("café/x", c -> c != '/') == "café%2Fx"
        @test escapeuri(SubString("_café", 2), c -> c != 'é') == "caf%C3%A9"
        # bytes that are not UTF-8 are always escaped
        @test escapeuri("a\xffé\xc3", c -> true) == "a%FFé%C3"

        @test escapeuri([("foo", "bar"), (1, 2)]) == "foo=bar&1=2"
        @test escapeuri(Dict(["foo" => "bar", 1 => 2])) in ("1=2&foo=bar", "foo=bar&1=2")
        @test escapeuri(["foo" => "bar", 1 => 2]) == "foo=bar&1=2"
    end

    @testset "Query Params" begin
        @test queryparams(URI("http://example.com"))::Dict{String,String} == Dict()
        @test queryparams(URI("https://httphost/path1/path2;paramstring?q=a&p=r#frag")) == Dict("q"=>"a","p"=>"r")
        @test queryparams(URI("https://foo.net/?q=a&malformed")) == Dict("q"=>"a","malformed"=>"")
        @test queryparams("token=a=b") == Dict("token" => "a=b")
        @test queryparampairs(URI("http://example.com"))::Vector{Pair{String, String}} == Vector()
        @test queryparampairs(URI("http://example.com?a=b&a=c&a=d")) == ["a" => "b", "a" => "c", "a" => "d"]
        @test queryparampairs("token=a=b") == ["token" => "a=b"]
        for q in ("", "&&", SubString("path?&&", 6))
            @test isempty(queryparams(q))
            @test isempty(queryparampairs(q))
        end
        q = SubString("path?&a=☺&&b=&flag&=v&a=b=c&", 6)
        @test queryparams(q) == Dict("a" => "b=c", "b" => "", "flag" => "", "" => "v")
        @test queryparampairs(q) == ["a" => "☺", "b" => "", "flag" => "", "" => "v", "a" => "b=c"]
        @test_throws ArgumentError queryparampairs("a=b&&bad=%GG&")
        @test queryparams(Test.GenericString("a=1&&b=2")) == Dict("a" => "1", "b" => "2")
        @test queryparampairs(SubString("é?a=1&b=☺", 4)) == ["a" => "1", "b" => "☺"]
        function scan_bytes(s, acc::Vector{Int})
            acc[1] = 0
            URIs._eachqueryentry(s) do entry
                acc[1] += ncodeunits(entry)
            end
            return acc[1]
        end
        scan_alloc(s, acc) = @allocated scan_bytes(s, acc)
        query_alloc(f::F, x) where {F} = @allocated f(x)
        uri = URI("https://example.com/?a=1&b=2&c=3&d=4&e=5&a=6")
        qstr = String(uri.query)
        acc = [0]
        for (s, expected_bytes) in (("", 0), ("&&", 0), (qstr, 18), (uri.query, 18))
            @test scan_bytes(s, acc) == expected_bytes
            @test scan_alloc(s, acc) == 0
        end
        for f in (queryparams, queryparampairs)
            query_alloc(f, uri)
            query_alloc(f, qstr)
            @test query_alloc(f, uri) == query_alloc(f, qstr)
        end
    end

    @testset "Parse Errors" begin
        # Non-ASCII characters
        @test_throws URIs.ParseError URIs.parse_uri("http://🍕.com", strict=true)
        # Unexpected start of URL
        @test_throws URIs.ParseError URIs.parse_uri(".google.com", strict=true)
        # Unexpected character after scheme
        @test_throws URIs.ParseError URIs.parse_uri("ht!tp://google.com", strict=true)
        # A scheme is ASCII letters, digits, '+', '-' and '.' (RFC 3986 section 3.1)
        @test_throws URIs.ParseError URIs.parse_uri("ht,tp://google.com", strict=true)
        @test_throws URIs.ParseError URIs.parse_uri("é://google.com", strict=true)
        @test URIs.parse_uri("svn+ssh.v-2://google.com", strict=true).scheme == "svn+ssh.v-2"
    end

    @testset "Forbidden ASCII Characters" begin
        bad = [
            "http://localhost:1337/ HTTP/1.1\r\nFoo: bar\r\nbaz:",
            "http://example.com/\rpath",
            "http://example.com/\n",
            "http://example.com/a path",
            "http://exam\tple.com/",
            "http://example.com/a\fpath",
            "http://example.com/a\x7fpath",
        ]
        for b in bad
            @test_throws URIs.ParseError parse(URI, b)
        end
        @test_throws ArgumentError URI(; scheme="http", host="example.com\n")
        @test_throws ArgumentError URI(; scheme="http", host="example.com", path="/a\rb")
        @test_throws ArgumentError URI(; scheme="http", host="example.com", path="/a b")
    end

    @testset "Invalid Authorities" begin
        @test_throws URIs.ParseError URI("http://foo@127.0.0.1 @test.com:8080/test")
        @test_throws URIs.ParseError URI("http://a:b@@hostname:443/")
        @test_throws URIs.ParseError URI("http://a%GG@hostname/")
        @test_throws URIs.ParseError URI("//foo.com:bar")
        @test_throws URIs.ParseError URI("http://example.com:80a/")
        @test_throws URIs.ParseError URI("http://example.com:\u0661/")
        for host in ("foo\\bar", "foo|bar", "foo{bar}", "foo]bar", "foo%GGbar")
            @test_throws URIs.ParseError URI("http://$host/")
        end
        # Brackets around a non-IPv6 host, or text after an IP literal, are not a host
        # followed by a path.
        for url in ("http://[localhost]/", "http://[169.254.169.254]/", "http://[a]:80/",
                    "http://[::1]evil.com/", "http://[::1].evil.com/", "http://foo[bar]/", "//[x]y")
            @test_throws URIs.ParseError URI(url)
            @test tryparse(URI, url) === nothing
        end
        @test URI("http://[::1]").path == ""
        @test URI("http://[::1]?q").query == "q"
        @test URI("http://[::1]:80/x").path == "/x"
        # Error messages leave out user names and passwords, also when a raw '@', '/' or '^'
        # in the password splits the authority elsewhere.
        for parse_bad in (() -> URI("http://user:s3cr3t^@host/"), () -> URI("http://user:s3cr3t@x@host/"),
                          () -> URI("http://user:s3cr3t@host:8x/"), () -> URI("http://user:s3cr3t@[localhost]/"),
                          () -> URI("http://user:s3cr3t/x@host/"),
                          () -> URIs.parse_uri("//user:s3cr3t@host/"),
                          () -> URI(; scheme="http", userinfo="user:s3cr3t^", host="host"),
                          () -> URIs.splitfilepath(URI("http://user:s3cr3t@host/")))
            err = try parse_bad() catch e; e end
            @test err isa Exception && !occursin("s3cr3t", sprint(showerror, err))
        end
        @test URI("http://a%40b@foo%41.com/").userinfo == "a%40b"
        @test URI("http://a%40b@foo%41.com/").host == "foo%41.com"
        @test URI("http://[fe80::a%25eth0]/").host == "fe80::a%25eth0"
        # An IP literal is an IPv6 address (with an optional zone ID) or IPvFuture.
        for host in ("::", "::1", "1::", "1:2:3:4:5:6:7:8", "1::8", "::ffff:192.0.2.1",
                     "1:2:3:4:5:6:192.0.2.1", "FE80::A%25en0", "v1.a:b")
            @test URI("http://[$host]:8/").host == host
        end
        for host in ("0::0::0", ":", ":1", "1:", "1:2:3:4:5:6:7:8:9", "1::2:3:4:5:6:7:8", "12345::",
                     "::1.2.3", "::1.2.3.4x", "::256.0.0.1", "::01.2.3.4", "1.2.3.4::", "::%31",
                     "example.com:8080", "fe80::1%25", "g::1")
            @test_throws URIs.ParseError URI("http://[$host]/")
            @test_throws ArgumentError URI(; scheme="http", host)
        end
        @test URI("http://🍕.com/").host == "🍕.com" # Unicode policy is tracked by #41.
        @test URI("//foo.com:").port == ""
        @test_throws ArgumentError URI(; scheme="http", userinfo="a@b", host="foo.com")
        @test_throws ArgumentError URI(; scheme="http", userinfo="a%GG", host="foo.com")
        @test_throws ArgumentError URI(; scheme="http", host="foo@bar")
        @test_throws ArgumentError URI(; scheme="http", host="foo%GGbar")
        @test_throws ArgumentError URI(; scheme="http", host="foo.com", port="bar")
        @test URI(; scheme="http", host="foo.com", port="") == URI("http://foo.com:")
    end

    @testset "parse(URI, str) - $u" for u in urltests
        if u.isconnect
            if u.shouldthrow
                @test_throws URIs.ParseError parse_connect_target(u.url)
            else
                h, p = parse_connect_target(u.url)
                @test h == u.expecteduri.host
                @test p == u.expecteduri.port
            end
        elseif u.shouldthrow
            @test_throws URIs.ParseError URIs.parse_uri_reference(u.url, strict=true)
        else
            url = parse(URI, u.url)
            @test u.expecteduri == url
        end
    end

    @testset "Issue Specific" begin
        #  Issue #27
        @test escapeuri("t est\n") == "t%20est%0A"

        # Issue 323
        @test string(URI(scheme="http", host="example.com")) == "http://example.com"

        # Issue 475
        @test queryparams(URI("http://www.example.com/path/foo+bar/path?query+name=query+value")) ==
            Dict("query name" => "query value")
        @test queryparams(escapeuri(Dict("a+b" => "c d+e"))) == Dict("a+b" => "c d+e")

        # Issue 540
        @test escapeuri((a=1, b=2)) == "a=1&b=2"
    end

    @testset "Normalize URI paths" begin
        # Examples given in https://tools.ietf.org/html/rfc3986#section-5.2.4
        @test URIs.normpath("/a/b/c/./../../g") == "/a/g"
        @test URIs.normpath("mid/content=5/../6") == "mid/6"

        checknp = (x, y)->(@test URIs.normpath(URI(x)) == URI(y))

        # "Abnormal" examples in https://tools.ietf.org/html/rfc3986#section-5.4.2
        checknp("http://a/b/c/d/../../../g", "http://a/g")
        checknp("http://a/b/c/d/../../../../g", "http://a/g")
        checknp("http://a/b/c/g.", "http://a/b/c/g.")
        checknp("http://a/b/c/g..", "http://a/b/c/g..")

        # "Normal" examples
        checknp("http://a", "http://a")
        checknp("http://a/b/c/.", "http://a/b/c/")
        checknp("http://a/b/c/./", "http://a/b/c/")
        checknp("http://a/b/c/..", "http://a/b/")
        checknp("http://a/b/c/../", "http://a/b/")
        checknp("http://a/b/c/../g", "http://a/b/g")
        checknp("http://a/b/c/../..", "http://a/")
        checknp("http://a/b/c/../../", "http://a/")
        checknp("http://a/b/c/../../g", "http://a/g")
    end

    @testset "joinpath" begin
        @test joinpath(URIs.URI("http://a.b.c/d/e/f"), "a/b", "c") == URI("http://a.b.c/d/e/f/a/b/c")
        @test joinpath(URIs.URI("http://a.b.c/d/../f"), "a/b", "c") == URI("http://a.b.c/f/a/b/c")
        @test joinpath(URIs.URI("http://a.b.c/d/f"), "/b", "c") == URI("http://a.b.c/b/c")
        @test joinpath(URIs.URI("http://a.b.c/"), "b", "c") == URI("http://a.b.c/b/c")
        @test joinpath(URIs.URI("http://a.b.c"), "b", "c") == URI("http://a.b.c/b/c")
        @test joinpath(URIs.URI("http://a.b.c"), "/b/c/") == URI("http://a.b.c/b/c/")
        @test joinpath(URIs.URI("http://a.b.c"), "/b/c") == URI("http://a.b.c/b/c")
        @test joinpath(URIs.URI("http://a.b.c"), "/b", "c") == URI("http://a.b.c/b/c")

        # absolute paths joined to URIs without an authority (host) component
        @test string(joinpath(URIs.URI("file:"), "/a/b/c")) == "file:/a/b/c"
        @test string(joinpath(URIs.URI("file://"), "/a/b/c")) == "file:///a/b/c"
        @test string(joinpath(URIs.URI(), "/a/b")) == "/a/b"
        # a path beginning with "//" cannot be represented without an authority
        # component (RFC 3986 Section 3.3)
        @test_throws ArgumentError joinpath(URIs.URI("file:"), "//server/share")
        @test_throws ArgumentError joinpath(URIs.URI(), "//server/share")
        # with an authority component (even an empty one), "//" paths are fine
        @test string(joinpath(URIs.URI("file://"), "//server/share")) == "file:////server/share"
        @test string(joinpath(URIs.URI("http://a.b.c"), "//b/c")) == "http://a.b.c//b/c"
        # results must round-trip through their string representation
        for u in (joinpath(URIs.URI("file:"), "/a/b/c"),
                  joinpath(URIs.URI("file://"), "/a/b/c"),
                  joinpath(URIs.URI(), "/a/b"),
                  joinpath(URIs.URI("file://"), "//server/share"),
                  joinpath(URIs.URI("http://a.b.c"), "//b/c"))
            @test URI(string(u)) == u
        end
    end

    @testset "resolvereference" begin
        # Reference: IETF RFC 3986: https://datatracker.ietf.org/doc/html/rfc3986
        # Tests for resolving URI references, as defined in Section 5.4

        # Perform some basic tests resolving absolute and relative references to a base URI
        uri = URI("http://example.org/foo/bar/")
        @test resolvereference(uri, "/baz") == URI("http://example.org/baz")
        @test resolvereference(uri, "baz/") == URI("http://example.org/foo/bar/baz/")
        @test resolvereference(uri, "../baz/") == URI("http://example.org/foo/baz/")

        # If the base URI's path doesn't end with a /, we handle relative URIs a little differently
        uri = URI("http://example.org/foo/bar")
        @test resolvereference(uri, "baz") == URI("http://example.org/foo/baz")
        @test resolvereference(uri, "../baz") == URI("http://example.org/baz")

        # If the second URI is absolute, or the first URI isn't, we should just return the
        # second URI.
        @test resolvereference("http://www.example.org", "http://example.com") == URI("http://example.com")
        @test resolvereference("http://example.org/foo", "http://example.org/bar") == URI("http://example.org/bar")
        @test resolvereference("/foo", "/bar/baz") == URI("/bar/baz")

        # "Normal examples" specified in Section 5.4.1
        base = URI("http://a/b/c/d;p?q")
        @test resolvereference(base, "g:h") == URI("g:h")
        @test resolvereference(base, "g") == URI("http://a/b/c/g")
        @test resolvereference(base, "./g") == URI("http://a/b/c/g")
        @test resolvereference(base, "g/") == URI("http://a/b/c/g/")
        @test resolvereference(base, "/g") == URI("http://a/g")
        @test resolvereference(base, "//g") == URI("http://g")
        @test resolvereference(base, "?y") == URI("http://a/b/c/d;p?y")
        @test resolvereference(base, "g?y") == URI("http://a/b/c/g?y")
        @test resolvereference(base, "#s") == URI("http://a/b/c/d;p?q#s")
        @test resolvereference(base, "g#s") == URI("http://a/b/c/g#s")
        @test resolvereference(base, "g?y#s") == URI("http://a/b/c/g?y#s")
        @test resolvereference(base, ";x") == URI("http://a/b/c/;x")
        @test resolvereference(base, "g;x") == URI("http://a/b/c/g;x")
        @test resolvereference(base, "g;x?y#s") == URI("http://a/b/c/g;x?y#s")
        @test resolvereference(base, "") == URI("http://a/b/c/d;p?q")
        @test resolvereference(base, ".") == URI("http://a/b/c/")
        @test resolvereference(base, "./") == URI("http://a/b/c/")
        @test resolvereference(base, "..") == URI("http://a/b/")
        @test resolvereference(base, "../") == URI("http://a/b/")
        @test resolvereference(base, "../g") == URI("http://a/b/g")
        @test resolvereference(base, "../..") == URI("http://a/")
        @test resolvereference(base, "../../") == URI("http://a/")
        @test resolvereference(base, "../../g") == URI("http://a/g")

        # "Abnormal examples" specified in Section 5.4.2
        @test resolvereference(base, "../../../g") == URI("http://a/g")
        @test resolvereference(base, "../../../../g") == URI("http://a/g")

        @test resolvereference(base, "/./g") == URI("http://a/g")
        @test resolvereference(base, "/../g") == URI("http://a/g")
        @test resolvereference(base, "g.") == URI("http://a/b/c/g.")
        @test resolvereference(base, ".g") == URI("http://a/b/c/.g")
        @test resolvereference(base, "g..") == URI("http://a/b/c/g..")
        @test resolvereference(base, "..g") == URI("http://a/b/c/..g")

        @test resolvereference(base, "./../g") == URI("http://a/b/g")
        @test resolvereference(base, "./g/.") == URI("http://a/b/c/g/")
        @test resolvereference(base, "g/./h") == URI("http://a/b/c/g/h")
        @test resolvereference(base, "g/../h") == URI("http://a/b/c/h")
        @test resolvereference(base, "g;x=1/./y") == URI("http://a/b/c/g;x=1/y")
        @test resolvereference(base, "g;x=1/../y") == URI("http://a/b/c/y")

        @test resolvereference(base, "g?y/./x") == URI("http://a/b/c/g?y/./x")
        @test resolvereference(base, "g?y/../x") == URI("http://a/b/c/g?y/../x")
        @test resolvereference(base, "g#s/./x") == URI("http://a/b/c/g#s/./x")
        @test resolvereference(base, "g#s/../x") == URI("http://a/b/c/g#s/../x")
        # A strict parser keeps a scheme that matches the base's.
        @test resolvereference(base, "http:g") == URI("http:g")

        # A reference with an authority replaces the whole base authority.
        base = URI("http://user:pw@a:8080/b/c/d;p?q")
        @test string(resolvereference(base, "//g")) == "http://g"
        @test string(resolvereference(base, "//u@g/x")) == "http://u@g/x"
        @test string(resolvereference(base, "/g")) == "http://user:pw@a:8080/g"
        @test string(resolvereference(base, "g")) == "http://user:pw@a:8080/b/c/g"

        # Components that are defined but empty still take part.
        @test string(resolvereference("http://a/b/c/d;p?q", "?")) == "http://a/b/c/d;p?"
        @test string(resolvereference("http://a/b/c/d;p?q", "//")) == "http://"
        @test string(resolvereference("file://", "g")) == "file:///g"
    end

    @testset "error testing tools" begin
        function foo(x, y)
            URIs.@require x > 10
            URIs.@ensure y > 10
        end

        @test_throws ArgumentError("foo() requires `x > 10`") foo(1, 11)
        @test_throws AssertionError("foo() failed to ensure `y > 10`\ny = 1\n10 = 10") foo(11, 1)
    end

    @testset "Serialization roundtrip" begin
        # https://github.com/JuliaWeb/URIs.jl/issues/75
        for uri in (
            URI(; path="some/relative/path.pdf", scheme="file"),
            URI("http://user:pass@example.com:8080/path?query=1#frag"),
            URI("file:some/relative/path.pdf"),
            URI(""),
            URI("relative/path"),
            URI("mailto:foo@example.com"),
            # Keyword-built values whose string form parses differently.
            URI(; path="foo:bar"),
            URI(; path="a?b"),
            URI(; path="a#b"),
            URI(; scheme="http", host="a", query="x#y"),
        )
            buf = IOBuffer()
            serialize(buf, (uri, 42))
            seekstart(buf)
            uri2, trailing = deserialize(buf)
            @test uri2 isa URI
            for f in fieldnames(URI)
                @test getfield(uri2, f) == getfield(uri, f)
                @test URIs.isabsent(getfield(uri2, f)) == URIs.isabsent(getfield(uri, f))
            end
            @test string(uri) == string(uri2)
            @test trailing == 42
        end
    end

    @testset "Serialization backwards compatibility" begin
        # Emulate the format written by URIs.jl <= 1.7.0, where the default
        # `Serialization` machinery wrote the eight struct fields in order.
        function serialize_legacy(s::Serialization.AbstractSerializer, uri::URI)
            Serialization.serialize_type(s, URI)
            for i in 1:nfields(uri)
                serialize(s, getfield(uri, i))
            end
        end

        for uri in (
            URI(; path="some/relative/path.pdf", scheme="file"),
            URI("http://user:pass@example.com:8080/path?query=1#frag"),
            URI("file:some/relative/path.pdf"),
            URI(""),
            URI("relative/path"),
            URI("mailto:foo@example.com"),
            # Present but empty components come back through the cached string.
            URI("http://example.com?"),
            URI("file:///x"),
        )
            buf = IOBuffer()
            s = Serializer(buf)
            serialize_legacy(s, uri)
            serialize(s, 42)
            seekstart(buf)
            d = Serializer(buf)
            uri2 = deserialize(d)
            @test uri2 isa URI
            @test uri == uri2
            @test string(uri) == string(uri2)
            @test string(URI(uri2; fragment="f")) == string(URI(uri; fragment="f"))
            # The stream stays aligned for whatever followed the URI.
            @test deserialize(d) == 42
        end

        # A cached string the current parser rejects falls back to the fields.
        old = URI("http://a/b c", "http", "", "a", "", "/b c", "", "")
        buf = IOBuffer()
        s = Serializer(buf)
        serialize_legacy(s, old)
        serialize(s, 42)
        seekstart(buf)
        d = Serializer(buf)
        uri2 = deserialize(d)
        @test string(uri2) == "http://a/b c"
        @test URIs.isabsent(uri2.query) && uri2.path == "/b c"
        @test deserialize(d) == 42

        # A stream written by a future, unknown format is reported as such.
        buf = IOBuffer()
        s = Serializer(buf)
        Serialization.serialize_type(s, URI)
        serialize(s, URIs.SERIALIZATION_VERSION + 1)
        seekstart(buf)
        @test_throws ErrorException deserialize(Serializer(buf))
    end

    @testset "download" begin
        f_base = download("https://httpbingo.julialang.org/get")
        f_uri = download(URI("https://httpbingo.julialang.org/get"))
        @test read(f_base, String) == read(f_uri, String)
    end
end
