import SwiftUI

enum CertDecoderTool {
    static let tool = Tool(
        id: "certdecoder",
        name: "证书解码 (X.509)",
        subtitle: "解析 PEM 证书为可读文本",
        icon: "checkmark.seal",
        category: .encoder,
        keywords: ["Certificate", "X.509", "PEM", "证书"]
    ) {
        CertDecoderView()
    }
}

struct CertDecoderView: View {
    @State private var input: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ToolSectionTitle("Certificate Input")
            Text("支持 PEM（-----BEGIN CERTIFICATE-----，多证书取首个）或 DER（Base64 文本）")
                .font(.caption)
                .foregroundStyle(.secondary)
            MonospaceTextEditor(
                placeholder: "-----BEGIN CERTIFICATE-----\n...\n-----END CERTIFICATE-----",
                text: $input,
                minHeight: 150
            )
            HStack(spacing: 8) {
                PasteButton(text: $input)
                Button("Clear") { input = "" }
                Spacer()
            }

            if let message = errorMessage {
                ErrorBanner(message: message)
            }

            if let decoded = decodedCertificate {
                HStack {
                    ToolSectionTitle("Decoded Certificate")
                    Spacer()
                    CopyButton(text: decoded.text, title: "Copy")
                }
                OutputBox(text: decoded.text, minHeight: 320)
            }
        }
    }

    // MARK: - 计算结果

    private var decodeResult: Result<DecodedCertificate, CertDecoderError>? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        do {
            return .success(try CertDecoderLogic.decode(trimmed))
        } catch let error as CertDecoderError {
            return .failure(error)
        } catch {
            return .failure(.invalidCertificate(error.localizedDescription))
        }
    }

    private var decodedCertificate: DecodedCertificate? {
        if case .success(let value)? = decodeResult { return value }
        return nil
    }

    private var errorMessage: String? {
        if case .failure(let error)? = decodeResult {
            return error.errorDescription ?? "证书解析失败"
        }
        return nil
    }
}
