import SwiftUI

enum JWTTool {
    static let tool = Tool(
        id: "jwt",
        name: "JWT 调试器",
        subtitle: "解码并校验 JWT 令牌，支持 HMAC 签名与过期检查",
        icon: "key.horizontal",
        category: .inspector,
        keywords: ["JWT", "Debugger", "JSON Web Token", "签名", "令牌"]
    ) {
        JWTView()
    }
}

struct JWTView: View {
    @State private var token = ""
    @State private var secret = ""

    private var trimmedToken: String { token.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func evaluate(at now: Date) -> (decoded: JWTDecoded?, error: String?) {
        guard !trimmedToken.isEmpty else { return (nil, nil) }
        do {
            return (try JWTLogic.decode(trimmedToken, now: now), nil)
        } catch {
            return (nil, error.localizedDescription)
        }
    }

    var body: some View {
        // 每分钟重算一次，过期与否随时间更新。
        TimelineView(.everyMinute) { context in
            content(now: context.date)
        }
    }

    private func content(now: Date) -> some View {
        let result = evaluate(at: now)
        return VStack(alignment: .leading, spacing: Theme.Spacing.regular) {
            LineInput("HMAC 密钥", text: $secret, placeholder: "可选，填入后校验 HS256 / HS384 / HS512 签名", isPrimary: false)
            ToolSplit {
                CodeInput("JWT", text: $token, placeholder: "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...")
                VStack(spacing: Theme.Spacing.regular) {
                    claimsPanel(result.decoded, error: result.error, now: now)
                    if let decoded = result.decoded {
                        CodeOutput("Header", text: decoded.headerJSON, minHeight: 100, isPrimary: false)
                        CodeOutput("Payload", text: decoded.payloadJSON, minHeight: 150)
                    }
                }
            }
        }
    }

    private func claimsPanel(_ decoded: JWTDecoded?, error: String?, now: Date) -> some View {
        Panel("声明与签名") {
            VStack(spacing: 0) {
                if let error {
                    ErrorBanner(message: error).padding(Theme.Spacing.small)
                } else if let decoded {
                    ResultRows(items: items(of: decoded), labelWidth: 120)
                } else {
                    EmptyHint("粘贴 JWT 后显示算法、有效期与签名状态", systemImage: "key.horizontal").frame(minHeight: 120)
                }
            }
        } accessory: {
            if let decoded {
                verificationBadge(now: now)
                expiryBadge(decoded.claims)
            }
        }
    }

    private func items(of decoded: JWTDecoded) -> [ResultItem] {
        [
            ResultItem("算法 alg", decoded.algorithm ?? ""),
            ResultItem("类型 typ", decoded.type ?? ""),
            ResultItem("签发时间 iat", decoded.claims.iatISO8601 ?? ""),
            ResultItem("生效时间 nbf", decoded.claims.nbfISO8601 ?? ""),
            ResultItem("过期时间 exp", decoded.claims.expISO8601 ?? ""),
            ResultItem("签名", decoded.signature),
        ]
    }

    @ViewBuilder
    private func expiryBadge(_ claims: JWTClaims) -> some View {
        if claims.isExpired {
            StatusBadge(text: "已过期", systemImage: "clock.badge.xmark", color: .red)
        } else if claims.isNotYetValid {
            StatusBadge(text: "尚未生效", systemImage: "clock", color: .orange)
        } else if claims.exp != nil {
            StatusBadge(text: "未过期", systemImage: "clock.badge.checkmark", color: .green)
        }
    }

    @ViewBuilder
    private func verificationBadge(now: Date) -> some View {
        if let status = (try? JWTLogic.verifyHMAC(trimmedToken, secret: secret, now: now))?.status(secret: secret) {
            switch status {
            case .needsSecret: StatusBadge(text: status.message, systemImage: "key", color: .gray)
            case .valid: StatusBadge(text: status.message, systemImage: "checkmark.seal.fill", color: .green)
            case .problem: StatusBadge(text: status.message, systemImage: "exclamationmark.triangle.fill", color: .orange)
            }
        }
    }
}
