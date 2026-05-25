//
//  SelectOutput.swift
//  karaoke
//
//  Created by Adetunji Adeyinka on 25/05/2026.
//

import SwiftUI

struct SelectOutputView: View {
    @State private var viewModel = SelectOutputViewModel()

    var body: some View {
        Picker("Choose Audio Device", selection: $viewModel.selectedAudioDevice)
        {
            ForEach(viewModel.audioDevices) { device in
                Text(device.name)
                    .tag(Optional(device.id))
            }
        }.onAppear {
            viewModel.getOutputAudioDevices()
        }
    }
}

#Preview {
    SelectOutputView()
}
