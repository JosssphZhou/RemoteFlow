import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red:   Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue:  Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

// Paper's metal Siri Remote is 184 × 628. Keep the artwork, hit regions and
// accessibility elements in its coordinate space when the stage scales down.
struct RemoteView: View {
    @Binding var highlightedKey: String?
    var onSelect: ((String) -> Void)? = nil

    private var selection: String? {
        switch highlightedKey {
        case "button.select", "touch", "tap.two": return "select"
        case "ring.up.hold": return "ring.up"
        case let key? where key.hasPrefix("swipe."): return "select"
        default: return highlightedKey
        }
    }

    var body: some View {
        ZStack {
            housing
            Circle().fill(Color(hex: 0x505154))
                .overlay(Circle().strokeBorder(.black.opacity(0.45), lineWidth: 0.75))
                .shadow(color: .white, radius: 0.5, y: 1)
                .frame(width: 4, height: 4).position(x: 92, y: 26)
                .accessibilityHidden(true)
            Circle().fill(RemoteFinish.ring).keyBezel(Circle())
                .frame(width: 152, height: 152).position(x: 92, y: 119)
                .allowsHitTesting(false)
            Capsule().fill(RemoteFinish.face).keyBezel(Capsule())
                .frame(width: 57, height: 137).position(x: 134.5, y: 364.5)
                .allowsHitTesting(false)
            ForEach(RemoteKey.allCases, id: \.self) { key in
                Button {
                    onSelect?(key.rawValue)
                } label: {
                    key.artwork
                        .frame(width: key.bounds.width, height: key.bounds.height)
                        .contentShape(key)
                }
                .buttonStyle(RemotePress(key: key, selected: selection == key.rawValue))
                .accessibilityLabel(Text(tr(key.name)))
                .accessibilityIdentifier("remote." + key.rawValue)
                .accessibilityAddTraits(selection == key.rawValue ? .isSelected : [])
                .help(tr(key.name))
                .position(x: key.bounds.midX, y: key.bounds.midY)
            }
        }
        .frame(width: 184, height: 628)
    }

