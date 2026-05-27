//
//  AudioPassThrough.swift
//  karaoke
//
//  Created by Adetunji Adeyinka on 25/05/2026.
//

import AudioToolbox
import AVFoundation
import CoreAudio
import Foundation

/// Built-in boost for karaoke modes — side channel is ~half the energy of the original mix.
private let karaokeMakeupGain: Float = 2.0

final class AudioPassthrough {
    private var inputUnit: AudioUnit?
    private var outputUnit: AudioUnit?
    private var state: PassthroughState?
    var vocalRemovalMode: VocalRemovalMode = .sideChannel
    var outputGain: Float = 1.0

    func setVocalRemovalMode(_ mode: VocalRemovalMode) {
        vocalRemovalMode = mode
        state?.vocalRemovalMode = mode
    }

    func setOutputGain(_ gain: Float) {
        outputGain = max(0.25, min(gain, 4.0))
        state?.outputGain = outputGain
    }

    func start(inputDeviceID: AudioObjectID, outputDeviceID: AudioObjectID) throws {
        guard inputDeviceID != kAudioObjectUnknown, outputDeviceID != kAudioObjectUnknown else {
            throw PassthroughError.invalidDevice
        }

        stop()

        let inputDeviceFormat = try deviceStreamFormat(
            deviceID: inputDeviceID,
            scope: kAudioObjectPropertyScopeInput
        )
        let outputDeviceFormat = try deviceStreamFormat(
            deviceID: outputDeviceID,
            scope: kAudioObjectPropertyScopeOutput
        )

        let sampleRate = inputDeviceFormat.mSampleRate
        guard sampleRate > 0 else { throw PassthroughError.invalidFormat("input sample rate") }
        guard outputDeviceFormat.mSampleRate > 0 else {
            throw PassthroughError.invalidFormat("output sample rate")
        }

        let channelCount = min(
            max(inputDeviceFormat.mChannelsPerFrame, 1),
            max(outputDeviceFormat.mChannelsPerFrame, 1),
            2
        )

        let clientFormat = makeClientFormat(sampleRate: sampleRate, channels: channelCount)
        let passthroughState = PassthroughState(channels: Int(channelCount))
        passthroughState.vocalRemovalMode = vocalRemovalMode
        passthroughState.outputGain = outputGain
        state = passthroughState

        let input = try makeHALUnit()
        let output = try makeHALUnit()
        inputUnit = input
        outputUnit = output

        passthroughState.inputUnit = input

        try configureInputUnit(
            input,
            deviceID: inputDeviceID,
            clientFormat: clientFormat,
            state: passthroughState
        )
        try configureOutputUnit(
            output,
            deviceID: outputDeviceID,
            clientFormat: clientFormat,
            state: passthroughState
        )

        try throwIfError(AudioUnitInitialize(input))
        try throwIfError(AudioUnitInitialize(output))

        try throwIfError(AudioOutputUnitStart(input))
        try throwIfError(AudioOutputUnitStart(output))
    }

    func stop() {
        if let inputUnit {
            AudioOutputUnitStop(inputUnit)
            AudioUnitUninitialize(inputUnit)
            AudioComponentInstanceDispose(inputUnit)
        }
        inputUnit = nil

        if let outputUnit {
            AudioOutputUnitStop(outputUnit)
            AudioUnitUninitialize(outputUnit)
            AudioComponentInstanceDispose(outputUnit)
        }
        outputUnit = nil

        state = nil
    }

    // MARK: - HAL setup

    private func makeHALUnit() throws -> AudioUnit {
        var description = AudioComponentDescription(
            componentType: kAudioUnitType_Output,
            componentSubType: kAudioUnitSubType_HALOutput,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0
        )

        guard let component = AudioComponentFindNext(nil, &description) else {
            throw PassthroughError.componentNotFound
        }

        var unit: AudioComponentInstance?
        try throwIfError(AudioComponentInstanceNew(component, &unit))

        guard let audioUnit = unit else { throw PassthroughError.componentNotFound }
        return audioUnit
    }

