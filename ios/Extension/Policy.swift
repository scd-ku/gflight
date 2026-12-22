// Only the GRAVITY FLIGHT packet formats. No general BLE or firmware interface.
struct PacketPolicy {
    private var pending: (tag: UInt8, count: Int)?
    mutating func allow(_ raw: [UInt8], segmented: Bool, control: Bool) -> Bool {
        guard !raw.isEmpty, raw.count <= 20 else { return false }
        let previous = pending
        pending = nil
        var p = raw
        if segmented {
            let h = raw[0]
            p.removeFirst()
            if h & 0x80 == 0 {
                guard let part = previous else { return false }
                return h == part.tag && p.count == part.count
            }
            let size = Int(h & 31) + 1
            guard size <= 31, p.count == min(19, size) else { return false }
            // Only log block configuration may span two fragments.
            if size > 19 {
                guard p[0] == 0x51 else { return false }
                pending = (h & 0x60, size - 19)
            }
        }
        guard let h = p.first else { return false }
        if h == 0x50 || h == 0x51 { return p.count >= 2 }
        if p == [0xff] || p == [0x90,12] { return true }
        if h == 0xd1 && p.count == 2 { return p[1] <= 2 }
        guard control else { return false }
        switch h {
        case 0x30: return p.count == 15
        case 0x70: return p == [0x70,0] || (p.count == 18 && (p[1] == 5 || p[1] == 10))
        case 0x61, 0x91, 0xd0:
            if h != 0xd0 && (p == [h,3] || p == [h,4]) { return true }
            return h != 0x61 && p.count == 3 && p[1] == 1 && p[2] <= 1
        default: return false
        }
    }
}
