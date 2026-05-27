//
//  SelectOutputViewModel.swift
//  karaoke
//
//  Created by Adetunji Adeyinka on 25/05/2026.
//

import CoreAudio

@Observable
final class SelectOutputViewModel {
    var isAudioPermissionGranted = false
    var passthroughStatus: String = "Waiting for microphone permission…"

    var audioDevices: [AudioDevice] = []
    var selectedAudioDevice: AudioObjectID? {
        didSet {
            updatePassthrough()
        }
    }

    var vocalRemovalMode: VocalRemovalMode = .sideChannel {
        didSet {
            passthrough.setVocalRemovalMode(vocalRemovalMode)
            refreshStatusMessage()
        }
    }

    var outputGain: Float = 1.0 {
        didSet {
            passthrough.setOutputGain(outputGain)
        }
    }

    private let passthrough = AudioPassthrough()
    private var blackholeInputID: AudioObjectID?

    func loadDevices() {
        getOutputAudioDevices()
        blackholeInputID = findBlackholeInputDevice()

        if blackholeInputID == nil {
            passthroughStatus = "BlackHole not found. Install BlackHole 2ch and set your apps to output to it."
        } else if audioDevices.isEmpty {
            passthroughStatus = "No output devices found."
        } else if selectedAudioDevice == nil {
            selectedAudioDevice = audioDevices.first?.id
            passthroughStatus = "Select an output device."
        }
    }

    func updatePassthrough() {
        guard isAudioPermissionGranted else { return }

        guard let input = blackholeInputID else {
            passthrough.stop()
            passthroughStatus = "BlackHole input not found."
            return
        }

        guard let output = selectedAudioDevice else {
            passthrough.stop()
            passthroughStatus = "Select an output device."
            return
        }

        if output == input {
            passthrough.stop()
            passthroughStatus = "Output must be different from BlackHole."
            return
        }

        passthrough.setVocalRemovalMode(vocalRemovalMode)
        passthrough.setOutputGain(outputGain)
        passthrough.stop()
        do {
            try passthrough.start(inputDeviceID: input, outputDeviceID: output)
            refreshStatusMessage(outputDeviceID: output)
        } catch {
            passthroughStatus = "Passthrough failed: \(error.localizedDescription)"
            print("Passthrough failed: \(error.localizedDescription)")
        }
    }

    private func refreshStatusMessage(outputDeviceID: AudioObjectID? = nil) {
        let output = outputDeviceID ?? selectedAudioDevice
        let outputName = audioDevices.first(where: { $0.id == output })?.name ?? "output"
        let modeLabel = vocalRemovalMode == .off ? "passthrough" : vocalRemovalMode.label
        passthroughStatus = "BlackHole → \(outputName) (\(modeLabel))"
        if vocalRemovalMode != .off {
            passthroughStatus += ". Listen only on the selected output — disable other devices in Multi-Output if you still hear dry vocals."
        }
    }

    func stopPassthrough() {
        passthrough.stop()
        passthroughStatus = "Stopped."
    }

    func getOutputAudioDevices() {
        var result: [AudioDevice] = []

        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var dataSize: UInt32 = 0

        AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &propertyAddress,
            0,
            nil,
            &dataSize
        )

        let deviceCount = Int(dataSize) / MemoryLayout<AudioObjectID>.size
        var deviceIDs = Array(repeating: AudioObjectID(), count: deviceCount)

        AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &propertyAddress,
            0,
            nil,
            &dataSize,
            &deviceIDs
        )

        for device in deviceIDs {
            var streamAddress = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreamConfiguration,
                mScope: kAudioObjectPropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )

            var streamSize: UInt32 = 0

            let streamStatus = AudioObjectGetPropertyDataSize(
                device,
                &streamAddress,
                0,
                nil,
                &streamSize
            )

            guard streamStatus == noErr else { continue }

            let bufferListPtr = UnsafeMutableRawPointer.allocate(
                byteCount: Int(streamSize),
                alignment: MemoryLayout<AudioBufferList>.alignment
            )

            defer { bufferListPtr.deallocate() }

            let getStreamStatus = AudioObjectGetPropertyData(
                device,
                &streamAddress,
                0,
                nil,
                &streamSize,
                bufferListPtr
            )

            guard getStreamStatus == noErr else { continue }

            let bufferList = bufferListPtr.bindMemory(
                to: AudioBufferList.self,
                capacity: 1
            )
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)

            let totalChannels = buffers.reduce(0) { $0 + $1.mNumberChannels }

            guard totalChannels > 0 else { continue }

            var name: CFString = "" as CFString
            var nameSize = UInt32(MemoryLayout<CFString>.size)

            var nameAddress = AudioObjectPropertyAddress(
                mSelector: kAudioObjectPropertyName,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )

            let status = AudioObjectGetPropertyData(
                device,
                &nameAddress,
                0,
                nil,
                &nameSize,
                &name
            )

            guard status == noErr else { continue }

            let deviceName = name as String
            guard !deviceName.localizedCaseInsensitiveContains("blackhole") else { continue }

            result.append(
                AudioDevice(id: device, name: deviceName)
            )
        }

        self.audioDevices = result
    }

    private func findBlackholeInputDevice() -> AudioObjectID? {
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var dataSize: UInt32 = 0
        AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &propertyAddress,
            0,
            nil,
            &dataSize
        )

        let deviceCount = Int(dataSize) / MemoryLayout<AudioObjectID>.size
        var deviceIDs = Array(repeating: AudioObjectID(), count: deviceCount)

        AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &propertyAddress,
            0,
            nil,
            &dataSize,
            &deviceIDs
        )

        for device in deviceIDs {
            var streamAddress = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreamConfiguration,
                mScope: kAudioObjectPropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain
            )

            var streamSize: UInt32 = 0
            guard
                AudioObjectGetPropertyDataSize(
                    device,
                    &streamAddress,
                    0,
                    nil,
                    &streamSize
                ) == noErr
            else {
                continue
            }

            let bufferListPtr = UnsafeMutableRawPointer.allocate(
                byteCount: Int(streamSize),
                alignment: MemoryLayout<AudioBufferList>.alignment
            )
            defer { bufferListPtr.deallocate() }

            guard
                AudioObjectGetPropertyData(
                    device,
                    &streamAddress,
                    0,
                    nil,
                    &streamSize,
                    bufferListPtr
                ) == noErr
            else {
                continue
            }

            let bufferList = bufferListPtr.bindMemory(
                to: AudioBufferList.self,
                capacity: 1
            )
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            let totalChannels = buffers.reduce(0) { $0 + $1.mNumberChannels }
            guard totalChannels > 0 else { continue }

            var name: CFString = "" as CFString
            var nameSize = UInt32(MemoryLayout<CFString>.size)
            var nameAddress = AudioObjectPropertyAddress(
                mSelector: kAudioObjectPropertyName,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )

            guard
                AudioObjectGetPropertyData(
                    device,
                    &nameAddress,
                    0,
                    nil,
                    &nameSize,
                    &name
                ) == noErr
            else {
                continue
            }

            let deviceName = name as String
            if deviceName.localizedCaseInsensitiveContains("blackhole") {
                return device
            }
        }

        return nil
    }
}
