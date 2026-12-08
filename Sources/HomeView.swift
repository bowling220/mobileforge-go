import SwiftUI
import UIKit

extension Notification.Name {
  static let mobileForgeShake = Notification.Name("mobileForgeShake")
}

extension UIWindow {
  open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
    super.motionEnded(motion, with: event)
    if motion == .motionShake {
      NotificationCenter.default.post(name: .mobileForgeShake, object: nil)
    }
  }
}

private struct ShakeDetectorModifier: ViewModifier {
  let action: () -> Void
  func body(content: Content) -> some View {
    content.onReceive(NotificationCenter.default.publisher(for: .mobileForgeShake)) { _ in
      action()
    }
  }
}

private extension View {
  func onShake(perform action: @escaping () -> Void) -> some View {
    modifier(ShakeDetectorModifier(action: action))
  }
}

struct HomeView: View {
  @State private var urlText: String = UserDefaults.standard.string(forKey: "mobileforge.go.lastUrl") ?? "http://192.168.1.12:4188/"
  @State private var recentUrls: [String] = UserDefaults.standard.stringArray(forKey: "mobileforge.go.recents") ?? []
  @State private var activeUrl: String? = nil
  @State private var showScanner = false
  @State private var errorMessage: String? = nil

  var body: some View {
    if let url = activeUrl {
      LiveSessionView(baseUrl: url) {
        activeUrl = nil
      }
    } else {
      launcher
        .sheet(isPresented: $showScanner) {
          QRScannerSheet { scanned in
            connect(to: scanned)
          }
        }
    }
  }

  private var launcher: some View {
    ZStack {
      Color(hex: "#111813").ignoresSafeArea()
      ScrollView {
        VStack(alignment: .leading, spacing: 22) {
          HStack(spacing: 12) {
            ZStack {
              RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(hex: "#b9f66b"))
                .frame(width: 48, height: 48)
              Text("ϟ")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(Color(hex: "#111813"))
            }
            VStack(alignment: .leading, spacing: 2) {
              Text("MobileForge Go")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(Color(hex: "#f4f7ef"))
              Text("Native SwiftUI runner for MobileForge Studio")
                .font(.system(size: 13))
                .foregroundStyle(Color(hex: "#9db0a1"))
            }
          }

          Button {
            showScanner = true
          } label: {
            Label("Scan Studio QR Code", systemImage: "qrcode.viewfinder")
              .font(.system(size: 16, weight: .semibold))
              .frame(maxWidth: .infinity)
              .padding(.vertical, 16)
              .background(Color(hex: "#b9f66b"))
              .foregroundStyle(Color(hex: "#111813"))
              .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
          }

          VStack(alignment: .leading, spacing: 10) {
            Text("CONNECT BY URL")
              .font(.system(size: 11, weight: .semibold))
              .foregroundStyle(Color(hex: "#9db0a1"))
            HStack(spacing: 10) {
              TextField("http://192.168.1.12:4188/", text: $urlText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .padding(12)
                .background(Color(hex: "#202a22"))
                .foregroundStyle(Color(hex: "#f4f7ef"))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
              Button("Open") {
                connect(to: urlText)
              }
              .font(.system(size: 15, weight: .semibold))
              .padding(.horizontal, 16)
              .padding(.vertical, 12)
              .background(Color(hex: "#2b3a2e"))
              .foregroundStyle(Color(hex: "#b9f66b"))
              .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            if let err = errorMessage {
              Text(err)
                .font(.system(size: 13))
                .foregroundStyle(Color(hex: "#f2a294"))
            }
          }

          if !recentUrls.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
              Text("RECENT STUDIO SERVERS")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color(hex: "#9db0a1"))
              ForEach(recentUrls, id: \.self) { recent in
                Button {
                  connect(to: recent)
                } label: {
                  HStack {
                    Image(systemName: "bolt.horizontal.fill")
                      .foregroundStyle(Color(hex: "#b9f66b"))
                    Text(recent)
                      .font(.system(size: 14, design: .monospaced))
                      .foregroundStyle(Color(hex: "#f4f7ef"))
                      .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.right")
                      .font(.caption)
                      .foregroundStyle(Color(hex: "#9db0a1"))
                  }
                  .padding(14)
                  .background(Color(hex: "#202a22"))
                  .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
              }
            }
          }

          VStack(alignment: .leading, spacing: 6) {
            Text("HOW IT WORKS")
              .font(.system(size: 11, weight: .semibold))
              .foregroundStyle(Color(hex: "#9db0a1"))
            Text("1. Open MobileForge Studio on your Windows PC.\n2. Click \"Run on iPhone\" in the top bar.\n3. Scan the QR code here — your app runs natively in SwiftUI and hot-reloads on every edit.")
              .font(.system(size: 13))
              .foregroundStyle(Color(hex: "#c7d4c9"))
              .lineSpacing(4)
          }
          .padding(16)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(Color(hex: "#19221b"))
          .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .padding(22)
      }
    }
    .preferredColorScheme(.dark)
  }

