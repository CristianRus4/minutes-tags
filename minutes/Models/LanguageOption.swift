//
//  LanguageOption.swift
//  minutes
//
//  Created by Derrick Cai on 8/23/24.
//

import Foundation

struct LanguageOption: Identifiable, Codable, Hashable, Equatable {
    let id: String
    let languageCode: String
    let languageName: String
    
    init(languageCode: String, languageName: String) {
        self.id = languageCode
        self.languageCode = languageCode
        self.languageName = languageName
    }
}

let languageOptions: [LanguageOption] = [
    LanguageOption(languageCode: "auto", languageName: "Auto Detect"),
    LanguageOption(languageCode: "ar", languageName: "Arabic"),
    LanguageOption(languageCode: "bn", languageName: "Bengali"),
    LanguageOption(languageCode: "bg", languageName: "Bulgarian"),
    LanguageOption(languageCode: "ca", languageName: "Catalan"),
    LanguageOption(languageCode: "zh", languageName: "Chinese"),
    LanguageOption(languageCode: "hr", languageName: "Croatian"),
    LanguageOption(languageCode: "cs", languageName: "Czech"),
    LanguageOption(languageCode: "da", languageName: "Danish"),
    LanguageOption(languageCode: "nl", languageName: "Dutch"),
    LanguageOption(languageCode: "en", languageName: "English"),
    LanguageOption(languageCode: "et", languageName: "Estonian"),
    LanguageOption(languageCode: "fi", languageName: "Finnish"),
    LanguageOption(languageCode: "fr", languageName: "French"),
    LanguageOption(languageCode: "de", languageName: "German"),
    LanguageOption(languageCode: "el", languageName: "Greek"),
    LanguageOption(languageCode: "he", languageName: "Hebrew"),
    LanguageOption(languageCode: "hi", languageName: "Hindi"),
    LanguageOption(languageCode: "hu", languageName: "Hungarian"),
    LanguageOption(languageCode: "id", languageName: "Indonesian"),
    LanguageOption(languageCode: "ga", languageName: "Irish"),
    LanguageOption(languageCode: "it", languageName: "Italian"),
    LanguageOption(languageCode: "ja", languageName: "Japanese"),
    LanguageOption(languageCode: "ko", languageName: "Korean"),
    LanguageOption(languageCode: "lv", languageName: "Latvian"),
    LanguageOption(languageCode: "lt", languageName: "Lithuanian"),
    LanguageOption(languageCode: "ms", languageName: "Malay"),
    LanguageOption(languageCode: "mt", languageName: "Maltese"),
    LanguageOption(languageCode: "no", languageName: "Norwegian"),
    LanguageOption(languageCode: "fa", languageName: "Persian"),
    LanguageOption(languageCode: "pl", languageName: "Polish"),
    LanguageOption(languageCode: "pt", languageName: "Portuguese"),
    LanguageOption(languageCode: "ro", languageName: "Romanian"),
    LanguageOption(languageCode: "ru", languageName: "Russian"),
    LanguageOption(languageCode: "sr", languageName: "Serbian"),
    LanguageOption(languageCode: "sk", languageName: "Slovak"),
    LanguageOption(languageCode: "sl", languageName: "Slovenian"),
    LanguageOption(languageCode: "es", languageName: "Spanish"),
    LanguageOption(languageCode: "sw", languageName: "Swahili"),
    LanguageOption(languageCode: "sv", languageName: "Swedish"),
    LanguageOption(languageCode: "tl", languageName: "Tagalog"),
    LanguageOption(languageCode: "ta", languageName: "Tamil"),
    LanguageOption(languageCode: "te", languageName: "Telugu"),
    LanguageOption(languageCode: "th", languageName: "Thai"),
    LanguageOption(languageCode: "tr", languageName: "Turkish"),
    LanguageOption(languageCode: "uk", languageName: "Ukrainian"),
    LanguageOption(languageCode: "vi", languageName: "Vietnamese"),
    LanguageOption(languageCode: "xh", languageName: "Xhosa"),
    LanguageOption(languageCode: "zu", languageName: "Zulu"),
]
