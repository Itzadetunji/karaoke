//
//  karaokeApp.swift
//  karaoke
//
//  Created by Adetunji Adeyinka on 25/05/2026.
//

import SwiftUI

@main
struct KaraokeApp: App {
    var body: some Scene {
        WindowGroup {
            Karaoke()
        }.defaultSize(width: 450, height: 200)
            .windowResizability(.contentSize)
    }
}
