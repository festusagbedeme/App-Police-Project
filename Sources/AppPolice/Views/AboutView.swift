import SwiftUI

final class UpdateChecker: ObservableObject {
    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(version: String, url: URL)
        case failed(String)
    }

    @Published private(set) var state: State = .idle

    private var task: URLSessionDataTask?

    func check() {
        if case .checking = state { return }
        state = .checking

        guard let url = URL(string: "https://api.github.com/repos/festusagbedeme/App-Police-Project/releases/latest") else {
            state = .failed("Invalid update URL.")
            return
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("AppPolice", forHTTPHeaderField: "User-Agent")

        task?.cancel()
        task = URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
            DispatchQueue.main.async {
                self?.handleResponse(data: data, error: error)
            }
        }
        task?.resume()
    }

    private func handleResponse(data: Data?, error: Error?) {
        if let error = error {
            state = .failed(error.localizedDescription)
            return
        }
        guard let data = data,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String else {
            state = .failed("Could not read the latest release information.")
            return
        }

        let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let remote = (tag.hasPrefix("v") || tag.hasPrefix("V")) ? String(tag.dropFirst()) : tag
        let fallbackURL = URL(string: "https://github.com/festusagbedeme/App-Police-Project/releases")!

        if remote.compare(current, options: .numeric) == .orderedDescending {
            let urlString = json["html_url"] as? String
            state = .available(version: remote, url: URL(string: urlString ?? "") ?? fallbackURL)
        } else {
            state = .upToDate
        }
    }
}

struct AboutView: View {
    @StateObject private var checker = UpdateChecker()

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 14)

            appIcon
                .padding(.bottom, 10)

            Text("AppPolice")
                .font(.system(size: 25, weight: .bold))
            Text("Version \(versionString)")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.top, 2)

            Text("Take back control of your CPU.")
                .font(.system(size: 13, weight: .medium))
                .padding(.top, 12)

            Text("Throttle the CPU usage of any running app or process, keep your Mac cool and responsive, and see what is using CPU at a glance.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 330)
                .padding(.top, 6)

            updateSection
                .padding(.top, 18)

            HStack(spacing: 16) {
                Link("GitHub Repository", destination: URL(string: "https://github.com/festusagbedeme/App-Police-Project")!)
                Link("Report an Issue", destination: URL(string: "https://github.com/festusagbedeme/App-Police-Project/issues")!)
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.top, 14)

            Spacer(minLength: 14)

            Divider()
                .padding(.horizontal, 24)

            Text("© 2015 Maksym Stefanchuk · Modern UI 2026")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .padding(.vertical, 10)
        }
        .frame(width: 410, height: 446)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var appIcon: some View {
        let image = NSApplication.shared.applicationIconImage
            ?? NSImage(named: NSImage.applicationIconName)
            ?? NSImage()
        return Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .frame(width: 96, height: 96)
    }

    private var versionString: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.0"
    }

    @ViewBuilder
    private var updateSection: some View {
        switch checker.state {
        case .idle:
            Button("Check for Updates") {
                checker.check()
            }
            .controlSize(.regular)

        case .checking:
            HStack(spacing: 7) {
                ProgressView()
                    .controlSize(.small)
                Text("Checking for updates…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(height: 24)

        case .upToDate:
            Label("AppPolice is up to date", systemImage: "checkmark.circle.fill")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.green)
                .frame(height: 24)

        case .available(let version, let url):
            HStack(spacing: 8) {
                Label("Version \(version) is available", systemImage: "arrow.down.circle.fill")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.orange)
                Link("Download", destination: url)
                    .font(.system(size: 12, weight: .semibold))
            }
            .frame(height: 24)

        case .failed(let message):
            VStack(spacing: 3) {
                Text("Update check failed")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(message)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
                Button("Try Again") {
                    checker.check()
                }
                .controlSize(.small)
            }
        }
    }
}
