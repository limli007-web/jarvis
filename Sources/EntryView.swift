import SwiftUI

/// 進入 app 的開場：三道訊號展開 → 名字與問候 → 自動進入。點一下可直接跳過。
struct EntryView: View {
    let name: String
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isOpen = false
    @State private var isPulsing = false
    @State private var showsText = false

    private static let bars: [(width: CGFloat, opacity: Double, delay: Double)] = [
        (102, 0.55, 0.14), (150, 1, 0), (102, 0.55, 0.14),
    ]

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 44) {
                VStack(spacing: 22) {
                    ForEach(Self.bars.indices, id: \.self) { index in
                        let bar = Self.bars[index]
                        Rectangle()
                            .fill(Color("Signal").opacity(bar.opacity))
                            .frame(width: bar.width, height: 21)
                            .scaleEffect(x: isOpen ? (isPulsing ? (index == 1 ? 0.72 : 1.34) : 1) : 0.001)
                            .animation(reduceMotion ? nil : .snappy(duration: 0.5).delay(isPulsing ? 0 : bar.delay),
                                       value: isOpen)
                            .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: isPulsing)
                    }
                }
                VStack(spacing: 10) {
                    Text(name).font(.system(size: 34, weight: .semibold)).foregroundStyle(.white)
                    Text("主人，\(Butler.hello())").font(.title3).foregroundStyle(.white.opacity(0.7))
                }
                .opacity(showsText ? 1 : 0)
                .offset(y: showsText || reduceMotion ? 0 : 10)
            }
        }
        .contentShape(.rect)
        .onTapGesture(perform: onFinish)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("點兩下直接進入")
        .task { await play() }
    }

    private func play() async {
        isOpen = true
        try? await Task.sleep(for: .milliseconds(650))
        withAnimation(.easeOut(duration: 0.35)) { showsText = true }
        isPulsing = true
        try? await Task.sleep(for: .milliseconds(280))
        isPulsing = false
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "holdEntry") { return }
        #endif
        try? await Task.sleep(for: .milliseconds(1100))
        if !Task.isCancelled { onFinish() }
    }
}
