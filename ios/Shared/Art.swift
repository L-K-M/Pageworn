import SwiftUI

extension Image {
    // These resources are unscaled PNGs shared with Android, outside the asset catalog.
    init(art name: String) {
        if let image = UIImage(named: name + ".png") {
            self.init(uiImage: image)
        } else {
            assertionFailure("Missing artwork " + name)
            self.init(systemName: "book")
        }
    }
}
