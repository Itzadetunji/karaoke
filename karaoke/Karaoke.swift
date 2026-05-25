//
//  ContentView.swift
//  karaoke
//
//  Created by Adetunji Adeyinka on 25/05/2026.
//

import AVFoundation
import SwiftUI

struct Karaoke: View {
    @State private var viewModel = SelectOutputViewModel()

    var body: some View {
        VStack {
            SelectOutputView(viewModel: viewModel)
        }
        .padding()
        .frame(width: 450, height: 240)
        .task {
            await requestAudioPermission()
        }
    }

    func requestAudioPermission() async {
        let granted: Bool
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            granted = true
        case .denied:
            print("Microphone permission denied")
            return
        case .undetermined:
            granted = await AVAudioApplication.requestRecordPermission()
        @unknown default:
            return
        }

        guard granted else { return }

        viewModel.isAudioPermissionGranted = true
        viewModel.loadDevices()
        viewModel.updatePassthrough() // retry if a speaker was already selected
    }
}
#Preview {
    Karaoke()
}
