//
//  VolumeControllerApp.swift
//
//  A menu bar app that lists every macOS audio OUTPUT device and lets you
//  set each device's volume independently — even devices that aren't the
//  current system default output.
//
//  SETUP:
//  1. Create a new macOS App project in Xcode (SwiftUI, macOS 13+ target
//     for MenuBarExtra).
//  2. Replace the contents of your App file with this file (or split
//     AudioDeviceManager into its own file — recommended once it grows).
//  3. No special entitlements or driver extension needed — this only uses
//     public CoreAudio APIs.
//
//  WHAT TO CHECK FIRST: run this, look at the console/UI output for each
//  of your devices. If "Monitor Speakers" (or whatever HDMI/DisplayPort
//  device you have) shows `hasVolumeControl == false`, hardware volume
//  isn't exposed for it and a slider won't do anything — that's the signal
//  you'd need the virtual-driver approach instead.
//

import SwiftUI
import CoreAudio
import AudioToolbox
import Combine

// MARK: - Model

struct AudioOutputDevice: Identifiable {
    let id: AudioDeviceID
    let name: String
    var hasVolumeControl: Bool
    var volume: Float // 0.0 - 1.0, meaningless if hasVolumeControl == false
}

// MARK: - CoreAudio wrapper

final class AudioDeviceManager: ObservableObject {
    @Published var devices: [AudioOutputDevice] = []

    init() {
        refresh()
    }

    /// Re-scan the system for all output-capable devices.
    func refresh() {
        devices = Self.outputDeviceIDs().map { id in
            AudioOutputDevice(
                id: id,
                name: Self.deviceName(id) ?? "Unknown Device",
                hasVolumeControl: Self.supportsVolumeControl(id),
                volume: Self.currentVolume(id) ?? 0
            )
        }
    }

    /// Set volume (0.0-1.0) on a specific device, regardless of whether
    /// it's the current system default output.
    func setVolume(_ volume: Float, for deviceID: AudioDeviceID) {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )

        // Try master channel first (element 0 / Main).
        var vol = volume
        var status = AudioObjectSetPropertyData(
            deviceID, &address, 0, nil, UInt32(MemoryLayout<Float>.size), &vol
        )

        if status != noErr {
            // Some devices don't have a master volume element and instead
            // expose separate left/right (channel 1, 2) volume controls.
            for channel: UInt32 in [1, 2] {
                address.mElement = channel
                var channelVol = volume
                status = AudioObjectSetPropertyData(
                    deviceID, &address, 0, nil,
                    UInt32(MemoryLayout<Float>.size), &channelVol
                )
            }
        }

        if let index = devices.firstIndex(where: { $0.id == deviceID }) {
            devices[index].volume = volume
        }
    }

    // MARK: - Static helpers

    private static func outputDeviceIDs() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var dataSize: UInt32 = 0
        AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize)
        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize, &ids)

        return ids.filter { hasOutputStreams($0) }
    }

    private static func hasOutputStreams(_ deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        let status = AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &dataSize)
        return status == noErr && dataSize > 0
    }

    private static func deviceName(_ deviceID: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var name: CFString = "" as CFString
        var dataSize = UInt32(MemoryLayout<CFString>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, &name)
        return status == noErr ? (name as String) : nil
    }

    private static func supportsVolumeControl(_ deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &address) { return true }

        // Fall back to checking per-channel (L/R) volume support.
        for channel: UInt32 in [1, 2] {
            address.mElement = channel
            if AudioObjectHasProperty(deviceID, &address) { return true }
        }
        return false
    }

    private static func currentVolume(_ deviceID: AudioDeviceID) -> Float? {
        // Read per-channel (L/R) volumes first. The "master" element on the
        // currently-active default device can report a stale 0 right after
        // launch even though the real value lives on the channel elements.
        var channelVolumes: [Float] = []
        for channel: UInt32 in [1, 2] {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: channel
            )
            var vol: Float = 0
            var dataSize = UInt32(MemoryLayout<Float>.size)
            let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, &vol)
            if status == noErr { channelVolumes.append(vol) }
        }
        if !channelVolumes.isEmpty {
            return channelVolumes.reduce(0, +) / Float(channelVolumes.count)
        }

        // No per-channel controls — fall back to the master element.
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var vol: Float = 0
        var dataSize = UInt32(MemoryLayout<Float>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, &vol)
        return status == noErr ? vol : nil
    }
}

// MARK: - UI

struct ContentView: View {
    @StateObject private var manager = AudioDeviceManager()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Output Devices").font(.headline)

            ForEach(manager.devices) { device in
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.name).font(.subheadline)
                    if device.hasVolumeControl {
                        Slider(
                            value: Binding(
                                get: { device.volume },
                                set: { manager.setVolume($0, for: device.id) }
                            ),
                            in: 0...1
                        )
                    } else {
                        Text("No hardware volume control on this device")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }

            Button("Refresh Devices") { manager.refresh() }
                .padding(.top, 4)
        }
        .padding()
        .frame(width: 280)
    }
}

@main
struct VolumeControllerApp: App {
    var body: some Scene {
        MenuBarExtra("Volume", systemImage: "speaker.wave.2.fill") {
            ContentView()
        }
        .menuBarExtraStyle(.window)
    }
}
