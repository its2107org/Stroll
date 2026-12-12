import CoreLocation
import Foundation

/// Works out the quickest order to visit a set of places on foot.
enum RouteSolver {
    /// Manhattan's street grid runs about 29° east of true north.
    static let gridAngle = 29.0 * Double.pi / 180
    /// Metres walked per minute at an easy city pace.
    static let metresPerMinute = 80.0

    /// A quick walking-distance guess (metres) that follows the street grid rather than a straight line.
    static func gridMetres(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let latMid = (a.latitude + b.latitude) / 2 * Double.pi / 180
        let dy = (b.latitude - a.latitude) * 111_320
        let dx = (b.longitude - a.longitude) * 111_320 * cos(latMid)
        let along = dx * sin(gridAngle) + dy * cos(gridAngle)
        let across = dx * cos(gridAngle) - dy * sin(gridAngle)
        return abs(along) + abs(across)
    }

    static func gridMinutes(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        gridMetres(a, b) / metresPerMinute
    }

    /// The best order for points 1...n, starting at point 0 (cost[i][j] = time from i to j).
    static func bestOrder(cost: [[Double]], returnToStart: Bool) -> [Int] {
        let n = cost.count - 1
        guard n > 1 else { return n == 1 ? [1] : [] }
        if n <= 12 { return heldKarp(cost: cost, returnToStart: returnToStart) }
        return improve(nearestNeighbour(cost: cost), cost: cost, returnToStart: returnToStart)
    }

    static func totalCost(_ order: [Int], cost: [[Double]], returnToStart: Bool) -> Double {
        var total = 0.0
        var at = 0
        for next in order {
            total += cost[at][next]
            at = next
        }
        if returnToStart { total += cost[at][0] }
        return total
    }

    /// Exact answer for up to a dozen stops.
    private static func heldKarp(cost: [[Double]], returnToStart: Bool) -> [Int] {
        let n = cost.count - 1
        let full = (1 << n) - 1
        var best = [[Double]](repeating: [Double](repeating: .infinity, count: n), count: 1 << n)
        var parent = [[Int]](repeating: [Int](repeating: -1, count: n), count: 1 << n)
        for j in 0..<n { best[1 << j][j] = cost[0][j + 1] }
        for mask in 1...full {
            for j in 0..<n where mask & (1 << j) != 0 {
                let here = best[mask][j]
                guard here < .infinity else { continue }
                for k in 0..<n where mask & (1 << k) == 0 {
                    let next = mask | (1 << k)
                    let value = here + cost[j + 1][k + 1]
                    if value < best[next][k] {
                        best[next][k] = value
                        parent[next][k] = j
                    }
                }
            }
        }
        var last = 0
        var lastValue = Double.infinity
        for j in 0..<n {
            let value = best[full][j] + (returnToStart ? cost[j + 1][0] : 0)
            if value < lastValue {
                lastValue = value
                last = j
            }
        }
        var order: [Int] = []
        var mask = full
        var j = last
        while j >= 0 {
            order.append(j + 1)
            let previous = parent[mask][j]
            mask &= ~(1 << j)
            j = previous
        }
        return order.reversed()
    }

    private static func nearestNeighbour(cost: [[Double]]) -> [Int] {
        var left = Set(1..<cost.count)
        var at = 0
        var order: [Int] = []
        while let next = left.min(by: { cost[at][$0] < cost[at][$1] }) {
            order.append(next)
            left.remove(next)
            at = next
        }
        return order
    }

    /// Untangles crossings until nothing gets shorter.
    private static func improve(_ start: [Int], cost: [[Double]], returnToStart: Bool) -> [Int] {
        var order = start
        var bestTotal = totalCost(order, cost: cost, returnToStart: returnToStart)
        var better = true
        while better {
            better = false
            for i in 0..<(order.count - 1) {
                for k in (i + 1)..<order.count {
                    var candidate = order
                    candidate[i...k].reverse()
                    let total = totalCost(candidate, cost: cost, returnToStart: returnToStart)
                    if total + 0.001 < bestTotal {
                        order = candidate
                        bestTotal = total
                        better = true
                    }
                }
            }
        }
        return order
    }
}
