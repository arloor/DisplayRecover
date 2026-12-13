// Dell U2725QE / Mac mini M6 / macOS 27.2.1，2026-12-13 实测：
// CoreGraphics 都报告 3840×2160、1920×1080 HiDPI，且两个 120 档的
// timingID=76、colorID=115、DSC 参数相同，但驱动 mode_set_gated 记录：
//   Mode 136: 120 Hz, flags 0x02000007, VRR=NO，固定 120 Hz。
//   Mode 137: 120 Hz, flags 0x02000003, VRR=YES，Adaptive Sync 48–120 Hz。
//   Mode 139:  60 Hz, flags 0x02000003, VRR=NO，固定 60 Hz。
// refreshRate 可能只是 VRR 上限。DefaultFlag 不是 VRR 标志，以下只匹配本机
// 已验证的规格和标志组合。ID 是快照样本，不参与选档；匹配不唯一时不写屏。
struct ModeSpec: Equatable, CustomStringConvertible {
    var id: Int32
    var width, height, pixelWidth, pixelHeight: Int
    var hz: Double
    var flags: UInt32
    var usable: Bool

    static let defaultFlag: UInt32 = 0x4
    private static let nativeSafeValid: UInt32 = 0x02000003
    var fixedRate: Int? {
        guard usable, width == 1920, height == 1080, pixelWidth == 3840, pixelHeight == 2160,
              hz.isFinite else { return nil }
        if abs(hz - 120) < 0.001, flags == (Self.nativeSafeValid | Self.defaultFlag) { return 120 }
        if abs(hz - 60) < 0.001, flags == Self.nativeSafeValid { return 60 }
        return nil
    }
    var description: String {
        "id=\(id) flags=0x\(String(flags,radix:16)) UI=\(width)x\(height) pixels=\(pixelWidth)x\(pixelHeight) Hz=\(hz) usable=\(usable)"
    }
}

enum PairError: Error, Equatable {
    case conflictingID(Int32), missingCurrent, changedCurrent, unsupported, noPeer
    case ambiguous([Int32]), reverseMismatch([Int32])
}

func selectPeer(current: ModeSpec, modes: [ModeSpec]) throws -> ModeSpec {
    var unique = [Int32: ModeSpec]()
    for mode in modes {
        if let old = unique[mode.id], old != mode { throw PairError.conflictingID(mode.id) }
        unique[mode.id] = mode
    }
    guard let snapshot = unique[current.id] else { throw PairError.missingCurrent }
    guard snapshot == current else { throw PairError.changedCurrent }
    guard let rate = current.fixedRate else { throw PairError.unsupported }
    let peers = unique.values.filter { $0.fixedRate == (rate == 120 ? 60 : 120) }
    guard let peer = peers.first else { throw PairError.noPeer }
    guard peers.count == 1 else { throw PairError.ambiguous(peers.map(\.id).sorted()) }
    let reverse = unique.values.filter { $0.fixedRate == rate }.map(\.id).sorted()
    guard reverse == [current.id] else { throw PairError.reverseMismatch(reverse) }
    return peer
}
