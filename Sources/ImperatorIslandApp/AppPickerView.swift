import AppKit
import IslandCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// The Apps tab: every installed app with a switch for the island, searchable, plus
/// a file chooser for anything the scan cannot reach. A bundle that posted a
/// notification without being found on disk is listed in its own section, so no
/// app the island shows can be missing from this list.
struct AppPickerView: View {
    let app: AppDelegate
    @Bindable private var settings = AppSettings.shared

    @State private var searchText = ""
    @State private var allApps: [InstalledApplication] = []
    @State private var isScanning = true

    private var filteredApps: [InstalledApplication] {
        guard !searchText.isEmpty else { return allApps }
        return allApps.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    /// Apps the store has shown that the scan never found: web apps, helpers, an app
    /// on a drive that is not mounted.
    private var unseenApps: [InstalledApplication] {
        let known = Set(allApps.compactMap(\.bundleIdentifier))
        return app.seenBundleIDs
            .subtracting(known)
            .sorted()
            .map(InstalledApplication.init(bundleIdentifier:))
    }

    private var filteredUnseen: [InstalledApplication] {
        guard !searchText.isEmpty else { return unseenApps }
        return unseenApps.filter {
            $0.name.localizedCaseInsensitiveContains(searchText)
                || ($0.bundleIdentifier?.localizedCaseInsensitiveContains(searchText) ?? false)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search apps", text: $searchText)
                        .textFieldStyle(.plain)
                }
                .padding(8)
                .background(Color(NSColor.controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))

                Button("Choose Apps…") { chooseAppsFromDisk() }
                    .buttonStyle(.bordered)
            }
            .padding(16)

            Divider()

            if isScanning {
                VStack(spacing: 8) {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .scaleEffect(0.7)
                    Text("Looking for apps")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredApps.isEmpty && filteredUnseen.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "app.dashed")
                        .font(.system(size: 36))
                        .foregroundStyle(.tertiary)
                    Text(searchText.isEmpty ? "No apps found" : "No apps match “\(searchText)”")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("Choose Apps…") { chooseAppsFromDisk() }
                        .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        let apps = filteredApps
                        ForEach(Array(apps.enumerated()), id: \.element.id) { index, installed in
                            row(installed)
                            if index < apps.count - 1 || !filteredUnseen.isEmpty {
                                Divider().padding(.leading, 52)
                            }
                        }
                        if !filteredUnseen.isEmpty {
                            sectionHeader("Shown by the island, not installed")
                            ForEach(Array(filteredUnseen.enumerated()), id: \.element.id) { index, seen in
                                row(seen)
                                if index < filteredUnseen.count - 1 {
                                    Divider().padding(.leading, 52)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Divider()

            HStack(spacing: 6) {
                Toggle("", isOn: $settings.scanExternalDrives)
                    .toggleStyle(.switch)
                    .scaleEffect(0.55, anchor: .leading)
                    .tint(AppColors.brand)
                    .labelsHidden()
                    .onChange(of: settings.scanExternalDrives) { _, _ in
                        Task { await scan() }
                    }
                Text("Scan external drives")
                    .font(.system(size: 11))
                Spacer(minLength: 0)
                Text("\(allApps.count) apps")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .task {
            await scan()
        }
    }

    private func row(_ installed: InstalledApplication) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: installed.icon)
                .resizable()
                .frame(width: 28, height: 28)
            Text(verbatim: installed.name)
                .font(.system(size: 13))
                .lineLimit(1)
            Spacer(minLength: 8)
            if let bundleIdentifier = installed.bundleIdentifier {
                Toggle("", isOn: Binding(
                    get: { settings.isEnabled(bundleIdentifier) },
                    set: { settings.setEnabled($0, bundleIdentifier: bundleIdentifier) }
                ))
                .toggleStyle(.switch)
                .scaleEffect(0.55, anchor: .trailing)
                .tint(AppColors.brand)
                .labelsHidden()
            } else {
                Text("No bundle id")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 5)
    }

    private func sectionHeader(_ title: String) -> some View {
        HStack {
            Text(verbatim: title.uppercased())
                .font(.system(size: 10, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 4)
    }

    private func scan() async {
        isScanning = true
        let apps = await AppCatalog.load(scanExternalDrives: settings.scanExternalDrives)
        allApps = apps
        isScanning = false
    }

    private func chooseAppsFromDisk() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.applicationBundle]
        panel.prompt = "Choose"
        panel.message = "Choose apps to add to this list."
        guard panel.runModal() == .OK else { return }

        for url in panel.urls where !allApps.contains(where: { $0.url == url }) {
            let added = InstalledApplication(url: url)
            let index = allApps.firstIndex {
                $0.name.localizedCaseInsensitiveCompare(added.name) == .orderedDescending
            } ?? allApps.endIndex
            allApps.insert(added, at: index)
        }
        // A search term that does not match the new app would hide the row the user
        // just picked.
        searchText = ""
    }
}
