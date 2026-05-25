//
//  SelectOutput.swift
//  karaoke
//
//  Created by Adetunji Adeyinka on 25/05/2026.
//

import SwiftUI

struct SelectOutputView: View {
    @Bindable var viewModel: SelectOutputViewModel

    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Choose Audio Device", selection: $viewModel.selectedAudioDevice) {
                ForEach(viewModel.audioDevices) { device in
                    Text(device.name)
                        .tag(Optional(device.id))
                }
            }

            Text(viewModel.passthroughStatus)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

#Preview {
//    SelectOutputView()
}
