import Foundation

enum Trig {
    static func sinCos(degrees d: Double) -> (Double, Double) {
        let r = d * .pi / 180
        return (sin(r), cos(r))
    }
}