    private var housing: some View {
        let body = RoundedRectangle(cornerRadius: 42)
        return body.fill(RemoteFinish.aluminum)
            .overlay {
                body.strokeBorder(LinearGradient(colors: [.white, .white.opacity(0.52), Color(hex: 0x586581)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 2)
            }
            .overlay {
                body.strokeBorder(.white.opacity(0.46), lineWidth: 5)
                    .blur(radius: 3)
                    .mask(LinearGradient(colors: [.white, .clear], startPoint: .leading, endPoint: .center))
                    .clipShape(body)
            }
            .overlay(body.stroke(Color(hex: 0x253554, opacity: 0.50), lineWidth: 1))
            .shadow(color: Color(hex: 0x020412, opacity: 0.44), radius: 3, y: 3)
            .shadow(color: Color(hex: 0x020518, opacity: 0.57), radius: 9, y: 15)
            .shadow(color: Color(hex: 0x020311, opacity: 0.58), radius: 27, y: 32)
            .allowsHitTesting(false)
    }
}

private enum RemoteFinish {
    // The endpoints project the 117° gradient across the tall, narrow case.
    static let aluminum = LinearGradient(stops: [
        .init(color: Color(hex: 0x838FA6), location: 0),
        .init(color: Color(hex: 0xDFE7F3), location: 0.09),
        .init(color: Color(hex: 0xBCC6D4), location: 0.22),
        .init(color: Color(hex: 0x909BAE), location: 0.46),
        .init(color: Color(hex: 0xF4F6FB), location: 0.71),
        .init(color: Color(hex: 0xC1C9D8), location: 0.91),
        .init(color: Color(hex: 0x7988A0), location: 1)
    ], startPoint: UnitPoint(x: -0.588, y: 0.338), endPoint: UnitPoint(x: 1.588, y: 0.662))
    static let face = LinearGradient(stops: [
        .init(color: Color(hex: 0x33363E), location: 0),
        .init(color: Color(hex: 0x191A1F), location: 0.44),
        .init(color: Color(hex: 0x0C0E14), location: 0.90)
    ], startPoint: UnitPoint(x: 0.147, y: -0.088), endPoint: UnitPoint(x: 0.853, y: 1.088))
    static let ring = LinearGradient(colors: [Color(hex: 0x303136), Color(hex: 0x1A1B1E), Color(hex: 0x111214)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing)
    static let center = LinearGradient(colors: [Color(hex: 0x141517), Color(hex: 0x1E1F23), Color(hex: 0x26272B)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
}

private extension View {
    func keyBezel<S: InsettableShape>(_ shape: S) -> some View {
        overlay(shape.strokeBorder(LinearGradient(colors: [Color(hex: 0x727477), .clear, Color(hex: 0x080808)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .overlay(shape.stroke(Color(hex: 0x0A0B0E), lineWidth: 1.5))
            .shadow(color: Color(hex: 0x888C91), radius: 0.5, y: 1)
            .shadow(color: Color(hex: 0x12181E, opacity: 0.33), radius: 2, y: 3)
            .shadow(color: Color(hex: 0x0C121A, opacity: 0.16), radius: 4.5, y: 6)
    }
}

private enum RemoteKey: String, CaseIterable, Shape {
    case power = "button.power", siri = "button.siri"
    case up = "ring.up", right = "ring.right", down = "ring.down", left = "ring.left"
    case select
    case back = "button.menu", tv = "button.tv", play = "button.playPause", mute = "button.mute"
    case louder = "button.volumeUp", quieter = "button.volumeDown"

    var name: String {
        switch self {
        case .power: return "Power"
        case .siri: return "Siri / voice"
        case .up: return "Ring ↑"
        case .right: return "Ring →"
        case .down: return "Ring ↓"
        case .left: return "Ring ←"
        case .select: return "Center click"
        case .back: return "Back"
        case .tv: return "TV"
        case .play: return "Play / Pause"
        case .mute: return "Mute"
        case .louder: return "Volume +"
        case .quieter: return "Volume −"
        }
    }

    var bounds: CGRect {
        switch self {
        case .power: return CGRect(x: 135, y: 16, width: 33, height: 33)
        case .siri: return CGRect(x: 164, y: 191, width: 24, height: 74)
        case .up: return CGRect(x: 38, y: 43, width: 108, height: 38)
        case .right: return CGRect(x: 130, y: 65, width: 38, height: 108)
        case .down: return CGRect(x: 38, y: 157, width: 108, height: 38)
        case .left: return CGRect(x: 16, y: 65, width: 38, height: 108)
        case .select: return CGRect(x: 38, y: 65, width: 108, height: 108)
        case .back: return CGRect(x: 22, y: 216, width: 57, height: 57)
        case .tv: return CGRect(x: 106, y: 216, width: 57, height: 57)
        case .play: return CGRect(x: 22, y: 296, width: 57, height: 57)
        case .mute: return CGRect(x: 22, y: 376, width: 57, height: 57)
        case .louder: return CGRect(x: 106, y: 296, width: 57, height: 68.5)
        case .quieter: return CGRect(x: 106, y: 364.5, width: 57, height: 68.5)
        }
    }

    // Give the ring its entire annulus. A rectangular target at each dot
    // would miss diagonal clicks or steal the center button's corners.
    func path(in rect: CGRect) -> Path {
        switch self {
        case .up, .right, .down, .left:
            let center = CGPoint(x: rect.minX + 92 - bounds.minX, y: rect.minY + 119 - bounds.minY)
            let angle = atan2(bounds.midY - 119, bounds.midX - 92)
            let a = Angle.radians(angle - .pi / 4), b = Angle.radians(angle + .pi / 4)
            var path = Path()
            path.addArc(center: center, radius: 76, startAngle: a, endAngle: b, clockwise: false)
            path.addArc(center: center, radius: 54, startAngle: b, endAngle: a, clockwise: true)
            path.closeSubpath()
            return path
        case .siri, .louder, .quieter:
            return Path(rect)
        default:
            return Path(ellipseIn: rect)
        }
    }

    private func icon(_ symbol: String, _ size: CGFloat) -> some View {
        Image(systemName: symbol)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(Color(hex: 0xF8FAFC))
    }

    @ViewBuilder var artwork: some View {
        switch self {
        case .siri:
            Capsule().fill(LinearGradient(colors: [Color(hex: 0xB0B3BB), Color(hex: 0xE5E9EE),
                                                    Color(hex: 0xA5A9B1), Color(hex: 0x898D93)],
                                            startPoint: .top, endPoint: .bottom))
                .frame(width: 9, height: 74)
                .mask(Rectangle().offset(x: 5))
                .offset(x: 7.5)
        case .up, .right, .down, .left:
            Circle().fill(Color(hex: 0xB9BDC1)).frame(width: 4, height: 4)
                .offset(x: (bounds.midX - 92) * 8 / 57, y: (bounds.midY - 119) * 8 / 57)
        case .select:
            Circle().fill(RemoteFinish.center)
                .overlay(Circle().stroke(Color(hex: 0x070809), lineWidth: 1.5))
                .shadow(color: Color(hex: 0x494A4D), radius: 0.6, y: 1)
        case .louder, .quieter:
            icon(self == .louder ? "plus" : "minus", 21).offset(y: self == .louder ? -5.75 : 5.75)
        default:
            Circle().fill(RemoteFinish.face).keyBezel(Circle())
                .frame(width: self == .power ? 27 : 57, height: self == .power ? 27 : 57)
                .overlay {
                    switch self {
                    case .power: icon("power", 14)
                    case .back: icon("chevron.left", 20).fontWeight(.bold)
                    case .tv: icon("tv", 20)
                    case .play: icon("playpause.fill", 20)
                    default: icon("speaker.slash", 20)
                    }
                }
        }
    }

    var outline: Path {
        let local = CGRect(origin: .zero, size: bounds.size)
        switch self {
        case .siri: return Capsule().path(in: CGRect(x: 15, y: 0, width: 9, height: 74))
        case .power: return Path(ellipseIn: local.insetBy(dx: 3, dy: 3))
        case .louder, .quieter: return Path(ellipseIn: CGRect(x: 0, y: self == .louder ? 0 : 11.5, width: 57, height: 57))
        default: return path(in: local)
        }
    }
}

private struct RemotePress: ButtonStyle {
    let key: RemoteKey
    let selected: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let lit = selected || pressed
        return configuration.label
            .overlay {
                if lit || hovering {
                    let outline = key.outline
                    ZStack {
                        outline.fill(Color(hex: 0x379EFF, opacity: pressed ? 0.34 : 0.14))
                        outline.stroke(Color(hex: 0x0074F4), lineWidth: 9)
                            .shadow(color: Color(hex: 0x0855F6, opacity: 0.40), radius: 17)
                            .shadow(color: Color(hex: 0x0A7BFF, opacity: 0.67), radius: 6)
                        outline.stroke(Color(hex: 0x2CCBFF), lineWidth: 5)
                        outline.stroke(Color(hex: 0xF5FEFF), lineWidth: 1.5)
                    }
                    .opacity(lit ? 1 : 0.53)
                    .allowsHitTesting(false)
                }
            }
            .scaleEffect(pressed && !reduceMotion ? 0.96 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.78), value: pressed)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: selected)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovering)
            .onContinuousHover { phase in
                switch phase {
                case .active(let p):
                    let bounds = CGRect(origin: .zero, size: key.bounds.size)
                    hovering = key.path(in: bounds).cgPath.contains(p)
                case .ended: hovering = false
                }
            }
    }
}
