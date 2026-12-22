import Foundation

/// Converts a Hamlib 0.0 ... 1.0 level to the integer code a radio is sent.
///
/// Hamlib `icom_level_code` (`rigs/icom/icom.c:3405-3418` at 814b01163,
/// upstream `fc2ef3320`): the code is the *nearest* one to `value × scale`,
/// so a level read back as `code / 255` and set again as rigctl prints it
/// returns the same code. A value whose nearest code is off 0 ... 255 (a
/// percentage given for a fraction, `RFPOWER 50`) or that isn't a number is
/// refused rather than clamped. Before that commit Hamlib truncated, and so
/// did we.
///
/// Hamlib's level is a C `float` and the product is made as a `double`, so
/// the value is narrowed to `Float` first: as a float, 0.503921568 × 255
/// would round up to 128.5 and go out as 129.
enum HamlibLevelCode {
    /// The nearest code for `value` on a `scale`-step range.
    ///
    /// - Parameters:
    ///   - value: The level, nominally 0.0 ... 1.0.
    ///   - scale: The code that is 1.0: 255, or 240 for the IC-R75's noise
    ///     reduction (`icom.c:3425-3428`).
    /// - Returns: The code, or `nil` when `value × scale` is not in
    ///   (-0.5, 255.5). Hamlib keeps the 255.5 limit for every scale.
    static func code(for value: Double, scale: Int = 255) -> Int? {
        let product = Double(Float(value)) * Double(scale)
        // Negated so NaN, for which every comparison is false, is refused.
        guard product > -0.5 && product < 255.5 else { return nil }
        return Int(product.rounded(.toNearestOrAwayFromZero))
    }

    /// Whether `value` is inside Hamlib's accepted window for a 0 ... 1 level
    /// (its nearest code on the 0 ... 255 scale is a real code).
    static func isAcceptedFraction(_ value: Double) -> Bool {
        code(for: value) != nil
    }
}
