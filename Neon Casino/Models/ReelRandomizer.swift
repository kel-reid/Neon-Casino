//
//  ReelRandomizer.swift
//  Neon Casino
//
//  Created by Kelvin Reid on 8/19/25.

//
//  How it works:
//  - Each reel (left/middle/right) has an ordered array of symbols. Symbols appear
//    multiple times on a strip to weight their probability (more entries = more likely).
//  - On spin, we draw a secure random stop index per reel and take the three symbols starting at
//    that stop (wrapping around) as the top/middle/bottom for that reel.
//  - The three reels form a 3x3 grid by placing each reel's top/middle/bottom into the left,
//    middle, and right columns respectively. The UI then evaluates rows/columns/diagonals for wins.
//  - Default strips are built from per-symbol weights and securely shuffled using
//    cryptographically secure random number generation via SecRandomCopyBytes.

import Foundation
import Security

/// Cryptographically secure random number generator for gambling applications
struct SecureRandomNumberGenerator: RandomNumberGenerator {
    private var systemRNG = SystemRandomNumberGenerator()
    
    mutating func next() -> UInt64 {
        var bytes: [UInt8] = Array(repeating: 0, count: MemoryLayout<UInt64>.size)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else {
            // Fallback to system random if secure random fails
            return systemRNG.next()
        }
        return bytes.withUnsafeBytes { $0.load(as: UInt64.self) }
    }
}

struct ReelRandomizer {
    // Three physical/virtual reel strips, left to right
    let reelStrips: [[SymbolImages]]

    /// A jackpot hits once in this many spins on average. `nil` turns the jackpot draw off.
    static let defaultJackpotOdds = 500_000

    /// The jackpot has its own draw: each strip holds too few win symbols to show nine of them.
    let jackpotOdds: Int?

    init(reelStrips: [[SymbolImages]] = ReelRandomizer.defaultStrips, jackpotOdds: Int? = nil) {
        self.reelStrips = reelStrips
        self.jackpotOdds = jackpotOdds
    }

    // Symbol counts on each strip: higher number = more frequent.
    // Every symbol must appear, or its prize can never be won.
    // With these counts, line wins return about 89% of the amount bet on average.
    static let symbolWeights: [SymbolImages: Int] = [
        .winSymbol: 1,
        .moneySymbol: 4,
        .sevenSymbol: 4,
        .barSymbol: 5,
        .jewelSymbol: 2,
        .crownSymbol: 2,
        .spadeSymbol: 2, .clubSymbol: 2, .diamondSymbol: 2, .heartSymbol: 2,
        .starSymbol: 2, .cloverSymbol: 2, .horseshoeSymbol: 2, .bellSymbol: 2,
        .cherrySymbol: 7, .fruitSymbol: 7, .grapesSymbol: 7,
        .lemonSymbol: 7, .strawberrySymbol: 7, .watermelonSymbol: 7,
        .questionSymbol: 3
    ]

    /// These sit on each strip once as a run of three, so a whole reel can show them.
    static let stackedSymbols: [SymbolImages] = [
        .cherrySymbol, .fruitSymbol, .grapesSymbol, .lemonSymbol, .strawberrySymbol, .watermelonSymbol
    ]

    /// How many of the strip's stops show one symbol three times
    static func tripleStops(in strip: [SymbolImages]) -> Int {
        strip.indices.filter { i in
            strip[i] == strip[(i + 1) % strip.count] && strip[i] == strip[(i + 2) % strip.count]
        }.count
    }

    // Three strips with the same symbol counts, each shuffled separately.
    static let defaultStrips: [[SymbolImages]] = {
        func buildWeightedStrip() -> [SymbolImages] {
            // Each token is a single symbol or a stacked run of three
            var tokens: [[SymbolImages]] = []
            for (sym, count) in ReelRandomizer.symbolWeights {
                var singles = count
                if ReelRandomizer.stackedSymbols.contains(sym) {
                    tokens.append([sym, sym, sym])
                    singles -= 3
                }
                tokens += Array(repeating: [sym], count: singles)
            }

            // Shuffle using cryptographically secure random number generator.
            // Reshuffle if chance neighbors formed another run, so the odds are the same on every launch.
            var secureRNG = SecureRandomNumberGenerator()
            var strip: [SymbolImages]
            repeat {
                strip = tokens.shuffled(using: &secureRNG).flatMap { $0 }
            } while ReelRandomizer.tripleStops(in: strip) != ReelRandomizer.stackedSymbols.count
            return strip
        }

        return [buildWeightedStrip(), buildWeightedStrip(), buildWeightedStrip()]
    }()

    // Returns a 9-length array of symbol indexes (into `symbols`), row-major order.
    // Mapping columns: left(0,3,6), middle(1,4,7), right(2,5,8)
    func spin(symbols: [SymbolImages]) -> [Int] {
        var grid = Array(repeating: 0, count: 9)
        var secureRNG = SecureRandomNumberGenerator()
        
        // Create symbol-to-index mapping once for O(1) lookups
        let symbolToIndex = Dictionary(uniqueKeysWithValues: symbols.enumerated().map { ($0.element, $0.offset) })
        
        if let odds = jackpotOdds,
           let winIndex = symbolToIndex[.winSymbol],
           Int.random(in: 0..<odds, using: &secureRNG) == 0 {
            return Array(repeating: winIndex, count: 9)
        }

        for (reelIndex, strip) in reelStrips.enumerated() {
            guard !strip.isEmpty else { continue }
            let stop = Int.random(in: 0..<strip.count, using: &secureRNG)
            // Top/Mid/Bottom symbols for this reel (wrap around)
            let top = strip[stop]
            let mid = strip[(stop + 1) % strip.count]
            let bot = strip[(stop + 2) % strip.count]

            func map(_ sym: SymbolImages) -> Int {
                guard let index = symbolToIndex[sym] else {
                    // This should never happen if reel strips only contain symbols from the symbols array
                    #if DEBUG
                    fatalError("Symbol \(sym) not found in symbols array. Check reel strip configuration.")
                    #else
                    // In release builds, log the error and return a safe fallback
                    print("ERROR: Symbol \(sym) not found in symbols array. Using fallback index 0.")
                    return 0
                    #endif
                }
                return index
            }

            // Assign symbols to grid using pattern: reelIndex, reelIndex + 3, reelIndex + 6
            grid[reelIndex] = map(top)     // top row
            grid[reelIndex + 3] = map(mid) // middle row
            grid[reelIndex + 6] = map(bot) // bottom row
        }
        return grid
    }
}


