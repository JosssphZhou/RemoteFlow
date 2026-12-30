//
//  PklgTailReader.swift
//
//  Binary replay for offline diagnostics. Live RemoteFlow capture uses stdin.
//
//  `.pklg` record layout (all fields big-endian):
//      [length:u32][seconds:u32][microseconds:u32][type:u8][payload: length-9 bytes]
//  `length` counts everything after itself (secs+usecs+type+payload). type 0x03 = ACL received.
//  The remote's voice ATT notification (~99 B) usually spans two ACL fragments, so a single
//  record is only part of a frame — reassembly at the L2CAP layer is mandatory. Validated: the
//  known-good cap_mic.pklg reassembles to exactly 804 frames, identical to the text capture.
//
import Foundation

final class PklgVoiceExtractor {
    // Bytes read from the file that do not yet form a complete record wait here.
    private var residual = [UInt8]()
    private var parser = VoiceFrameParser()

    /// Number of `.pklg` records seen (any type) — for arrival-cadence diagnostics.
    private(set) var recordsScanned = 0

    /// Feed freshly-read file bytes; returns any voice frames that completed in this batch.
    /// Safe to call with reads that split records arbitrarily — partial records are retained.
    func ingest(_ data: Data) -> [RemoteVoiceFrame] {
        if !data.isEmpty { residual.append(contentsOf: data) }
        var frames: [RemoteVoiceFrame] = []
        var offset = 0
        let count = residual.count

        while offset + 4 <= count {
            let length = Int(residual[offset]) << 24
                | Int(residual[offset + 1]) << 16
                | Int(residual[offset + 2]) << 8
                | Int(residual[offset + 3])
            // A corrupt length must not cause an unbounded residual buffer.
            guard (9...1_048_576).contains(length) else {
                residual.removeAll()
                parser = VoiceFrameParser()
                return frames
            }
            let recordEnd = offset + 4 + length
            if recordEnd > count { break }              // record not fully written yet

            let type = residual[offset + 12]
            if type == 0x03 {                            // ACL data received
                let payload = Array(residual[(offset + 13)..<recordEnd])
                if let frame = parser.parseACL(payload) { frames.append(frame) }
            }
            recordsScanned += 1
            offset = recordEnd
        }

        if offset > 0 { residual.removeFirst(offset) }
        return frames
    }
}
