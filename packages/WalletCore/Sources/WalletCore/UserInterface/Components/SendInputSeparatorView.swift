import SwiftUI

/// The line between the amount box and the recipient row of a send form, with the down arrow on it
struct SendInputSeparatorView: View {
    var body: some View {
        Color.themeBlade.frame(height: .heightOnePixel)
            .overlay {
                ThemeImage("arrow_m_down", size: .iconSize20)
                    .padding(.margin6)
                    .background(Color.themeLawrence)
            }
    }
}
