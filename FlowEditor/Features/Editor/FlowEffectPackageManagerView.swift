import SwiftUI
import UniformTypeIdentifiers

struct FlowEffectPackageManagerView: View {
    let onPackagesChanged: () -> Void
    var onAddPackage: (FlowCompiledEffectPackage) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss
    @State private var packages: [FlowCompiledEffectPackage] = []
    @State private var bundledPackageIDs: Set<String> = []
    @State private var isLoading = false
    @State private var isImporting = false
    @State private var isRemoving = false
    @State private var pendingRemovalID: String?
    @State private var showingRemovalConfirmation = false
    @State private var errorMessage: String?

    private var packageType: UTType {
        UTType(filenameExtension: "floweffect") ?? .data
    }

    var body: some View {
        NavigationStack {
            Group {
                if isLoading && packages.isEmpty {
                    ProgressView("Loading Flow packages")
                        .tint(FlowTheme.accent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if packages.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "shippingbox")
                            .font(.system(size: 30, weight: .light))
                            .foregroundStyle(FlowTheme.secondaryText)
                        Text("No Flow packages installed")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(FlowTheme.primaryText)
                        Text("Import an .floweffect archive to install an effect or Look package.")
                            .font(.system(size: 11))
                            .foregroundStyle(FlowTheme.secondaryText)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 260)
                        Button {
                            isImporting = true
                        } label: {
                            Label("Import .floweffect", systemImage: "square.and.arrow.down")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(FlowTheme.background)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(FlowTheme.accent, in: Capsule())
                        }
                        .buttonStyle(FlowEditorControlButtonStyle())
                        .disabled(isImporting)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(24)
                } else {
                    List {
                        Section {
                            ForEach(packages, id: \.manifest.id) { package in
                                packageRow(package)
                                    .listRowBackground(FlowTheme.surface)
                                    .listRowSeparator(.hidden)
                            }
                        } header: {
                            HStack {
                                Text("INSTALLED PACKAGES")
                                Spacer()
                                Text("\(packages.count)")
                                    .monospacedDigit()
                            }
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(FlowTheme.secondaryText)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(FlowTheme.background)
            .navigationTitle("Flow Packages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .foregroundStyle(FlowTheme.primaryText)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        isImporting = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 13, weight: .bold))
                    }
                    .disabled(isImporting || isLoading)
                    .accessibilityLabel("Import Flow package")
                }
            }
            .fileImporter(
                isPresented: $isImporting,
                allowedContentTypes: [packageType],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    installPackage(from: url)
                case .failure(let error):
                    errorMessage = error.localizedDescription
                }
            }
            .alert("Remove Flow Package", isPresented: $showingRemovalConfirmation) {
                Button("Cancel", role: .cancel) { pendingRemovalID = nil }
                Button("Remove", role: .destructive) { removePendingPackage() }
            } message: {
                Text("This package will be removed from this device. Any Look that depends on it must be updated first.")
            }
            .alert("Flow Package Error", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "The package operation failed.")
            }
            .task { reloadPackages() }
        }
        .preferredColorScheme(.dark)
    }

    private func isBundled(_ package: FlowCompiledEffectPackage) -> Bool {
        bundledPackageIDs.contains(package.manifest.id)
    }

    private func packageRow(_ package: FlowCompiledEffectPackage) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: package.manifest.packageKind == .look ? "camera.filters" : "shippingbox.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(FlowTheme.accent)
                    .frame(width: 34, height: 34)
                    .background(FlowTheme.elevated, in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 3) {
                    Text(package.manifest.name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(FlowTheme.primaryText)
                        .lineLimit(2)
                    Text(package.manifest.packageKind == .look ? "LOOK" : package.manifest.category.uppercased())
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .foregroundStyle(FlowTheme.accent)
                    Text(package.manifest.description)
                        .font(.system(size: 9))
                        .foregroundStyle(FlowTheme.secondaryText)
                        .lineLimit(3)
                }
                Spacer(minLength: 4)
                Button {
                    onAddPackage(package)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(FlowTheme.accent)
                        .frame(width: 28, height: 28)
                        .background(FlowTheme.elevated, in: Circle())
                }
                .buttonStyle(FlowEditorControlButtonStyle())
                .accessibilityLabel("Add \(package.manifest.name) to the current layer")
                if isBundled(package) {
                    Text("BUNDLED")
                        .font(.system(size: 7, weight: .bold, design: .monospaced))
                        .foregroundStyle(FlowTheme.secondaryText)
                } else {
                    Menu {
                        Button(role: .destructive) {
                            pendingRemovalID = package.manifest.id
                            showingRemovalConfirmation = true
                        } label: {
                            Label("Remove Package", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(FlowTheme.secondaryText)
                            .frame(width: 30, height: 30)
                            .contentShape(Rectangle())
                    }
                    .disabled(isRemoving)
                    .accessibilityLabel("Manage \(package.manifest.name)")
                }
            }
            HStack(spacing: 8) {
                Text("v\(package.manifest.version)")
                Text("·")
                Text(package.manifest.id)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                Text("ABI v\(package.manifest.shaderContractVersion)")
            }
            .font(.system(size: 8, weight: .medium, design: .monospaced))
            .foregroundStyle(FlowTheme.subtleText)
        }
        .padding(.vertical, 7)
    }

    private func reloadPackages() {
        isLoading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result {
                let service = FlowEffectPackageArchiveService()
                let loaded = try service.installBundledPackages()
                let resourceDirectory = Bundle.main.resourceURL?.appendingPathComponent("FlowEffects", isDirectory: true)
                let urls = (try? resourceDirectory.map {
                    try FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)
                }) ?? []
                let bundledIDs = Set(urls.compactMap { url -> String? in
                    guard url.pathExtension == "floweffect",
                          let data = try? Data(contentsOf: url.appendingPathComponent("manifest.json")),
                          let manifest = try? JSONDecoder().decode(FlowEffectPackageManifest.self, from: data) else {
                        return nil
                    }
                    return manifest.id
                })
                return (loaded, bundledIDs)
            }
            DispatchQueue.main.async {
                isLoading = false
                switch result {
                case .success(let result):
                    packages = result.0.sorted {
                        $0.manifest.name.localizedStandardCompare($1.manifest.name) == .orderedAscending
                    }
                    bundledPackageIDs = result.1
                case .failure(let error):
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func installPackage(from url: URL) {
        isLoading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result {
                try FlowEffectPackageArchiveService().install(from: url, replacingExisting: true)
            }
            DispatchQueue.main.async {
                isLoading = false
                switch result {
                case .success:
                    reloadPackages()
                    onPackagesChanged()
                case .failure(let error):
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func removePendingPackage() {
        guard let packageID = pendingRemovalID else { return }
        isRemoving = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try FlowEffectPackageArchiveService().remove(packageID: packageID) }
            DispatchQueue.main.async {
                isRemoving = false
                pendingRemovalID = nil
                switch result {
                case .success:
                    reloadPackages()
                    onPackagesChanged()
                case .failure(let error):
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}
