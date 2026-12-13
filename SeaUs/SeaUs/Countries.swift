import Foundation

/// Human-readable names for the ISO3 country codes GFW uses, so the app can say
/// "Brazil" instead of "BRA". Unknown codes fall back to the code itself.
nonisolated enum Countries {
    static let names: [String: String] = [
        "ARE": "United Arab Emirates", "ARG": "Argentina", "AUS": "Australia", "BGR": "Bulgaria",
        "BHR": "Bahrain", "BLZ": "Belize", "BRA": "Brazil", "CHL": "Chile", "CHN": "China",
        "CMR": "Cameroon", "COL": "Colombia", "COM": "Comoros", "CPV": "Cabo Verde", "CYP": "Cyprus",
        "DJI": "Djibouti", "DZA": "Algeria", "EGY": "Egypt", "ESP": "Spain", "FRA": "France",
        "GEO": "Georgia", "GNB": "Guinea-Bissau", "GRC": "Greece", "GUY": "Guyana", "HND": "Honduras",
        "HRV": "Croatia", "IDN": "Indonesia", "IRL": "Ireland", "IRQ": "Iraq", "ISR": "Israel",
        "ITA": "Italy", "JOR": "Jordan", "KEN": "Kenya", "KNA": "St Kitts and Nevis", "KWT": "Kuwait",
        "LBN": "Lebanon", "LBR": "Liberia", "LBY": "Libya", "MAR": "Morocco", "MDA": "Moldova",
        "MHL": "Marshall Islands", "MLT": "Malta", "MNG": "Mongolia", "MUS": "Mauritius", "MYS": "Malaysia",
        "NZL": "New Zealand", "OMN": "Oman", "PAN": "Panama", "PLW": "Palau", "PRT": "Portugal",
        "QAT": "Qatar", "ROU": "Romania", "RUS": "Russia", "SAU": "Saudi Arabia", "SDN": "Sudan",
        "SEN": "Senegal", "SLE": "Sierra Leone", "SOM": "Somalia", "SYR": "Syria", "TGO": "Togo",
        "TUN": "Tunisia", "TUR": "Türkiye", "TZA": "Tanzania", "UKR": "Ukraine", "URY": "Uruguay",
        "VCT": "St Vincent and the Grenadines", "VNM": "Vietnam", "YEM": "Yemen", "ZAF": "South Africa",
    ]

    static func name(_ code: String?) -> String {
        guard let code, !code.isEmpty else { return "unknown" }
        return names[code] ?? code
    }
}
