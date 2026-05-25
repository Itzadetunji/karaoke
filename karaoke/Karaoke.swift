//
//  ContentView.swift
//  karaoke
//
//  Created by Adetunji Adeyinka on 25/05/2026.
//

import SwiftUI

struct Karaoke: View {
    var body: some View {
        VStack {
            SelectOutputView()
        }
        .padding()
        .frame(width: 450, height: 200)
    }
}

#Preview {
    Karaoke()
}
