import SwiftUI

struct ScreenMark: Identifiable {
    let id = UUID()
    let target: ScreenTarget
    let action: VoiceDecision.Action
}

struct ScreenCanvas: View {
    @ObservedObject var companionManager: CompanionManager
    let topInset: CGFloat

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .top) {
                if let feedback = companionManager.feedback {
                    NoteView(note: ScreenNote(text: feedback))
                } else if let note = companionManager.note {
                    NoteView(note: note)
                }
            }
            .frame(maxWidth: geometry.size.width * 0.84)
            .frame(maxWidth: .infinity, alignment: .top)
            .padding(.top, topInset + 108)
            if let mark = companionManager.mark {
                Annotation(mark: mark)
                    .id(mark.id)
            }
        }
    }
}

private extension ScreenNote.Ink {
    var color: Color {
        switch self {
        case .white: .white
        case .red: Color(red: 1, green: 0.17, blue: 0.26)
        case .blue: .cyan
        case .green: .green
        case .yellow: .yellow
        case .orange: .orange
        case .purple: .purple
        case .pink: .pink
        }
    }
}

struct NoteView: View {
    let note: ScreenNote
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visibleCharacters = 0

    var body: some View {
        HStack(spacing: 8) {
            Text(String(note.text.prefix(visibleCharacters)))
                .font(.system(size: 20 * note.scale, weight: .medium))
                .foregroundStyle(note.ink.color)
                .multilineTextAlignment(.center)
                .lineLimit(5)
                .minimumScaleFactor(0.45)
                .padding(.horizontal, 15 * note.scale)
                .padding(.vertical, 10 * note.scale)
                .background(.black, in: RoundedRectangle(cornerRadius: 23 * note.scale, style: .continuous))
                .animation(reduceMotion ? nil : .snappy(duration: 0.23), value: note)
            Circle().fill(.black).frame(width: 17, height: 17)
                .overlay(Circle().stroke(.white.opacity(0.7), lineWidth: 1))
        }
        .shadow(color: .black.opacity(0.12), radius: 5, y: 2)
        .task(id: note.text) {
            if reduceMotion { visibleCharacters = note.text.count; return }
            let count = note.text.count
            visibleCharacters = 0
            while visibleCharacters < count && !Task.isCancelled {
                visibleCharacters += max(1, count / 24)
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }
}

private struct Annotation: View {
    let mark: ScreenMark
    @State private var drawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let bounds = mark.target.bounds
        let guidance = [.circle, .point, .underline].contains(mark.action)
        ZStack(alignment: .topLeading) {
            if guidance {
                Path { path in
                    if mark.action == .underline {
                        path.move(to: CGPoint(x: bounds.minX, y: bounds.maxY + 3))
                        path.addLine(to: CGPoint(x: bounds.maxX, y: bounds.maxY + 3))
                    } else {
                        path.addEllipse(in: bounds.insetBy(dx: -8, dy: -6))
                    }
                }
                .trim(from: 0, to: drawn ? 1 : 0)
                .stroke(Color(red: 0.07, green: 0.52, blue: 1), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .shadow(color: .white.opacity(0.9), radius: 1)
            }
            if mark.action == .point || !guidance {
                TipTourPointerMark()
                    .fill(.black)
                    .overlay(TipTourPointerMark().stroke(.white, lineWidth: 1.6))
                    .frame(width: 30, height: 30)
                    .shadow(radius: 3, y: 2)
                    .position(x: bounds.midX + 10, y: bounds.midY + 10)
                    .offset(x: drawn ? 0 : 20, y: drawn ? 0 : 20)
            }
        }
        .onAppear { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { drawn = true } }
    }
}
