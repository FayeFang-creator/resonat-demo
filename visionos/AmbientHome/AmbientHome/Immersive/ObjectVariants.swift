import RealityKit
import UIKit

/// Styles you can give each object: colour and look only. The material never changes, so the
/// music family stays the same (porcelain is classical whatever the glaze).
struct ObjectVariant: Identifiable, Equatable {
    let id: String
    let name: String
    let swatch: UIColor
    /// A different model file (vases come with their own flowers); nil = the shape's default.
    var model: String? = nil
    /// Recolour these named parts (multiplies the model's own colour); nil = as modelled.
    var tint: UIColor? = nil
    var parts: [String] = []
}

enum ObjectVariants {
    static func of(_ shape: String) -> [ObjectVariant] {
        switch shape {
        case "vase":
            [ObjectVariant(id: "vase", name: "Red glaze · tulips", swatch: UIColor(hex: "#A1261B")),
             ObjectVariant(id: "vase_blue", name: "Blue & white · peonies", swatch: UIColor(hex: "#2C4C9E"), model: "vase_blue"),
             ObjectVariant(id: "vase_folk", name: "Hand-painted · lilies", swatch: UIColor(hex: "#E28A5B"), model: "vase_folk")]
        case "plush":
            [ObjectVariant(id: "plush", name: "Cream bear", swatch: UIColor(hex: "#EBD7B3")),
             ObjectVariant(id: "plush_monster", name: "Blue monster", swatch: UIColor(hex: "#2468E0"), model: "plush_monster"),
             ObjectVariant(id: "plush_dog", name: "Toffee pup", swatch: UIColor(hex: "#B86A31"), model: "plush_dog"),
             ObjectVariant(id: "plush_moss", name: "Moss", swatch: UIColor(hex: "#168068")),
             ObjectVariant(id: "plush_pebble", name: "Pebble", swatch: UIColor(hex: "#988D7E"))]
        case "moka_pot":
            [ObjectVariant(id: "silver", name: "Brushed silver", swatch: UIColor(hex: "#B8BBBE")),
             ObjectVariant(id: "red", name: "Cherry red · octagonal", swatch: UIColor(hex: "#BA1026")),
             ObjectVariant(id: "teal", name: "Sunshine yellow", swatch: UIColor(hex: "#FFCD20")),
             ObjectVariant(id: "graphite", name: "Graphite", swatch: UIColor(hex: "#3A3B3F"),
                           tint: UIColor(hex: "#4C4E54"), parts: mokaBody)]
        case "snow_globe":
            [ObjectVariant(id: "classic", name: "Classic globe", swatch: UIColor(hex: "#B3241C")),
             ObjectVariant(id: "beanie", name: "Beanie snowman", swatch: UIColor(hex: "#F07A2A")),
             ObjectVariant(id: "cocoa", name: "Hot cocoa", swatch: UIColor(hex: "#C92E16")),
             ObjectVariant(id: "twenty7", name: "Snowy 27", swatch: UIColor(hex: "#9EE84A")),
             ObjectVariant(id: "knit_tree", name: "Knitted tree", swatch: UIColor(hex: "#6F9C52"))]
        case "gummy_jar":
            [ObjectVariant(id: "mixed", name: "Rainbow", swatch: UIColor(hex: "#FFB800")),
             ObjectVariant(id: "berry", name: "Berry", swatch: UIColor(hex: "#FF3B57")),
             ObjectVariant(id: "ocean", name: "Ocean", swatch: UIColor(hex: "#1F5BFF"))]
        case "balloon_dog":
            [ObjectVariant(id: "balloon_flower", name: "Frosted · pressed flowers", swatch: UIColor(hex: "#E8EEF6")),
             ObjectVariant(id: "balloon_orange", name: "Glossy orange", swatch: UIColor(hex: "#F26A1F")),
             ObjectVariant(id: "balloon_fuzzy", name: "Fuzzy glow", swatch: UIColor(hex: "#FFD98A")),
             ObjectVariant(id: "balloon_holo", name: "Holographic", swatch: UIColor(hex: "#7CF0C0"))]
        case "street":
            [ObjectVariant(id: "spray", name: "Paint-splashed spray can", swatch: UIColor(hex: "#B22A1E")),
             ObjectVariant(id: "chain", name: "Gold chain", swatch: UIColor(hex: "#E9B53C")),
             ObjectVariant(id: "boombox", name: "Yellow boombox", swatch: UIColor(hex: "#F5B21A"))]
        case "groove":
            [ObjectVariant(id: "skates", name: "Holographic roller skates", swatch: UIColor(hex: "#B9A8F5")),
             ObjectVariant(id: "glasses", name: "Four-colour sunglasses", swatch: UIColor(hex: "#1E7FE0")),
             ObjectVariant(id: "flares", name: "Striped flares", swatch: UIColor(hex: "#F5A50F"))]
        case "chess":
            [ObjectVariant(id: "maple", name: "Maple board", swatch: UIColor(hex: "#EDD9B5")),
             ObjectVariant(id: "walnut", name: "Walnut board", swatch: UIColor(hex: "#8A6244"),
                           tint: UIColor(hex: "#DBB797"), parts: ["board"])]
        default:
            []
        }
    }

    /// Every moka part except the black handle, lid knob and steel valve.
    private static let mokaBody = ["upper_part", "lower_part", "lid"]

    static func find(_ shape: String, _ id: String?) -> ObjectVariant? {
        let all = of(shape)
        return all.first { $0.id == id } ?? all.first
    }
}

extension Entity {
    /// Multiplies the base colour of the named parts (and everything under them).
    func tint(parts: [String], with colour: UIColor) {
        func paint(_ e: Entity) {
            if var model = e.components[ModelComponent.self] {
                model.materials = model.materials.map { m in
                    guard var pbr = m as? PhysicallyBasedMaterial else { return m }
                    pbr.baseColor.tint = colour
                    return pbr
                }
                e.components.set(model)
            }
            e.children.forEach(paint)
        }
        func walk(_ e: Entity) {
            let n = e.name.lowercased()
            if parts.contains(where: { n.hasPrefix($0) && !n.hasPrefix("lid_bolt") }) { paint(e); return }
            e.children.forEach(walk)
        }
        walk(self)
    }
}
