import SwiftUI

/// Controls that float over the visuals and fade away when the mouse rests.
struct HUDView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ZStack {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { model.toggleFullscreen() }

            // Preset name, shown briefly on every change
            Text(model.presetName)
                .font(.system(size: 44, weight: .ultraLight, design: .rounded))
                .tracking(6)
                .foregroundStyle(.white.opacity(0.92))
                .shadow(color: .black.opacity(0.6), radius: 12)
                .opacity(model.titleVisible && !model.hudVisible ? 1 : 0)
                .animation(.easeInOut(duration: 0.8), value: model.titleVisible)
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                if let hint = model.hint {
                    Text(hint)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.9))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .frame(maxWidth: 560)
                        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.15)))
                        .padding(.top, 44)
                        .transition(.opacity)
                }
                Spacer()
                controls
                    .opacity(model.hudVisible ? 1 : 0)
                    .animation(.easeInOut(duration: 0.35), value: model.hudVisible)
                    .padding(.bottom, 28)
            }
            .animation(.easeInOut(duration: 0.4), value: model.hint)
        }
    }

    private var controls: some View {
        HStack(spacing: 6) {
            iconButton("chevron.left", help: "Previous preset (←)") { model.previous() }

            Menu {
                ForEach(Array(model.presetNames.enumerated()), id: \.offset) { index, name in
                    Button(name) { model.select(index) }
                }
            } label: {
                Text(model.presetName)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(minWidth: 150)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()

            iconButton("chevron.right", help: "Next preset (→)") { model.next() }

            Divider().frame(height: 18).overlay(.white.opacity(0.25)).padding(.horizontal, 6)

            iconButton("shuffle", active: model.autoCycle, help: "Change preset automatically (Space)") {
                model.autoCycle.toggle()
            }
            iconButton("waveform", active: model.demoMode, help: "Built-in demo sound instead of system audio (D)") {
                model.demoMode.toggle()
            }
            iconButton("arrow.up.left.and.arrow.down.right", help: "Full screen (F)") { model.toggleFullscreen() }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.black.opacity(0.5), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.16)))
        .shadow(color: .black.opacity(0.5), radius: 16, y: 4)
    }

    private func iconButton(_ symbol: String, active: Bool? = nil, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(active == false ? .white.opacity(0.4) : .white)
                .frame(width: 30, height: 26)
                .background(active == true ? Color.white.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