    private func configureInputUnit(
        _ unit: AudioUnit,
        deviceID: AudioObjectID,
        clientFormat: AudioStreamBasicDescription,
        state: PassthroughState
    ) throws {
        var enableIO: UInt32 = 1
        try throwIfError(
            AudioUnitSetProperty(
                unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1,
                &enableIO, UInt32(MemoryLayout<UInt32>.size)
            )
        )

        enableIO = 0
        try throwIfError(
            AudioUnitSetProperty(
                unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0,
                &enableIO, UInt32(MemoryLayout<UInt32>.size)
            )
        )

        var device = deviceID
        try throwIfError(
            AudioUnitSetProperty(
                unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                &device, UInt32(MemoryLayout<AudioObjectID>.size)
            )
        )

        var format = clientFormat
        try throwIfError(
            AudioUnitSetProperty(
                unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1,
                &format, UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
            )
        )

        var callback = AURenderCallbackStruct(
            inputProc: inputCallback,
            inputProcRefCon: Unmanaged.passUnretained(state).toOpaque()
        )

        try throwIfError(
            AudioUnitSetProperty(
                unit, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0,
                &callback, UInt32(MemoryLayout<AURenderCallbackStruct>.size)
            )
        )
    }

    private func configureOutputUnit(
        _ unit: AudioUnit,
        deviceID: AudioObjectID,
        clientFormat: AudioStreamBasicDescription,
        state: PassthroughState
    ) throws {
        var enableIO: UInt32 = 1
        try throwIfError(
            AudioUnitSetProperty(
                unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0,
                &enableIO, UInt32(MemoryLayout<UInt32>.size)
            )
        )

        enableIO = 0
        try throwIfError(
            AudioUnitSetProperty(
                unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1,
                &enableIO, UInt32(MemoryLayout<UInt32>.size)
            )
        )

        var device = deviceID
        try throwIfError(
            AudioUnitSetProperty(
                unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                &device, UInt32(MemoryLayout<AudioObjectID>.size)
            )
        )

        var format = clientFormat
        try throwIfError(
            AudioUnitSetProperty(
                unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0,
                &format, UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
            )
        )

        var callback = AURenderCallbackStruct(
            inputProc: outputCallback,
            inputProcRefCon: Unmanaged.passUnretained(state).toOpaque()
        )

        try throwIfError(
            AudioUnitSetProperty(
                unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0,
                &callback, UInt32(MemoryLayout<AURenderCallbackStruct>.size)
            )
        )
    }
}

// MARK: - Callbacks

private func inputCallback(
    inRefCon: UnsafeMutableRawPointer,
    ioActionFlags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
    inTimeStamp: UnsafePointer<AudioTimeStamp>,
    _: UInt32,
    inNumberFrames: UInt32,
    _: UnsafeMutablePointer<AudioBufferList>?
) -> OSStatus {
    let state = Unmanaged<PassthroughState>.fromOpaque(inRefCon).takeUnretainedValue()
    guard let inputUnit = state.inputUnit else { return kAudioUnitErr_Uninitialized }

    var flags = ioActionFlags.pointee
    let status = AudioUnitRender(
        inputUnit,
        &flags,
        inTimeStamp,
        1,
        inNumberFrames,
        state.captureBufferList.unsafeMutablePointer
    )

    guard status == noErr else { return status }

    let buffers = UnsafeMutableAudioBufferListPointer(state.captureBufferList.unsafeMutablePointer)
    let frameCount = Int(inNumberFrames)

    state.ringBuffer.write(
        from: buffers,
        frameCount: frameCount,
        mode: state.vocalRemovalMode,
        outputGain: state.outputGain
    )

    return noErr
}

private func outputCallback(
    inRefCon: UnsafeMutableRawPointer,
    _: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
    _: UnsafePointer<AudioTimeStamp>,
    _: UInt32,
    inNumberFrames: UInt32,
    ioData: UnsafeMutablePointer<AudioBufferList>?
) -> OSStatus {
    guard let ioData else { return noErr }

    let state = Unmanaged<PassthroughState>.fromOpaque(inRefCon).takeUnretainedValue()
    let buffers = UnsafeMutableAudioBufferListPointer(ioData)
    let frameCount = Int(inNumberFrames)
    state.ringBuffer.read(into: buffers, frameCount: frameCount)

    if buffers.count >= 2, buffers[0].mNumberChannels == 1 {
        syncBufferSizes(buffers, frames: frameCount, channelsPerBuffer: 1)
    } else if buffers.count > 0 {
        syncBufferSizes(
            buffers,
            frames: frameCount,
            channelsPerBuffer: Int(buffers[0].mNumberChannels)
        )
    }
    return noErr
}

