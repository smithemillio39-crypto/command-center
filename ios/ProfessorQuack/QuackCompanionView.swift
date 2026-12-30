import SwiftUI
import UIKit
import WebKit

struct QuackCompanionView: View {
    @AppStorage("professorquack.serverURL") private var savedServerURL = ""
    @State private var serverAddress = ""
    @State private var connectedURL: URL?
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var reloadToken = 0

    var body: some View {
        Group {
            if let connectedURL {
                connectedView(url: connectedURL)
            } else {
                connectionView
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            serverAddress = savedServerURL
            if let url = Self.validServerURL(savedServerURL) {
                connectedURL = url
            }
        }
    }

    private var connectionView: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer()

            Image(systemName: "bird.fill")
                .font(.system(size: 42, weight: .medium))
                .foregroundStyle(Color.cyan)

            Text("Professor Quack")
                .font(.largeTitle.bold())

            Text("Connect to Professor Quack running on your computer. Your models stay on the PC.")
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 8) {
                Text("Tailscale HTTPS address")
                    .font(.headline)
                TextField("https://my-pc.my-tailnet.ts.net", text: $serverAddress)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                    .textContentType(.URL)
                    .onSubmit(connect)

                if let loadError {
                    Text(loadError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button(action: connect) {
                    HStack {
                        Spacer()
                        Text("Connect")
                        Spacer()
                    }
                    .font(.headline)
                    .padding(.vertical, 13)
                }
                .buttonStyle(.borderedProminent)
                .tint(.cyan)
            }

            VStack(alignment: .leading, spacing: 9) {
                Label("Sign in to Tailscale on both devices", systemImage: "checkmark.shield")
                Label("Start Professor Quack on your PC", systemImage: "desktopcomputer")
                Text("On the PC, run `tailscale serve --bg 8765`, then enter the HTTPS address it reports.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            .font(.subheadline)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))

            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.04, green: 0.07, blue: 0.11))
    }

    private func connectedView(url: URL) -> some View {
        QuackWebView(
            url: url,
            reloadToken: reloadToken,
            isLoading: $isLoading,
            loadError: $loadError
        )
        .ignoresSafeArea(edges: .bottom)
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 12) {
                Button("Change server") {
                    connectedURL = nil
                    loadError = nil
                }
                .font(.subheadline.weight(.semibold))

                Spacer()

                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                }

                Button {
                    loadError = nil
                    reloadToken += 1
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                }
                .accessibilityLabel("Reload Professor Quack")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial)
        }
        .overlay(alignment: .bottom) {
            if let loadError {
                Text(loadError)
                    .font(.footnote)
                    .foregroundStyle(.white)
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(.red.opacity(0.92))
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
            }
        }
    }

    private func connect() {
        guard let url = Self.validServerURL(serverAddress) else {
            loadError = "Enter the HTTPS .ts.net address shown by Tailscale Serve."
            return
        }
        savedServerURL = url.absoluteString
        loadError = nil
        connectedURL = url
    }

    private static func validServerURL(_ rawValue: String) -> URL? {
        guard var components = URLComponents(string: rawValue.trimmingCharacters(in: .whitespacesAndNewlines)),
              components.scheme?.lowercased() == "https",
              let host = components.host?.lowercased(),
              host != "ts.net",
              host.hasSuffix(".ts.net"),
              components.user == nil,
              components.password == nil,
              components.query == nil,
              components.fragment == nil,
              components.port == nil || components.port == 443,
              components.path.isEmpty || components.path == "/" else {
            return nil
        }
        components.scheme = "https"
        components.host = host
        components.path = "/"
        return components.url
    }
}

private struct QuackWebView: UIViewRepresentable {
    let url: URL
    let reloadToken: Int
    @Binding var isLoading: Bool
    @Binding var loadError: String?

    func makeCoordinator() -> Coordinator {
        Coordinator(
            allowedHost: url.host ?? "",
            isLoading: $isLoading,
            loadError: $loadError
        )
    }

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.keyboardDismissMode = .interactive
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 0.04, green: 0.07, blue: 0.11, alpha: 1)
        context.coordinator.load(url, in: webView, reloadToken: reloadToken)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.load(url, in: webView, reloadToken: reloadToken)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let allowedHost: String
        private var loadedURL: URL?
        private var lastReloadToken: Int?
        private let isLoading: Binding<Bool>
        private let loadError: Binding<String?>

        init(allowedHost: String, isLoading: Binding<Bool>, loadError: Binding<String?>) {
            self.allowedHost = allowedHost
            self.isLoading = isLoading
            self.loadError = loadError
        }

        func load(_ url: URL, in webView: WKWebView, reloadToken: Int) {
            if loadedURL != url {
                loadedURL = url
                lastReloadToken = reloadToken
                webView.load(URLRequest(url: url))
            } else if lastReloadToken != reloadToken {
                lastReloadToken = reloadToken
                webView.reload()
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let target = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }

            if target.scheme?.lowercased() == "https",
               target.host?.lowercased() == allowedHost {
                decisionHandler(.allow)
            } else {
                decisionHandler(.cancel)
                if navigationAction.navigationType == .linkActivated,
                   target.scheme?.lowercased() == "https" {
                    UIApplication.shared.open(target)
                }
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            isLoading.wrappedValue = true
            loadError.wrappedValue = nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoading.wrappedValue = false
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            report(error)
        }

        func webView(
            _ webView: WKWebView,
            didFail navigation: WKNavigation!,
            withError error: Error
        ) {
            report(error)
        }

        private func report(_ error: Error) {
            isLoading.wrappedValue = false
            loadError.wrappedValue = "Could not reach Professor Quack. Check that Tailscale is connected and the PC app is running. (\(error.localizedDescription))"
        }
    }
}
