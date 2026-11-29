import Foundation

/// Size every wallpaper is brought to.
enum Generator {
    static let width = 3840
    static let height = 2160
}

// MARK: - Prompt ideas

enum PromptIdeas {
    static let curated: [String] = [
        "Closeup of a delicate flower, minimal, high fashion luxury shot, seen from below, limited vibrant color palette of oranges and teals, dreamy light, gradient background",
        "Finely quilled colorful goofy horse",
        "Flowing liquid marble waves in oranges and teals, glossy, soft studio light, ultra smooth gradients, abstract",
        "Layered paper-cut mountains at dawn, soft gradient sky, limited pastel palette, minimal, deep depth",
        "Isometric geometric shapes floating in space, soft shadows, deep teal background, coral accents, clean 3D render",
        "Abstract fluid art, swirling ink in water, deep blue and gold, macro, dark background, elegant",
        "Minimal flat illustration of a fox in a forest, bold simple shapes, warm sunset palette",
        "Bauhaus-inspired geometric composition of circles and arcs, mustard, teal and cream, paper grain texture",
        "Glass spheres refracting neon light, dark background, soft bokeh, cinematic, abstract",
        "Low-poly crystalline landscape at twilight, purple and orange gradient sky",
        "Minimal line-art whale over a gradient ocean, calm, soft grain",
        "Sculptural silk fabric folds in motion, peach and teal, soft light, high fashion editorial macro",
        "A tiny astronaut sitting on a giant crescent moon, flat illustration, dusky palette",
        "Vaporwave sunset over a glowing grid, pastel pink and cyan, soft glow, clean and minimal",
    ]

    static let suffix = " Wide 16:9 desktop wallpaper, very high detail, no text, no watermark."

    static func today() -> String {
        let day = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 0
        return curated[day % curated.count]
    }

    static func another(than current: String, mine: [String] = []) -> String {
        let others = (curated + mine).filter { $0 != current }
        return others.randomElement() ?? current
    }

    static func imagePrompt(_ idea: String) -> String { idea + "." + suffix }
}