// MARK: - DSP

private func processStereoSample(
    left: Float,
    right: Float,
    mode: VocalRemovalMode
) -> (Float, Float) {
    switch mode {
    case .off:
        return (left, right)

    case .sideChannel, .leftMinusRight:
        let side = left - right
        return (side, side)

    case .rightMinusLeft:
        let side = right - left
        return (side, side)

    case .stereoSides:
        let mid = (left + right) * 0.5
        return (left - mid, right - mid)
    }
}

private func effectiveGain(mode: VocalRemovalMode, outputGain: Float) -> Float {
    outputGain * (mode.usesKaraokeProcessing ? karaokeMakeupGain : 1.0)
}

private func syncBufferSizes(
    _ buffers: UnsafeMutableAudioBufferListPointer,
    frames: Int,
    channelsPerBuffer: Int = 1
) {
    let byteSize = UInt32(frames * channelsPerBuffer * MemoryLayout<Float>.size)
    for index in 0..<buffers.count {
        buffers[index].mDataByteSize = byteSize
    }
}

// MARK: - Helpers

private func throwIfError(_ status: OSStatus) throws {
    guard status == noErr else {
        throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
}

private func makeClientFormat(
    sampleRate: Double,
    channels: UInt32
) -> AudioStreamBasicDescription {
    var format = AudioStreamBasicDescription()
    format.mSampleRate = sampleRate
    format.mFormatID = kAudioFormatLinearPCM
    format.mFormatFlags =
        kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved
    format.mBytesPerPacket = 4
    format.mFramesPerPacket = 1
    format.mBytesPerFrame = 4
    format.mChannelsPerFrame = channels
    format.mBitsPerChannel = 32
    format.mReserved = 0
    return format
}

private func deviceStreamFormat(
    deviceID: AudioObjectID,
    scope: AudioObjectPropertyScope
) throws -> AudioStreamBasicDescription {
    var address = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyStreamFormat,
        mScope: scope,
        mElement: 0
    )

    var format = AudioStreamBasicDescription()
    var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
    let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &format)
    guard status == noErr else {
        throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
    return format
}

// MARK: - Passthrough state

private final class PassthroughState: @unchecked Sendable {
    var inputUnit: AudioUnit?
    let ringBuffer: AudioRingBuffer
    let captureBufferList: AudioBufferListStorage
    var vocalRemovalMode: VocalRemovalMode = .off
    var outputGain: Float = 1.0

    init(channels: Int, maxFrames: UInt32 = 4096) {
        ringBuffer = AudioRingBuffer(channels: channels, capacityFrames: 32_768)
        captureBufferList = AudioBufferListStorage(channels: channels, capacityFrames: maxFrames)
    }
}

private final class AudioRingBuffer: @unchecked Sendable {
    private let channelCount: Int
    private let capacityFrames: Int
    private var storage: [Float]
    private var writeFrame = 0
    private var readFrame = 0
    private var lastSample = (left: Float(0), right: Float(0))
    private let lock = NSLock()

    init(channels: Int, capacityFrames: Int) {
        channelCount = max(channels, 2)
        self.capacityFrames = capacityFrames
        storage = Array(repeating: 0, count: capacityFrames * channelCount)
    }

    func write(
        from buffers: UnsafeMutableAudioBufferListPointer,
        frameCount: Int,
        mode: VocalRemovalMode,
        outputGain: Float
    ) {
        lock.lock()
        defer { lock.unlock() }

        let gain = effectiveGain(mode: mode, outputGain: outputGain)

        if buffers.count >= 2,
           buffers[0].mNumberChannels == 1,
           buffers[1].mNumberChannels == 1,
           let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
           let right = buffers[1].mData?.assumingMemoryBound(to: Float.self)
        {
            for frame in 0..<frameCount {
                let (outL, outR) = processStereoSample(left: left[frame], right: right[frame], mode: mode)
                store(left: outL * gain, right: outR * gain)
            }
            return
        }

        if buffers[0].mNumberChannels >= 2,
           let data = buffers[0].mData?.assumingMemoryBound(to: Float.self)
        {
            let channels = Int(buffers[0].mNumberChannels)
            for frame in 0..<frameCount {
                let base = frame * channels
                let (outL, outR) = processStereoSample(left: data[base], right: data[base + 1], mode: mode)
                store(left: outL * gain, right: outR * gain)
            }
        }
    }

