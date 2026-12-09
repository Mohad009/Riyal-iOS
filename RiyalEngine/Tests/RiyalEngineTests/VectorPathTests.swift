import Testing
@testable import RiyalEngine

/// Android path data read into absolute commands, and every currency sign Android draws.
@Suite struct VectorPathTests {

    @Test func relativeCommandsBecomeAbsolute() throws {
        let p = try VectorPath("M10,20 l5,0 h5 v-10 c1,1 2,2 3,3 z m1,1 L0,0", width: 100, height: 100)
        let want: [VectorPath.Command] = [.move(10, 20), .line(15, 20), .line(20, 20), .line(20, 10),
                               .cubic(21, 11, 22, 12, 23, 13), .close, .move(11, 21), .line(0, 0)]
        #expect(p.commands == want)
    }

    @Test func numbersPackedTightlyAreSplitAsAndroidSplitsThem() throws {
        // "-.63-49.2" is two numbers; ".5.5" is two; an exponent stays with its number.
        let p = try VectorPath("M1-.63L.5.5 1e1,2E-1", width: 10, height: 10)
        let want: [VectorPath.Command] = [.move(1, -0.63), .line(0.5, 0.5), .line(10, 0.2)]
        #expect(p.commands == want)
    }

    @Test func pairsAfterAMoveAreLinesAndSmoothCurvesMirrorTheirControl() throws {
        let p = try VectorPath("m0,0 10,0 0,10 S20,20 30,10 Q40,0 50,10 T70,10", width: 100, height: 100)
        let want: [VectorPath.Command] = [.move(0, 0), .line(10, 0), .line(10, 10), .cubic(10, 10, 20, 20, 30, 10),
                               .quad(40, 0, 50, 10), .quad(60, 20, 70, 10)]
        #expect(p.commands == want)
    }

    @Test func aGroupsTranslationMovesEveryPoint() throws {
        let p = try VectorPath("M0,0 Q1,1 2,2", width: 10, height: 10, translateX: 3, translateY: -1)
        let want: [VectorPath.Command] = [.move(3, -1), .quad(4, 0, 5, 1)]
        #expect(p.commands == want)
    }

    @Test func whatItCannotDrawItSays() {
        #expect(throws: VectorPath.Problem.unsupported("A")) { try VectorPath("M0,0 A1,1 0 0 1 2,2", width: 1, height: 1) }
        #expect(throws: VectorPath.Problem.badNumber(at: 3)) { try VectorPath("M0,x", width: 1, height: 1) }
    }

    @Test func everySignCurrenciesNamesHasAPathInsideItsViewport() throws {
        let named = Currencies.all.compactMap(\.symbol)
        #expect(!named.isEmpty)
        for name in named {
            let p = try #require(SignPaths.all[name], "\(name)")
            let b = p.bounds
            // A hair of slack for control points that pull just past the edge.
            let w: Double = p.viewportWidth + 2, h: Double = p.viewportHeight + 2
            #expect(b.minX >= -2, "\(name)")
            #expect(b.minY >= -2, "\(name)")
            #expect(b.maxX <= w, "\(name): \(b.maxX) in \(p.viewportWidth)")
            #expect(b.maxY <= h, "\(name): \(b.maxY) in \(p.viewportHeight)")
            #expect(p.commands.count > 3)
        }
    }

    @Test func theRialSignIsTheShapeAndroidDraws() throws {
        let rial = try #require(SignPaths.all["ic_cur_omr"])
        #expect(rial.viewportWidth == 741.36)
        #expect(rial.viewportHeight == 415.06)
        #expect(rial.commands.first == .move(259.9, 219.89))
        #expect(rial.commands.last == .close)
        // Its aspect is the one Currencies lays text out with.
        let omr = try #require(Currencies.all.first { $0.code == "OMR" })
        let aspect: Double = rial.viewportWidth / rial.viewportHeight
        #expect(abs(aspect - omr.symbolAspect) < 0.01)
    }
}
