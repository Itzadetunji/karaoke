//
//  AudioDevice.swift
//  karaoke
//
//  Created by Adetunji Adeyinka on 25/05/2026.
//

import CoreAudio
import Combine

struct AudioDevice: Identifiable, Hashable {
    let id: AudioObjectID
    let name: String
}
