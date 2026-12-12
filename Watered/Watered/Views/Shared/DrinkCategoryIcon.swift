import SwiftUI

/// Category artwork shared by iPhone’s drink picker and the Watch drink list.
struct DrinkCategoryIcon: View {
    let categoryID: String?

    var body: some View {
        if categoryID == "soft-drinks" {
            Image("coke.bottle.outline")
                .renderingMode(.template)
        } else {
            Image(systemName: symbol)
        }
    }

    private var symbol: String {
        switch categoryID {
        case "other": "sparkle"
        case "alcohol": "wineglass.fill"
        case "water": "drop.fill"
        case "juices": "takeoutbag.and.cup.and.straw"
        case "sports-energy": "waterbottle.fill"
        case "wellness": "heart"
        case "milk-alternatives": "mug.fill"
        default: "cup.and.saucer"
        }
    }

    static func tint(for categoryID: String?) -> Color {
        switch categoryID {
        case "other": .gray
        case "alcohol": .indigo
        case "coffee": .brown
        case "tea": .mint
        case "juices": .orange
        case "soft-drinks": .purple
        case "milk-alternatives": .pink
        default: .blue
        }
    }
}
