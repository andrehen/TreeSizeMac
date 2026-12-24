//
//  TreeSizeMacApp.swift
//  TreeSizeMac
//
//  Created by Andre Bandeira on 17/12/26.
//

import SwiftUI

enum AppLanguage: String, CaseIterable {
    case portuguese = "pt-BR"
    case english = "en-US"

    static let preferenceKey = "appLanguage"
    static let defaultLanguage: AppLanguage = .english

    var locale: Locale { Locale(identifier: rawValue) }
    var name: String { self == .portuguese ? "Português (Brasil)" : "English (US)" }
}

extension Locale {
    // AppKit panels and menu titles don't inherit SwiftUI's locale.
    func appString(_ resource: LocalizedStringResource) -> String {
        var localized = resource
        localized.locale = self
        return String(localized: localized)
    }
}

// Presented windows can get the system locale instead of the parent window's locale.
struct PresentationLanguage: ViewModifier {
    @AppStorage(AppLanguage.preferenceKey) private var language = AppLanguage.defaultLanguage

    func body(content: Content) -> some View {
        content.environment(\.locale, language.locale)
    }
}

@main
struct TreeSizeMacApp: App {
    @AppStorage(AppLanguage.preferenceKey) private var language = AppLanguage.defaultLanguage

    var body: some Scene {
        Window("TreeSizeMac", id: "main") {
            ContentView()
                .environment(\.locale, language.locale)
        }
        .defaultSize(width: 920, height: 620)
        .commands {
            CommandMenu(language.locale.appString(.menuLanguage)) {
                ForEach(AppLanguage.allCases, id: \.self) { option in
                    Toggle(option.name, isOn: Binding(
                        get: { language == option },
                        set: { _ in language = option }
                    ))
                }
            }
        }
    }
}
