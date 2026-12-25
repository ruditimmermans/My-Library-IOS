import SwiftData
import SwiftUI

struct LocalBackupView: View {
    @Environment(\.modelContext) private var modelContext
    @Binding var automaticStatus: String
    @State private var backups: [URL] = []
    @State private var selectedBackup: URL?
    @State private var showsConfirmation = false
    @State private var backupToDelete: URL?
    @State private var showsDeleteConfirmation = false
    @State private var message = ""
    @State private var showsMessage = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Backups are stored on this iPhone in Files under On My iPhone > My Library > Backups. Copy them elsewhere to protect against device loss or app deletion.")
                    Text("Automatic backups run while the app is active after changes and when it opens. iOS may suspend the app; backups are not guaranteed in the background.")
                    Text("Backups include DVDs and saved cover photos, but not API keys.")
                    if !automaticStatus.isEmpty {
                        Text(automaticStatus)
                    }
                    Button("Back up now", systemImage: "externaldrive.badge.plus") {
                        createBackup()
                    }
                }
                Section("Available backups") {
                    if !backups.isEmpty {
                        Text("Swipe left on a backup to delete it.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if backups.isEmpty {
                        Text("No backups found.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(backups, id: \.self) { backup in
                        Button {
                            selectedBackup = backup
                            showsConfirmation = true
                        } label: {
                            Text(backup.lastPathComponent)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                backupToDelete = backup
                                showsDeleteConfirmation = true
                            } label: {
                                Label("Delete backup", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .navigationTitle("Backups")
            .task { refresh() }
            .onChange(of: automaticStatus) { refresh() }
            .alert("Restore backup?", isPresented: $showsConfirmation, presenting: selectedBackup) { backup in
                Button("Restore copies") { restore(backup) }
                Button("Cancel", role: .cancel) {}
            } message: { backup in
                Text(AppLocalization.format("Restore %@? Its DVDs will be added as copies. Existing DVDs and covers will not be replaced; duplicates may result.", backup.lastPathComponent))
            }
            .alert("Delete backup?", isPresented: $showsDeleteConfirmation, presenting: backupToDelete) { backup in
                Button("Delete backup", role: .destructive) { delete(backup) }
                Button("Cancel", role: .cancel) {}
            } message: { backup in
                Text(AppLocalization.format("Permanently delete %@? Your current library and other backups will not be affected.", backup.lastPathComponent))
            }
            .alert("Backup", isPresented: $showsMessage) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message)
            }
        }
    }

    private func refresh() {
        do {
            backups = try LocalBackup.list()
        } catch {
            show(error.localizedDescription)
        }
    }

    private func createBackup() {
        do {
            if modelContext.hasChanges { try modelContext.save() }
            let url = try LocalBackup.create(container: modelContext.container, automatic: false)
            backups = try LocalBackup.list()
            show(AppLocalization.format("Backup saved: %@", url.lastPathComponent))
        } catch {
            show(error.localizedDescription)
        }
    }

    private func restore(_ url: URL) {
        do {
            if modelContext.hasChanges { try modelContext.save() }
            let count = try LocalBackup.restore(container: modelContext.container, from: url)
            show(AppLocalization.format("Restored %lld DVDs as copies.", Int64(count)))
        } catch {
            show(error.localizedDescription)
        }
    }

    private func delete(_ url: URL) {
        do {
            try LocalBackup.delete(url)
            backups.removeAll { $0 == url }
            if automaticStatus.contains(url.lastPathComponent) {
                automaticStatus = ""
            }
        } catch {
            show(error.localizedDescription)
        }
    }

    private func show(_ text: String) {
        message = text
        showsMessage = true
    }
}
