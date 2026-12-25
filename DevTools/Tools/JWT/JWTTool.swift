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
    @State private var token: String = ""
    @State private var secret: String = ""
    @State private var now: Date = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ToolSectionTitle("JWT Token")
            MonospaceTextEditor(
                placeholder: "粘贴 JWT，例如 eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...",
                text: $token,
                minHeight: 110
            )
            HStack(spacing: 8) {
                PasteButton(text: $token)
                Button("Clear") { token = "" }
                Button("Refresh current time") { now = Date() }
                Spacer()
                CopyButton(text: token, title: "Copy token")
            }

            ToolSectionTitle("HMAC Secret")
            TextField("输入 HMAC 密钥（HS256 / HS384 / HS512）", text: $secret)
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))

            if let message = errorMessage {
                ErrorBanner(message: message)
            }

            if let decoded = decodedToken {
                decodedSections(decoded)
            }
        }
    }

    // MARK: - 计算结果

    private var trimmedToken: String {
        token.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var decodeResult: Result<JWTDecoded, JWTError>? {
        guard !trimmedToken.isEmpty else { return nil }
        do {
            return .success(try JWTLogic.decode(trimmedToken, now: now))
        } catch let error as JWTError {
            return .failure(error)
        } catch {
            return .failure(.malformedToken(error.localizedDescription))
        }
    }

    private var decodedToken: JWTDecoded? {
        if case .success(let value)? = decodeResult { return value }
        return nil
    }

    private var errorMessage: String? {
        if case .failure(let error)? = decodeResult {
            return error.errorDescription ?? "JWT 解析失败"
        }
        return nil
    }

    private var verification: JWTVerificationResult? {
        guard decodedToken != nil else { return nil }
        return try? JWTLogic.verifyHMAC(trimmedToken, secret: secret, now: now)
    }

    // MARK: - 输出区

    @ViewBuilder
    private func decodedSections(_ decoded: JWTDecoded) -> some View {
        ToolSectionTitle("Claims")
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
            row("Algorithm (alg)", decoded.algorithm ?? "(missing)")
            row("Type (typ)", decoded.type ?? "(missing)")
            row(
                "Expires (exp)",
                claimText(decoded.claims.expISO8601, state: decoded.claims.isExpired ? "已过期" : "有效", hasValue: decoded.claims.exp != nil)
            )
            row("Issued At (iat)", decoded.claims.iatISO8601 ?? "(none)")
            row(
                "Not Before (nbf)",
                claimText(decoded.claims.nbfISO8601, state: decoded.claims.isNotYetValid ? "尚未生效" : "已生效", hasValue: decoded.claims.nbf != nil)
            )
            GridRow(alignment: .firstTextBaseline) {
                Text("Verification")
                    .foregroundStyle(.secondary)
                    .gridColumnAlignment(.trailing)
                verificationRow
            }
        }
        .textSelection(.enabled)

        HStack {
            ToolSectionTitle("Header")
            Spacer()
            CopyButton(text: decoded.headerJSON, title: "Copy")
        }
        OutputBox(text: decoded.headerJSON, minHeight: 90)

        HStack {
            ToolSectionTitle("Payload")
            Spacer()
            CopyButton(text: decoded.payloadJSON, title: "Copy")
        }
        OutputBox(text: decoded.payloadJSON, minHeight: 110)

        HStack {
            ToolSectionTitle("Signature (Base64URL)")
            Spacer()
            CopyButton(text: decoded.signature, title: "Copy")
        }
        OutputBox(text: decoded.signature, minHeight: 40, placeholder: "(empty)")
    }

    @ViewBuilder
    private var verificationRow: some View {
        if let result = verification {
            let needsSecret = secret.isEmpty && (result.algorithm?.uppercased().hasPrefix("HS") ?? false)
            let effectiveValid = result.isValid
                && !result.decoded.claims.isExpired
                && !result.decoded.claims.isNotYetValid
            let message = needsSecret ? "输入 HMAC 密钥以校验签名" : result.message
            let color: Color = needsSecret ? .gray : (effectiveValid ? .green : .orange)
            let icon = needsSecret
                ? "key"
                : (effectiveValid ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .foregroundStyle(color)
                Text(message)
                    .foregroundStyle(color)
                Spacer()
            }
        } else {
            Text("(none)")
                .font(.system(.body, design: .monospaced))
        }
    }

    private func claimText(_ iso: String?, state: String, hasValue: Bool) -> String {
        guard hasValue, let iso else { return "(none)" }
        return "\(iso)  (\(state))"
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(label)
                .foregroundStyle(.secondary)
                .gridColumnAlignment(.trailing)
            Text(value)
                .font(.system(.body, design: .monospaced))
        }
    }
}
