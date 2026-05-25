//
//  SelectOutputViewModel.swift
//  karaoke
//
//  Created by Adetunji Adeyinka on 25/05/2026.
//

import CoreAudio

@Observable
final class SelectOutputViewModel {

    var audioDevices: [AudioDevice] = []
    var selectedAudioDevice: AudioObjectID?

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

            let bufferList = bufferListPtr.bindMemory(to: AudioBufferList.self, capacity: 1)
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
}
