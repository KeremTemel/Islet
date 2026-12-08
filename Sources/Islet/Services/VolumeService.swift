import AudioToolbox
import CoreAudio
import Foundation

/// Reads/writes the default output device volume and reports every change (no permissions needed).
@MainActor
final class VolumeService {
    var onChange: ((Float, Bool) -> Void)?

    private var deviceID = AudioDeviceID(kAudioObjectUnknown)
    private var deviceListeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private var defaultDeviceListener: AudioObjectPropertyListenerBlock?
    private var lastVolume: Float = -1
    private var lastMuted = false
    private var startedAt = Date()

    func start() {
        startedAt = Date()
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.attachToDefaultDevice() }
        }
        defaultDeviceListener = block
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main, block)
        attachToDefaultDevice()
    }

    var volume: Float? {
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        var addr = volumeAddress
        guard AudioObjectHasProperty(deviceID, &addr),
              AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    var isMuted: Bool {
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = muteAddress
        guard AudioObjectHasProperty(deviceID, &addr),
              AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &value) == noErr else { return false }
        return value != 0
    }

    var canSetVolume: Bool {
        var addr = volumeAddress
        var settable = DarwinBoolean(false)
        guard AudioObjectHasProperty(deviceID, &addr),
              AudioObjectIsPropertySettable(deviceID, &addr, &settable) == noErr else { return false }
        return settable.boolValue
    }

    func setVolume(_ newValue: Float) {
        var value = Float32(max(0, min(1, newValue)))
        var addr = volumeAddress
        AudioObjectSetPropertyData(deviceID, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
    }

    func setMuted(_ muted: Bool) {
        var value = UInt32(muted ? 1 : 0)
        var addr = muteAddress
        guard AudioObjectHasProperty(deviceID, &addr) else { return }
        AudioObjectSetPropertyData(deviceID, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }

    // MARK: Private

    private var volumeAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
    }

    private var muteAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
    }

    private func attachToDefaultDevice() {
        for (address, block) in deviceListeners {
            var addr = address
            AudioObjectRemovePropertyListenerBlock(deviceID, &addr, .main, block)
        }
        deviceListeners.removeAll()

        var id = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id) == noErr else { return }
        deviceID = id
        lastVolume = volume ?? -1
        lastMuted = isMuted

        for address in [volumeAddress, muteAddress] {
            var a = address
            guard AudioObjectHasProperty(deviceID, &a) else { continue }
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                MainActor.assumeIsolated { self?.handleChange() }
            }
            if AudioObjectAddPropertyListenerBlock(deviceID, &a, .main, block) == noErr {
                deviceListeners.append((address, block))
            }
        }
    }

    private func handleChange() {
        let v = volume ?? 0
        let m = isMuted
        defer { lastVolume = v; lastMuted = m }
        guard Date().timeIntervalSince(startedAt) > 1.0 else { return }
        guard abs(v - lastVolume) > 0.001 || m != lastMuted else { return }
        onChange?(v, m)
    }
}
