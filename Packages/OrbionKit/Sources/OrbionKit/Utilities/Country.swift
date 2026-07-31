//
//  Country.swift
//  Orbion
//

import Foundation

public struct Country: Identifiable, Hashable, Sendable {
    public let code: String   // 2-letter, lowercased ("us", "de")
    public let name: String
    public let flag: String

    public var id: String { code }
}

public enum Countries {
    /// Top App Store markets used in the country picker.
    public static let supported: [Country] = [
        .init(code: "us", name: "United States", flag: "🇺🇸"),
        .init(code: "gb", name: "United Kingdom", flag: "🇬🇧"),
        .init(code: "ca", name: "Canada", flag: "🇨🇦"),
        .init(code: "au", name: "Australia", flag: "🇦🇺"),
        .init(code: "de", name: "Germany", flag: "🇩🇪"),
        .init(code: "fr", name: "France", flag: "🇫🇷"),
        .init(code: "es", name: "Spain", flag: "🇪🇸"),
        .init(code: "it", name: "Italy", flag: "🇮🇹"),
        .init(code: "nl", name: "Netherlands", flag: "🇳🇱"),
        .init(code: "se", name: "Sweden", flag: "🇸🇪"),
        .init(code: "no", name: "Norway", flag: "🇳🇴"),
        .init(code: "dk", name: "Denmark", flag: "🇩🇰"),
        .init(code: "fi", name: "Finland", flag: "🇫🇮"),
        .init(code: "ch", name: "Switzerland", flag: "🇨🇭"),
        .init(code: "at", name: "Austria", flag: "🇦🇹"),
        .init(code: "ie", name: "Ireland", flag: "🇮🇪"),
        .init(code: "pl", name: "Poland", flag: "🇵🇱"),
        .init(code: "pt", name: "Portugal", flag: "🇵🇹"),
        .init(code: "br", name: "Brazil", flag: "🇧🇷"),
        .init(code: "mx", name: "Mexico", flag: "🇲🇽"),
        .init(code: "ar", name: "Argentina", flag: "🇦🇷"),
        .init(code: "cl", name: "Chile", flag: "🇨🇱"),
        .init(code: "co", name: "Colombia", flag: "🇨🇴"),
        .init(code: "jp", name: "Japan", flag: "🇯🇵"),
        .init(code: "kr", name: "South Korea", flag: "🇰🇷"),
        .init(code: "cn", name: "China", flag: "🇨🇳"),
        .init(code: "hk", name: "Hong Kong", flag: "🇭🇰"),
        .init(code: "tw", name: "Taiwan", flag: "🇹🇼"),
        .init(code: "sg", name: "Singapore", flag: "🇸🇬"),
        .init(code: "in", name: "India", flag: "🇮🇳"),
        .init(code: "id", name: "Indonesia", flag: "🇮🇩"),
        .init(code: "th", name: "Thailand", flag: "🇹🇭"),
        .init(code: "vn", name: "Vietnam", flag: "🇻🇳"),
        .init(code: "ph", name: "Philippines", flag: "🇵🇭"),
        .init(code: "my", name: "Malaysia", flag: "🇲🇾"),
        .init(code: "ae", name: "United Arab Emirates", flag: "🇦🇪"),
        .init(code: "sa", name: "Saudi Arabia", flag: "🇸🇦"),
        .init(code: "tr", name: "Turkey", flag: "🇹🇷"),
        .init(code: "il", name: "Israel", flag: "🇮🇱"),
        .init(code: "za", name: "South Africa", flag: "🇿🇦"),
        .init(code: "ng", name: "Nigeria", flag: "🇳🇬"),
        .init(code: "eg", name: "Egypt", flag: "🇪🇬"),
        .init(code: "ru", name: "Russia", flag: "🇷🇺"),
        .init(code: "ua", name: "Ukraine", flag: "🇺🇦"),
        .init(code: "cz", name: "Czechia", flag: "🇨🇿"),
        .init(code: "ro", name: "Romania", flag: "🇷🇴"),
        .init(code: "hu", name: "Hungary", flag: "🇭🇺"),
        .init(code: "gr", name: "Greece", flag: "🇬🇷"),
        .init(code: "be", name: "Belgium", flag: "🇧🇪"),
        .init(code: "nz", name: "New Zealand", flag: "🇳🇿"),
    ]

    public static func name(for code: String) -> String {
        supported.first { $0.code == code.lowercased() }?.name ?? code.uppercased()
    }

    public static func flag(for code: String) -> String {
        supported.first { $0.code == code.lowercased() }?.flag ?? "🏳️"
    }
}
