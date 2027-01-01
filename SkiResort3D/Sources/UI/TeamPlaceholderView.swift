import SwiftUI

struct TeamPlaceholderView: View {
    @EnvironmentObject private var viewModel: MainViewModel

    var body: some View {
        let s = viewModel.strings

        NavigationStack {
            VStack(spacing: 16) {
                Image(systemName: "person.3.sequence.fill")
                    .font(.system(size: 56))
                    .foregroundColor(.accentColor)

                Text(s.teamPhase2Title)
                    .font(.title3.weight(.bold))
                    .multilineTextAlignment(.center)

                Text(s.teamPhase2Body)
                    .font(.body)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)

                VStack(alignment: .leading, spacing: 10) {
                    Label("Firebase Auth / RTDB Live Location Sharing", systemImage: "location.circle")
                    Label("QR Invite & Team Track Merging", systemImage: "qrcode")
                    Label("AR Peak Finder (ARKit + CoreMotion)", systemImage: "camera.viewfinder")
                    Label("BLE Safety Rope (CoreBluetooth)", systemImage: "wave.3.right")
                    Label("Emergency SOS & Watch Session", systemImage: "sos.circle")
                }
                .font(.subheadline)
                .foregroundColor(.primary)
                .padding(16)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 24)
            }
            .navigationTitle(s.tabTeam)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        viewModel.showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
        }
    }
}
