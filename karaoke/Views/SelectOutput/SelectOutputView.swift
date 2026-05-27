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

            Picker("Vocal removal", selection: $viewModel.vocalRemovalMode) {
                ForEach(VocalRemovalMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }

            HStack {
                Text("Volume")
                Slider(value: $viewModel.outputGain, in: 0.25...4.0)
                Text(String(format: "%.1f×", viewModel.outputGain))
                    .monospacedDigit()
                    .frame(width: 36, alignment: .trailing)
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