  private func connect(to raw: String) {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, let parsed = URL(string: trimmed), parsed.scheme != nil else {
      errorMessage = "Enter a valid URL like http://192.168.1.12:4188/"
      return
    }
    let normalized = trimmed.hasSuffix("/") ? trimmed : trimmed + "/"
    errorMessage = nil
    urlText = normalized
    UserDefaults.standard.set(normalized, forKey: "mobileforge.go.lastUrl")
    var updated = recentUrls.filter { $0 != normalized }
    updated.insert(normalized, at: 0)
    recentUrls = Array(updated.prefix(6))
    UserDefaults.standard.set(recentUrls, forKey: "mobileforge.go.recents")
    activeUrl = normalized
  }
}

struct LiveSessionView: View {
  let baseUrl: String
  let onDisconnect: () -> Void

  @State private var engine: ForgeEngine? = nil
  @State private var currentVersion: Int = 0
  @State private var loadError: String? = nil
  @State private var showDevMenu = false
  @AppStorage("mobileforge.go.showBolt") private var showBoltButton: Bool = true

  var body: some View {
    ZStack(alignment: .topTrailing) {
      if let engine {
        ForgeAppView(engine: engine)
      } else {
        ZStack {
          Color(hex: "#111813").ignoresSafeArea()
          VStack(spacing: 14) {
            if let loadError {
              Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 36))
                .foregroundStyle(Color(hex: "#f2a294"))
              Text("Couldn’t reach Studio")
                .font(.headline)
                .foregroundStyle(.white)
              Text(loadError)
                .font(.subheadline)
                .foregroundStyle(Color(hex: "#9db0a1"))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
              HStack(spacing: 12) {
                Button("Retry") { Task { await fetchApp(preserve: false) } }
                  .buttonStyle(.borderedProminent)
                  .tint(Color(hex: "#b9f66b"))
                  .foregroundStyle(Color(hex: "#111813"))
                Button("Back", action: onDisconnect)
                  .buttonStyle(.bordered)
              }
            } else {
              ProgressView()
                .tint(Color(hex: "#b9f66b"))
              Text("Connecting to \(baseUrl)")
                .font(.footnote)
                .foregroundStyle(Color(hex: "#9db0a1"))
            }
          }
        }
      }

      if showBoltButton {
        Button {
          showDevMenu = true
        } label: {
          Text("ϟ")
            .font(.system(size: 16, weight: .bold))
            .frame(width: 36, height: 36)
            .background(.ultraThinMaterial)
            .foregroundStyle(Color(hex: "#b9f66b"))
            .clipShape(Circle())
            .shadow(radius: 4)
        }
        .padding(.top, 10)
        .padding(.trailing, 14)
        .transition(.scale.combined(with: .opacity))
      }
    }
    .onShake {
      UIImpactFeedbackGenerator(style: .medium).impactOccurred()
      withAnimation { showBoltButton = true }
      showDevMenu = true
    }
    .confirmationDialog("MobileForge Go", isPresented: $showDevMenu) {
      Button("Reload from Studio") { Task { await fetchApp(preserve: true) } }
      Button("Reset App State") { engine?.reset() }
      if showBoltButton {
        Button("Hide ϟ Button (Shake to show)") {
          withAnimation { showBoltButton = false }
          engine?.showToast("Hidden — shake iPhone to bring ϟ back")
        }
      } else {
        Button("Show ϟ Button") {
          withAnimation { showBoltButton = true }
        }
      }
      Button("Disconnect", role: .destructive, action: onDisconnect)
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("\(engine?.payload.name ?? "Connecting") · v\(currentVersion) · Shake iPhone anytime")
    }
    .task {
      await fetchApp(preserve: false)
      while !Task.isCancelled {
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        await pollVersion()
      }
    }
  }

  private func fetchApp(preserve: Bool) async {
    guard let url = URL(string: baseUrl + "app.json") else {
      loadError = "Invalid Studio URL."
      return
    }
    do {
      var req = URLRequest(url: url)
      req.cachePolicy = .reloadIgnoringLocalCacheData
      req.timeoutInterval = 5
      let (data, response) = try await URLSession.shared.data(for: req)
      guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
        throw URLError(.badServerResponse)
      }
      let payload = try JSONDecoder().decode(ForgePayload.self, from: data)
      currentVersion = payload.version
      loadError = nil
      if let existing = engine {
        existing.load(payload: payload, preserveState: preserve)
      } else {
        engine = ForgeEngine(payload: payload)
      }
    } catch {
      if engine == nil {
        loadError = "\(error.localizedDescription)\nMake sure your iPhone is on the same Wi-Fi and MobileForge Studio is running."
      }
    }
  }

  private func pollVersion() async {
    guard let url = URL(string: baseUrl + "version") else { return }
    do {
      var req = URLRequest(url: url)
      req.cachePolicy = .reloadIgnoringLocalCacheData
      req.timeoutInterval = 3
      let (data, _) = try await URLSession.shared.data(for: req)
      if let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
         let ver = obj["version"] as? Int,
         ver != currentVersion {
        await fetchApp(preserve: true)
      }
    } catch {
      // Ignore transient Wi-Fi blips while polling
    }
  }
}
