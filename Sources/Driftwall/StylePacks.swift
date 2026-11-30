import Foundation

/// A handful of styles that go well together. One tap adds the ones you do not have.
struct StylePack: Identifiable {
    let id: String
    let name: String
    let detail: String
    let styles: [(name: String, query: String)]

    static let all: [StylePack] = [
        StylePack(id: "calm", name: "Calm and minimal", detail: "Quiet colours and open space",
                  styles: [("Minimal landscape", "minimal landscape"), ("Pastel gradients", "pastel gradient"),
                           ("Misty forest", "misty forest"), ("Foggy mountains", "foggy mountains")]),
        StylePack(id: "neon", name: "Neon night", detail: "Glowing cities and retro colour",
                  styles: [("Neon synthwave", "neon synthwave"), ("Cyberpunk city", "cyberpunk city"),
                           ("Vaporwave", "vaporwave"), ("City at night", "city night")]),
        StylePack(id: "nature", name: "Nature colours", detail: "Water, woods and light",
                  styles: [("Mountain lake", "mountain lake"), ("Autumn forest", "autumn forest"),
                           ("Ocean waves", "ocean waves"), ("Golden hour", "golden hour")]),
        StylePack(id: "space", name: "Space and sky", detail: "Stars, nebulae and aurora",
                  styles: [("Space and nebula", "nebula"), ("Starry sky", "starry sky"),
                           ("Northern lights", "aurora borealis"), ("Fractal art", "fractal")]),
        StylePack(id: "pattern", name: "Art and pattern", detail: "Shapes, paper and paint",
                  styles: [("Paper art", "paper art"), ("Geometric pattern", "geometric pattern"),
                           ("Low poly", "low poly"), ("Watercolour abstract", "watercolor abstract")]),
    ]
}
