import Foundation

/// HTML 实体编码选项。
struct HTMLEncodeOptions: Equatable {
    /// 是否把非 ASCII 字符也编码为实体；false 时非 ASCII 字符原样保留。
    var encodeNonASCII: Bool = false
    /// 对存在命名实体的字符使用命名实体（如 `&copy;`）；false 时统一使用数字实体。
    var useNamedReferences: Bool = true
    /// 数字实体使用十进制（`&#20013;`）；false 使用十六进制（`&#x4E2D;`）。
    var useDecimalFormat: Bool = false

    static let `default` = HTMLEncodeOptions()
}

/// 纯函数：HTML 实体编解码。
///
/// 编码：`& < > "` 以及单引号 `'`（统一输出 `&#39;`）总是被转义；非 ASCII 字符按选项编码。
/// 解码：支持 HTML4 命名实体（252 个 + `&apos;`）与十进制 / 十六进制数字实体；
/// 未知实体或格式不完整的实体原样保留。
enum HTMLEncodeLogic {

    // MARK: - 实体表

    /// HTML4 命名实体表（name=十进制标量值），外加 HTML5 的 apos=39。
    private static let entityTable: String = [
        "AElig=198;Aacute=193;Acirc=194;Agrave=192;Alpha=913;Aring=197;Atilde=195;Auml=196;Beta=914;",
        "Ccedil=199;Chi=935;Dagger=8225;Delta=916;ETH=208;Eacute=201;Ecirc=202;Egrave=200;Epsilon=917;Eta=919;",
        "Euml=203;Gamma=915;Iacute=205;Icirc=206;Igrave=204;Iota=921;Iuml=207;Kappa=922;Lambda=923;Mu=924;",
        "Ntilde=209;Nu=925;OElig=338;Oacute=211;Ocirc=212;Ograve=210;Omega=937;Omicron=927;Oslash=216;",
        "Otilde=213;Ouml=214;Phi=934;Pi=928;Prime=8243;Psi=936;Rho=929;Scaron=352;Sigma=931;THORN=222;Tau=932;",
        "Theta=920;Uacute=218;Ucirc=219;Ugrave=217;Upsilon=933;Uuml=220;Xi=926;Yacute=221;Yuml=376;Zeta=918;",
        "aacute=225;acirc=226;acute=180;aelig=230;agrave=224;alefsym=8501;alpha=945;amp=38;and=8743;ang=8736;",
        "apos=39;aring=229;asymp=8776;atilde=227;auml=228;bdquo=8222;beta=946;brvbar=166;bull=8226;cap=8745;",
        "ccedil=231;cedil=184;cent=162;chi=967;circ=710;clubs=9827;cong=8773;copy=169;crarr=8629;cup=8746;",
        "curren=164;dArr=8659;dagger=8224;darr=8595;deg=176;delta=948;diams=9830;divide=247;eacute=233;",
        "ecirc=234;egrave=232;empty=8709;emsp=8195;ensp=8194;epsilon=949;equiv=8801;eta=951;eth=240;euml=235;",
        "euro=8364;exist=8707;fnof=402;forall=8704;frac12=189;frac14=188;frac34=190;frasl=8260;gamma=947;",
        "ge=8805;gt=62;hArr=8660;harr=8596;hearts=9829;hellip=8230;iacute=237;icirc=238;iexcl=161;igrave=236;",
        "image=8465;infin=8734;int=8747;iota=953;iquest=191;isin=8712;iuml=239;kappa=954;lArr=8656;lambda=955;",
        "lang=9001;laquo=171;larr=8592;lceil=8968;ldquo=8220;le=8804;lfloor=8970;lowast=8727;loz=9674;",
        "lrm=8206;lsaquo=8249;lsquo=8216;lt=60;macr=175;mdash=8212;micro=181;middot=183;minus=8722;mu=956;",
        "nabla=8711;nbsp=160;ndash=8211;ne=8800;ni=8715;not=172;notin=8713;nsub=8836;ntilde=241;nu=957;",
        "oacute=243;ocirc=244;oelig=339;ograve=242;oline=8254;omega=969;omicron=959;oplus=8853;or=8744;",
        "ordf=170;ordm=186;oslash=248;otilde=245;otimes=8855;ouml=246;para=182;part=8706;permil=8240;",
        "perp=8869;phi=966;pi=960;piv=982;plusmn=177;pound=163;prime=8242;prod=8719;prop=8733;psi=968;quot=34;",
        "rArr=8658;radic=8730;rang=9002;raquo=187;rarr=8594;rceil=8969;rdquo=8221;real=8476;reg=174;",
        "rfloor=8971;rho=961;rlm=8207;rsaquo=8250;rsquo=8217;sbquo=8218;scaron=353;sdot=8901;sect=167;shy=173;",
        "sigma=963;sigmaf=962;sim=8764;spades=9824;sub=8834;sube=8838;sum=8721;sup=8835;sup1=185;sup2=178;",
        "sup3=179;supe=8839;szlig=223;tau=964;there4=8756;theta=952;thetasym=977;thinsp=8201;thorn=254;",
        "tilde=732;times=215;trade=8482;uArr=8657;uacute=250;uarr=8593;ucirc=251;ugrave=249;uml=168;upsih=978;",
        "upsilon=965;uuml=252;weierp=8472;xi=958;yacute=253;yen=165;yuml=255;zeta=950;zwj=8205;zwnj=8204",
    ].joined()

