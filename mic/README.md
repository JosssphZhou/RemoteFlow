# Siri Remote Mic for RemoteFlow

See the [installation, privacy and removal guide](setup/README.md) for the optional microphone add-on. The controller app and the microphone have separate installers. Use the same installer to update or remove the microphone stack as a unit.

When a client starts recording from the virtual input, the supervisor verifies the active Core Audio device. The supervisor runs the local Apple PacketLogger tool and connects its output directly to the Opus decoder. The live reader selects the paired remote. A protected shared memory ring carries mono samples at 48 kHz to the HAL input. When the stream ends the input returns to silence. See [driver verification](driver/README.md) for the signal test.

The original [SiriRemoteForge microphone notebook](https://github.com/HOLODATA-COM/SiriRemoteForge/blob/10581a960f0738e36516defb79db24b18df214d3/mic/README.md) documents upstream experiments. Its persistent trace settings, capture files, and built-in microphone fallback do not describe this implementation.

## Verification

The router tests use synthetic audio. They cover firmware differences, fragmented frames and clean shutdown. The driver tests check timing and silence when the remote stops. The capture service tests use an isolated preference domain.

In a separate hardware test, a third-generation Siri Remote sent 120 voice frames. All 120 decoded, and the Mac Studio received a non-silent 48 kHz mono signal through Core Audio. A five-second check without pressing Siri produced zero non-silent samples. The diagnostic settings returned to their previous state after the last client closed. This test measured levels and counts only. It did not assess transcription accuracy or other firmware versions.
