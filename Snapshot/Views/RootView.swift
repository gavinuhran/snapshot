import SwiftUI

/// Top-level container.
///
/// - When signed out, presents the sign-in screen.
/// - When signed in, shows the camera; the bottom-left thumbnail opens
///   today's roll as a sheet.
struct RootView: View {

    @EnvironmentObject private var environment: AppEnvironment
    @State private var showTodayRoll = false
    @State private var showSettings = false

    var body: some View {
        Group {
            if environment.auth.isSignedIn {
                cameraStack
            } else {
                SignInView()
            }
        }
    }

    @ViewBuilder
    private var cameraStack: some View {
        CameraView(showTodayRoll: $showTodayRoll)
            .sheet(isPresented: $showTodayRoll) {
                TodayRollView(showSettings: $showSettings)
                    .environmentObject(environment)
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
                    .environmentObject(environment)
            }
    }
}

/// Minimal settings sheet — sign-out, account info.
struct SettingsView: View {

    @EnvironmentObject private var environment: AppEnvironment
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Account") {
                    HStack {
                        Image(systemName: "person.crop.circle.fill")
                        Text(environment.auth.tokens?.account ?? "Signed in to Google")
                    }
                    Button("Sign Out", role: .destructive) {
                        environment.auth.signOut()
                        dismiss()
                    }
                }
                Section("Today's Roll") {
                    LabeledContent("Items today",
                                   value: "\(environment.media.items(forDayKey: Date().dayKey()).count)")
                    LabeledContent("Pending uploads",
                                   value: "\(environment.uploads.pendingCount)")
                }
                Section("About") {
                    LabeledContent("Snapshot", value: "v0.1")
                    Text("Photos are uploaded to your Google Photos library and removed from the device on the next calendar day.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