    private static let nameToScalar: [String: UInt32] = {
        var map: [String: UInt32] = [:]
        for pair in entityTable.split(separator: ";") {
            let parts = pair.split(separator: "=")
            guard parts.count == 2, let code = UInt32(parts[1]) else { continue }
            map[String(parts[0])] = code
        }
        return map
    }()

    /// 编码用反向表：标量值 → 规范实体名（表中先出现者优先）。
    private static let scalarToName: [UInt32: String] = {
        var map: [UInt32: String] = [:]
        for pair in entityTable.split(separator: ";") {
            let parts = pair.split(separator: "=")
            guard parts.count == 2, let code = UInt32(parts[1]) else { continue }
            let name = String(parts[0])
            if map[code] == nil {
                map[code] = name
            }
        }
        return map
    }()

    /// 公开的命名实体表：实体名（不含 & 和 ;）→ 对应字符串。
    static let namedEntities: [String: String] = {
        var map: [String: String] = [:]
        for (name, code) in nameToScalar {
            if let scalar = Unicode.Scalar(code) {
                map[name] = String(Character(scalar))
            }
        }
        return map
    }()

    // MARK: - 编码

    static func encode(_ text: String, options: HTMLEncodeOptions = HTMLEncodeOptions()) -> String {
        var output = ""
        output.reserveCapacity(text.utf8.count)
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&":
                output += options.useNamedReferences ? "&amp;" : numericEntity(38, options: options)
            case "<":
                output += options.useNamedReferences ? "&lt;" : numericEntity(60, options: options)
            case ">":
                output += options.useNamedReferences ? "&gt;" : numericEntity(62, options: options)
            case "\"":
                output += options.useNamedReferences ? "&quot;" : numericEntity(34, options: options)
            case "'":
                // 单引号统一用 &#39;（老浏览器兼容性更好）
                output += "&#39;"
            default:
                if options.encodeNonASCII && scalar.value > 0x7F {
                    output += encodeNonASCIIScalar(scalar.value, options: options)
                } else {
                    output.unicodeScalars.append(scalar)
                }
            }
        }
        return output
    }

    private static func encodeNonASCIIScalar(_ value: UInt32, options: HTMLEncodeOptions) -> String {
        if options.useNamedReferences, let name = scalarToName[value] {
            return "&\(name);"
        }
        return numericEntity(value, options: options)
    }

    private static func numericEntity(_ value: UInt32, options: HTMLEncodeOptions) -> String {
        if options.useDecimalFormat {
            return "&#\(value);"
        }
        return "&#x\(String(value, radix: 16, uppercase: true));"
    }

    // MARK: - 解码

    static func decode(_ text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        var output = ""
        output.reserveCapacity(text.utf8.count)
        var index = 0

        while index < scalars.count {
            if scalars[index] == "&",
               let (decoded, consumed) = decodeEntity(in: scalars, from: index) {
                output.unicodeScalars.append(decoded)
                index += consumed
            } else {
                output.unicodeScalars.append(scalars[index])
                index += 1
            }
        }
        return output
    }

    /// 尝试从 `start` 处的 `&` 开始解码一个实体；失败返回 nil（调用方原样保留 `&`）。
    private static func decodeEntity(in scalars: [Unicode.Scalar], from start: Int) -> (Unicode.Scalar, Int)? {
        let maxBodyLength = 32
        let limit = min(scalars.count, start + 2 + maxBodyLength)
        var end = start + 1
        while end < limit && scalars[end] != ";" {
            end += 1
        }
        guard end < limit, scalars[end] == ";" else { return nil }

        var body = ""
        for scalar in scalars[(start + 1)..<end] {
            body.unicodeScalars.append(scalar)
        }
        guard !body.isEmpty else { return nil }

        let consumed = end - start + 1

        if body.hasPrefix("#") {
            let digits = body.dropFirst()
            let value: UInt32?
            if digits.hasPrefix("x") || digits.hasPrefix("X") {
                value = unsignedValue(digits.dropFirst(), radix: 16)
            } else {
                value = unsignedValue(digits, radix: 10)
            }
            guard let value, let scalar = Unicode.Scalar(value) else { return nil }
            return (scalar, consumed)
        }

        if let code = nameToScalar[body], let scalar = Unicode.Scalar(code) {
            return (scalar, consumed)
        }
        return nil
    }

    /// `UInt32(_:radix:)` 会接受正负号，而数字实体只能由数字组成。
    private static func unsignedValue(_ text: Substring, radix: Int) -> UInt32? {
        guard text.first != "+", text.first != "-" else { return nil }
        return UInt32(text, radix: radix)
    }
}
