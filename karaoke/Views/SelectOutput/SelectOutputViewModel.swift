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

    var audioDevices: [AudioDevice] = []
    var selectedAudioDevice: AudioObjectID? {
        didSet {
            updatePassthrough()
        }
    }

    private let passthrough = AudioPassthrough()
    private var blackholeInputID: AudioObjectID?

    func loadDevices() {
        getOutputAudioDevices()
        blackholeInputID = findBlackholeInputDevice()
    }

    func updatePassthrough() {
        guard isAudioPermissionGranted else { return }

        guard let input = blackholeInputID,
            let output = selectedAudioDevice
        else {
            passthrough.stop()
            return
        }

        passthrough.stop()
        do {
            try passthrough.start(inputDeviceID: input, outputDeviceID: output)
        } catch {
            print("Passthrough failed: \(error)")
        }
    }

    func stopPassthrough() {
        passthrough.stop()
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

            // 🔥 OUTPUT FILTER (inline, no helper)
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
            // ✅ END OUTPUT FILTER

            // Get device name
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

            if status == noErr {
                result.append(
                    AudioDevice(id: device, name: name as String)
                )
            }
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
            // Must have input channels
            var streamAddress = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreamConfiguration,
                mScope: kAudioObjectPropertyScopeInput,  // input, not output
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

            // Get device name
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

            if (name as String) == "BlackHole 2ch" {
                return device
            }
        }

        return nil
    }
}
