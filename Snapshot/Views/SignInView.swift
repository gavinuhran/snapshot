import SwiftUI

/// First-run / signed-out screen. Walks the user through Google Photos sign-in
/// and surfaces the configuration error when the OAuth client ID is unset.
struct SignInView: View {

    @EnvironmentObject private var environment: AppEnvironment
    @State private var error: String?
    @State private var isSigningIn = false

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "camera.aperture")
                .font(.system(size: 72))
                .foregroundColor(.accentColor)

            VStack(spacing: 6) {
                Text("Snapshot")
                    .font(.largeTitle.bold())
                Text("Today only. Tomorrow it's in Google Photos.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }

            Spacer()

            VStack(alignment: .leading, spacing: 12) {
                bullet("Capture photos and video")
                bullet("Auto-uploaded to your Google Photos")
                bullet("Local roll clears every new day")
            }
            .padding(.horizontal, 32)

            Spacer()

            VStack(spacing: 12) {
                if !GoogleAuthService.isConfigured {
                    configurationWarning
                }
                Button(action: signIn) {
                    HStack {
                        if isSigningIn { ProgressView().tint(.white) }
                        Image(systemName: "g.circle.fill")
                        Text("Sign in with Google")
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(isSigningIn || !GoogleAuthService.isConfigured)

                if let error {
                    Text(error)
                        .font(.footnote)
                        .foregroundColor(.red)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 28)

            Spacer().frame(height: 24)
        }
        .padding()
    }

    @ViewBuilder
    private var configurationWarning: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("OAuth not configured", systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.bold())
                .foregroundColor(.yellow)
            Text("Set GoogleOAuthClientID and GoogleOAuthRedirectScheme in Info.plist (and the matching CFBundleURLSchemes entry). See README.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(.ultraThinMaterial))
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundColor(.accentColor)
            Text(text)
                .font(.callout)
        }
    }

    private func signIn() {
        guard !isSigningIn else { return }
        isSigningIn = true
        error = nil
        Task { @MainActor in
            defer { isSigningIn = false }
            do {
                try await environment.auth.signIn()
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                self.error = message
            }
        }
    }
}
