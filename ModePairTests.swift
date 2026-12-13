@main struct ModePairTests {
    static func main() throws {
        let a = ModeSpec(id:136, width:1920, height:1080, pixelWidth:3840, pixelHeight:2160, hz:120, flags:0x02000007, usable:true)
        var b = a; b.id = 139; b.hz = 60; b.flags ^= ModeSpec.defaultFlag
        var tests = 0
        func match(_ m: ModeSpec, _ list: [ModeSpec], _ expected: ModeSpec) throws {
            let result = try selectPeer(current:m,modes:list)
            precondition(result == expected); tests += 1
        }
        func reject(_ m: ModeSpec, _ list: [ModeSpec], _ reason: PairError) throws {
            do { _ = try selectPeer(current:m,modes:list); fatalError("accepted \(list)") }
            catch let e as PairError { precondition(e == reason, "\(e) expected \(reason)"); tests += 1 }
        }
        try match(a,[a,b],b); try match(b,[a,b],a)
        var c = a, d = b; c.id = 9823; d.id = 12
        try match(c,[d,c,d,c],d); try match(d,[c,d],c)
        try reject(a,[c,d],.missingCurrent)
        try reject(a,[a,a],.noPeer)
        try reject(a,[a,b,d],.ambiguous([12,139]))
        try reject(a,[a,b,c],.reverseMismatch([136,9823]))
        var bad = a; bad.width = 1600
        try reject(a,[bad,b],.changedCurrent)
        try reject(a,[a,bad,b],.conflictingID(a.id))
        try reject(bad,[bad,c,d],.unsupported)
        var vrr = a; vrr.id = 137; vrr.flags ^= ModeSpec.defaultFlag
        try match(a,[vrr,b,a],b); try match(b,[a,vrr,b],a)
        try reject(vrr,[vrr,a,b],.unsupported)
        try reject(b,[vrr,b],.noPeer)
        try reject(a,[vrr,a],.noPeer)
        for rate in [119.88,120,59.94,0,Double.infinity] {
            bad = b; bad.hz = rate
            try reject(a,[a,bad],.noPeer)
        }
        for field in [\ModeSpec.width, \.height, \.pixelWidth, \.pixelHeight] {
            bad = b; bad[keyPath:field] += 1
            try reject(a,[bad,a],.noPeer)
        }
        for mask: UInt32 in [1,2,4,0x40,0x800,0x10000,0x02000000] {
            bad = b; bad.flags ^= mask
            try reject(a,[a,bad],.noPeer)
        }
        bad = b; bad.usable = false
        try reject(a,[a,bad],.noPeer)
        c.hz = 120.0009; d.hz = 59.99
        try reject(c,[c,d],.noPeer)
        print("PASS: \(tests) mode selection checks")
    }
}