    private func store(left: Float, right: Float) {
        let slot = writeFrame % capacityFrames
        storage[(slot * channelCount) + 0] = left
        if channelCount > 1 {
            storage[(slot * channelCount) + 1] = right
        }
        lastSample = (left, right)
        writeFrame &+= 1
    }

    func read(into buffers: UnsafeMutableAudioBufferListPointer, frameCount: Int) {
        lock.lock()
        defer { lock.unlock() }

        let available = writeFrame - readFrame

        for frame in 0..<frameCount {
            let left: Float
            let right: Float

            if frame < available {
                let slot = readFrame % capacityFrames
                left = storage[(slot * channelCount) + 0]
                right = channelCount > 1 ? storage[(slot * channelCount) + 1] : left
                readFrame &+= 1
                lastSample = (left, right)
            } else {
                left = lastSample.left
                right = lastSample.right
            }

            writeSample(left: left, right: right, to: buffers, frame: frame)
        }
    }

    private func writeSample(
        left: Float,
        right: Float,
        to buffers: UnsafeMutableAudioBufferListPointer,
        frame: Int
    ) {
        if buffers.count >= 2,
           buffers[0].mNumberChannels == 1,
           buffers[1].mNumberChannels == 1,
           let dstL = buffers[0].mData?.assumingMemoryBound(to: Float.self),
           let dstR = buffers[1].mData?.assumingMemoryBound(to: Float.self)
        {
            dstL[frame] = left
            dstR[frame] = right
            return
        }

        if buffers[0].mNumberChannels >= 2,
           let data = buffers[0].mData?.assumingMemoryBound(to: Float.self)
        {
            let base = frame * Int(buffers[0].mNumberChannels)
            data[base] = left
            data[base + 1] = right
        }
    }
}

private final class AudioBufferListStorage {
    private let listPointer: UnsafeMutablePointer<AudioBufferList>
    private var channelData: [UnsafeMutablePointer<Float>]

    var unsafeMutablePointer: UnsafeMutablePointer<AudioBufferList> { listPointer }

    init(channels: Int, capacityFrames: UInt32) {
        let listSize =
            MemoryLayout<AudioBufferList>.size
            + max(0, channels - 1) * MemoryLayout<AudioBuffer>.size
        let raw = UnsafeMutableRawPointer.allocate(
            byteCount: listSize,
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        listPointer = raw.assumingMemoryBound(to: AudioBufferList.self)
        listPointer.pointee.mNumberBuffers = UInt32(channels)

        var dataPointers: [UnsafeMutablePointer<Float>] = []
        let buffers = UnsafeMutableAudioBufferListPointer(listPointer)

        for index in 0..<channels {
            let byteCount = Int(capacityFrames) * MemoryLayout<Float>.size
            let data = UnsafeMutablePointer<Float>.allocate(capacity: Int(capacityFrames))
            dataPointers.append(data)
            buffers[index].mNumberChannels = 1
            buffers[index].mDataByteSize = UInt32(byteCount)
            buffers[index].mData = UnsafeMutableRawPointer(data)
        }

        channelData = dataPointers
    }

    deinit {
        for data in channelData { data.deallocate() }
        listPointer.deallocate()
    }
}

private enum PassthroughError: LocalizedError {
    case invalidDevice
    case componentNotFound
    case missingState
    case invalidFormat(String)

    var errorDescription: String? {
        switch self {
        case .invalidDevice: "Invalid audio device ID."
        case .componentNotFound: "Could not find the HAL audio unit."
        case .missingState: "Passthrough state was not initialized."
        case .invalidFormat(let detail): "Could not read a valid format (\(detail))."
        }
    }
}

enum VocalRemovalMode: String, CaseIterable, Identifiable, Equatable {
    case off
    case sideChannel
    case leftMinusRight
    case rightMinusLeft
    case stereoSides

    var id: String { rawValue }

    var usesKaraokeProcessing: Bool {
        self != .off
    }

    var label: String {
        switch self {
        case .off: "Off (passthrough)"
        case .sideChannel: "Karaoke (M/S)"
        case .leftMinusRight: "L − R"
        case .rightMinusLeft: "R − L"
        case .stereoSides: "Stereo sides"
        }
    }
}
