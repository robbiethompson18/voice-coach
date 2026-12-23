import SwiftUI

/// Where a note sits on a grand staff: treble and bass clefs with middle C between them. One staff
/// for every note means a warmup that crosses middle C never flips clefs mid-lesson.
enum StaffPosition {
    /// Letter of each pitch class, spelled with sharps like `Music.noteName`: C C♯ D D♯ E F …
    private static let letterOf = [0, 0, 1, 1, 2, 3, 3, 4, 4, 5, 5, 6]

    /// Diatonic steps above C0, so each line or space is one step. Middle C (C4) is 28.
    static func step(_ midi: Int) -> Int {
        let pitchClass = ((midi % 12) + 12) % 12
        return (midi / 12 - 1) * 7 + letterOf[pitchClass]
    }

    static func isSharp(_ midi: Int) -> Bool { [1, 3, 6, 8, 10].contains(((midi % 12) + 12) % 12) }

    static let middleC = 28
    /// E4 G4 B4 D5 F5.
    static let trebleLines = [30, 32, 34, 36, 38]
    /// G2 B2 D3 F3 A3.
    static let bassLines = [18, 20, 22, 24, 26]

    /// Short lines drawn through or under a note outside the staff lines.
    static func ledgerLines(_ step: Int) -> [Int] {
        if step == middleC { return [middleC] }
        if step > trebleLines.last! { return Array(stride(from: 40, through: step, by: 2)) }
        if step < bassLines.first! { return Array(stride(from: 16, through: step, by: -2)) }
        return []
    }
}

struct StaffView: View {
    let midi: Int
    /// Distance between two staff lines.
    private let gap: CGFloat = 7

    var body: some View {
        Canvas { context, size in
            // Lowest drawable note is C2 (step 14), highest C6 (step 42), plus a step of margin.
            let yOf = { (step: Int) in size.height - CGFloat(step - 13) * gap / 2 }
            let lineColor = GraphicsContext.Shading.color(.white.opacity(0.55))
            let left: CGFloat = 4
            let right = size.width - 4
            for step in StaffPosition.trebleLines + StaffPosition.bassLines {
                context.fill(Path(CGRect(x: left, y: yOf(step) - 0.5, width: right - left, height: 1)), with: lineColor)
            }
            // The bar joining the two staves.
            context.fill(Path(CGRect(x: left, y: yOf(38), width: 1.2, height: yOf(18) - yOf(38))), with: lineColor)

            context.draw(Text("𝄞").font(.system(size: gap * 8.6)).foregroundStyle(.white.opacity(0.8)),
                         at: CGPoint(x: left + gap * 1.9, y: yOf(34)), anchor: .center)
            context.draw(Text("𝄢").font(.system(size: gap * 4.3)).foregroundStyle(.white.opacity(0.8)),
                         at: CGPoint(x: left + gap * 1.9, y: yOf(23)), anchor: .center)

            let step = StaffPosition.step(midi)
            let noteX = size.width * 0.68
            for ledger in StaffPosition.ledgerLines(step) {
                context.fill(Path(CGRect(x: noteX - gap * 1.3, y: yOf(ledger) - 0.5, width: gap * 2.6, height: 1)),
                             with: lineColor)
            }
            let head = CGRect(x: noteX - gap * 0.75, y: yOf(step) - gap * 0.5, width: gap * 1.5, height: gap)
            context.fill(Path(ellipseIn: head)
                .applying(CGAffineTransform(translationX: -noteX, y: -yOf(step))
                    .concatenating(CGAffineTransform(rotationAngle: -0.35))
                    .concatenating(CGAffineTransform(translationX: noteX, y: yOf(step)))),
                with: .color(.white))
            if StaffPosition.isSharp(midi) {
                context.draw(Text("♯").font(.system(size: gap * 2.4, weight: .semibold)).foregroundStyle(.white),
                             at: CGPoint(x: noteX - gap * 1.9, y: yOf(step)), anchor: .center)
            }
        }
        .frame(width: 96, height: 7 * 15.5)
        .accessibilityLabel("\(Music.noteName(midi)) on the staff")
    }
}
