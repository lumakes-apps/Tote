import SwiftUI

/// Tote 的主色調：馬卡龍粉，只當點綴用。
///
/// - Tote 自己畫的徽章、標籤、圖塊高亮：馬卡龍粉底（`fill`，上淺下深的細微漸層）配深玫瑰字（`ink`），對比約 6.7 倍
/// - 系統元件（側邊欄選取列、開關）系統一定用白字，改用 Assets 的 AccentColor：柔和的玫瑰色，白字對比約 4.6 倍
enum Brand {
    /// 系統元件與連結用的玫瑰色
    static let accent = Color("AccentColor")
    static let macaron = Color("Macaron")
    static let macaronDeep = Color("MacaronDeep")
    /// 放在馬卡龍粉上的字和圖示
    static let ink = Color("MacaronInk")

    static let fill = LinearGradient(colors: [macaron, macaronDeep], startPoint: .top, endPoint: .bottom)

    /// 選取縮圖後面的淡底
    static let wash = macaronDeep.opacity(0.55)
}
