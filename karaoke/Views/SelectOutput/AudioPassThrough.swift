//
//  AudioPassThrough.swift
//  karaoke
//
//  Created by Adetunji Adeyinka on 25/05/2026.
//

import AVFoundation
import CoreAudio
import AudioToolbox

final class AudioPassthrough {
    private let engine = AVAudioEngine()

    func start(inputDeviceID: AudioObjectID, outputDeviceID: AudioObjectID) throws {
        engine.stop()
        engine.reset()

        let input = engine.inputNode

        engine.connect(input, to: engine.mainMixerNode, format: nil)
        engine.connect(engine.mainMixerNode, to: engine.outputNode, format: nil)

        engine.prepare()

        guard let inputUnit = input.audioUnit,
              let outputUnit = engine.outputNode.audioUnit else {
            throw NSError(domain: "AudioPassthrough", code: 1)
        }

        try setDevice(inputDeviceID, on: inputUnit)
        try setDevice(outputDeviceID, on: outputUnit)

        try engine.start()
    }

    func stop() {
        engine.stop()
        engine.reset()
    }

    private func setDevice(_ deviceID: AudioObjectID, on unit: AudioUnit) throws {
        var id = deviceID
        let status = AudioUnitSetProperty(
            unit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &id,
            UInt32(MemoryLayout<AudioObjectID>.size)
        )
        guard status == noErr else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }
}
