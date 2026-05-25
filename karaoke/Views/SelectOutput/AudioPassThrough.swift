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

final class AudioPassthrough {
    private var inputUnit: AudioUnit?
    private var outputUnit: AudioUnit?
    private var state: PassthroughState?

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
        state = passthroughState

        let input = try makeHALUnit()
        let output = try makeHALUnit()
        inputUnit = input
        outputUnit = output

        passthroughState.inputUnit = input

        try configureInputUnit(
            input,
            deviceID: inputDeviceID,
            clientFormat: clientFormat
        )
        try configureOutputUnit(
            output,
            deviceID: outputDeviceID,
            clientFormat: clientFormat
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

        guard let audioUnit = unit else {
            throw PassthroughError.componentNotFound
        }

        return audioUnit
    }

    private func configureInputUnit(
        _ unit: AudioUnit,
        deviceID: AudioObjectID,
        clientFormat: AudioStreamBasicDescription
    ) throws {
        var enableIO: UInt32 = 1
        try throwIfError(
            AudioUnitSetProperty(
                unit,
                kAudioOutputUnitProperty_EnableIO,
                kAudioUnitScope_Input,
                1,
                &enableIO,
                UInt32(MemoryLayout<UInt32>.size)
            )
        )

        enableIO = 0
        try throwIfError(
            AudioUnitSetProperty(
                unit,
                kAudioOutputUnitProperty_EnableIO,
                kAudioUnitScope_Output,
                0,
                &enableIO,
                UInt32(MemoryLayout<UInt32>.size)
            )
        )

        var device = deviceID
        try throwIfError(
            AudioUnitSetProperty(
                unit,
                kAudioOutputUnitProperty_CurrentDevice,
                kAudioUnitScope_Global,
                0,
                &device,
                UInt32(MemoryLayout<AudioObjectID>.size)
            )
        )

        var format = clientFormat
        try throwIfError(
            AudioUnitSetProperty(
                unit,
                kAudioUnitProperty_StreamFormat,
                kAudioUnitScope_Output,
                1,
                &format,
                UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
            )
        )

        guard let state else { throw PassthroughError.missingState }

        var callback = AURenderCallbackStruct(
            inputProc: inputCallback,
            inputProcRefCon: Unmanaged.passUnretained(state).toOpaque()
        )

        try throwIfError(
            AudioUnitSetProperty(
                unit,
                kAudioOutputUnitProperty_SetInputCallback,
                kAudioUnitScope_Global,
                0,
                &callback,
                UInt32(MemoryLayout<AURenderCallbackStruct>.size)
            )
        )
    }

    private func configureOutputUnit(
        _ unit: AudioUnit,
        deviceID: AudioObjectID,
        clientFormat: AudioStreamBasicDescription
    ) throws {
        var enableIO: UInt32 = 1
        try throwIfError(
            AudioUnitSetProperty(
                unit,
                kAudioOutputUnitProperty_EnableIO,
                kAudioUnitScope_Output,
                0,
                &enableIO,
                UInt32(MemoryLayout<UInt32>.size)
            )
        )

        enableIO = 0
        try throwIfError(
            AudioUnitSetProperty(
                unit,
                kAudioOutputUnitProperty_EnableIO,
                kAudioUnitScope_Input,
                1,
                &enableIO,
                UInt32(MemoryLayout<UInt32>.size)
            )
        )

        var device = deviceID
        try throwIfError(
            AudioUnitSetProperty(
                unit,
                kAudioOutputUnitProperty_CurrentDevice,
                kAudioUnitScope_Global,
                0,
                &device,
                UInt32(MemoryLayout<AudioObjectID>.size)
            )
        )

        var format = clientFormat
        try throwIfError(
            AudioUnitSetProperty(
                unit,
                kAudioUnitProperty_StreamFormat,
                kAudioUnitScope_Input,
                0,
                &format,
                UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
            )
        )

        guard let state else { throw PassthroughError.missingState }

        var callback = AURenderCallbackStruct(
            inputProc: outputCallback,
            inputProcRefCon: Unmanaged.passUnretained(state).toOpaque()
        )

        try throwIfError(
            AudioUnitSetProperty(
                unit,
                kAudioUnitProperty_SetRenderCallback,
                kAudioUnitScope_Input,
                0,
                &callback,
                UInt32(MemoryLayout<AURenderCallbackStruct>.size)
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
    state.ringBuffer.write(buffers: buffers, frameCount: Int(inNumberFrames))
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
    state.ringBuffer.read(into: buffers, frameCount: Int(inNumberFrames))
    return noErr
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
    format.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved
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
    let status = AudioObjectGetPropertyData(
        deviceID,
        &address,
        0,
        nil,
        &size,
        &format
    )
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

    init(channels: Int, maxFrames: UInt32 = 4096) {
        ringBuffer = AudioRingBuffer(channels: channels, capacityFrames: 16_384)
        captureBufferList = AudioBufferListStorage(channels: channels, capacityFrames: maxFrames)
    }
}

private final class AudioBufferListStorage {
    private let listPointer: UnsafeMutablePointer<AudioBufferList>
    private var channelData: [UnsafeMutablePointer<Float>]

    var unsafeMutablePointer: UnsafeMutablePointer<AudioBufferList> { listPointer }

    init(channels: Int, capacityFrames: UInt32) {
        let listSize = MemoryLayout<AudioBufferList>.size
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
        for data in channelData {
            data.deallocate()
        }
        listPointer.deallocate()
    }
}

private final class AudioRingBuffer: @unchecked Sendable {
    private let channelCount: Int
    private let capacityFrames: Int
    private var storage: [Float]
    private var writeFrame = 0
    private var readFrame = 0
    private let lock = NSLock()

    init(channels: Int, capacityFrames: Int) {
        channelCount = channels
        self.capacityFrames = capacityFrames
        storage = Array(repeating: 0, count: capacityFrames * channels)
    }

    func write(buffers: UnsafeMutableAudioBufferListPointer, frameCount: Int) {
        lock.lock()
        defer { lock.unlock() }

        for frame in 0..<frameCount {
            let slot = writeFrame % capacityFrames
            for channel in 0..<min(channelCount, buffers.count) {
                guard let data = buffers[channel].mData else { continue }
                let sample = data.assumingMemoryBound(to: Float.self)[frame]
                storage[(slot * channelCount) + channel] = sample
            }
            writeFrame &+= 1
        }
    }

    func read(into buffers: UnsafeMutableAudioBufferListPointer, frameCount: Int) {
        lock.lock()
        defer { lock.unlock() }

        let available = writeFrame - readFrame

        for frame in 0..<frameCount {
            let sampleFrame: Int
            if frame < available {
                sampleFrame = readFrame % capacityFrames
                readFrame &+= 1
            } else {
                sampleFrame = -1
            }

            for channel in 0..<buffers.count {
                guard let data = buffers[channel].mData else { continue }
                let destination = data.assumingMemoryBound(to: Float.self)
                if sampleFrame >= 0, channel < channelCount {
                    destination[frame] = storage[(sampleFrame * channelCount) + channel]
                } else {
                    destination[frame] = 0
                }
            }
        }
    }
}

private enum PassthroughError: LocalizedError {
    case invalidDevice
    case componentNotFound
    case missingState
    case invalidFormat(String)

    var errorDescription: String? {
        switch self {
        case .invalidDevice:
            "Invalid audio device ID."
        case .componentNotFound:
            "Could not find the HAL audio unit."
        case .missingState:
            "Passthrough state was not initialized."
        case .invalidFormat(let detail):
            "Could not read a valid format (\(detail))."
        }
    }
}
