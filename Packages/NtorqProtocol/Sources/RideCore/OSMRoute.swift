import Foundation
import NtorqProtocol

/// A route in a form both Apple Maps and OpenStreetMap routing can produce.
public struct RoutePlan: Equatable, Sendable {
    public struct Step: Equatable, Sendable {
        /// English instruction, phrased so `Maneuver` can read it ("Turn right onto Durbar Marg").
        public var instruction: String
        /// Where the manoeuvre happens.
        public var latitude: Double
        public var longitude: Double
        /// Metres from this manoeuvre to the next one.
        public var distance: Double
        /// Side roads on the turn's side passed in the last stretch before this turn
        /// (1 means "take the 2nd left"). 0 when unknown (Apple routes).
        public var roadsBefore: Int

        public init(instruction: String, latitude: Double, longitude: Double, distance: Double, roadsBefore: Int = 0) {
            self.instruction = instruction
            self.latitude = latitude
            self.longitude = longitude
            self.distance = distance
            self.roadsBefore = roadsBefore
        }
    }

    public var steps: [Step]
    /// The whole route line as (latitude, longitude).
    public var coordinates: [(latitude: Double, longitude: Double)]
    public var distance: Double
    public var expectedTravelTime: Double
    public var source: String

    public init(steps: [Step], coordinates: [(latitude: Double, longitude: Double)], distance: Double,
                expectedTravelTime: Double, source: String) {
        self.steps = steps
        self.coordinates = coordinates
        self.distance = distance
        self.expectedTravelTime = expectedTravelTime
        self.source = source
    }

    public static func == (a: RoutePlan, b: RoutePlan) -> Bool {
        a.steps == b.steps && a.distance == b.distance && a.expectedTravelTime == b.expectedTravelTime
            && a.source == b.source && a.coordinates.count == b.coordinates.count
    }
}

/// Reads an OSRM `route` response (OpenStreetMap routing, e.g. routing.openstreetmap.de) and
/// turns it into dashboard-friendly steps. Road names that only change name are merged into
/// the step before, so every step is a real decision point.
public enum OSMRoute {

    struct Response: Decodable {
        let code: String
        let routes: [Route]?
        let message: String?
    }
    struct Route: Decodable {
        let distance: Double
        let duration: Double
        let geometry: Geometry
        let legs: [Leg]
    }
    struct Geometry: Decodable { let coordinates: [[Double]] }
    struct Leg: Decodable { let steps: [Step] }
    struct Step: Decodable {
        let distance: Double
        let name: String?
        let ref: String?
        let maneuver: Maneuver
        let intersections: [Intersection]?
    }
    struct Intersection: Decodable {
        let location: [Double]
        let bearings: [Int]
        let entry: [Bool]?
        let inIndex: Int?
        let outIndex: Int?
        enum CodingKeys: String, CodingKey {
            case location, bearings, entry
            case inIndex = "in", outIndex = "out"
        }

        /// Is there a road you could turn into on this side (not the one you came from or leave by)?
        func hasRoad(onLeft left: Bool) -> Bool {
            guard let inIndex, inIndex < bearings.count else { return false }
            let heading = (bearings[inIndex] + 180) % 360
            for (i, b) in bearings.enumerated() where i != inIndex && i != outIndex {
                if let entry, i < entry.count, !entry[i] { continue }
                let rel = (b - heading + 720) % 360
                if left ? (210...330).contains(rel) : (30...150).contains(rel) { return true }
            }
            return false
        }
    }
    struct Maneuver: Decodable {
        let type: String
        let modifier: String?
        let exit: Int?
        let location: [Double]
    }

    public enum Failure: Error, Equatable {
        case noRoute(String)
    }

    /// - Parameter latinize: turns a road name into Latin letters (the dashboard shows A–Z only).
    public static func parse(_ data: Data, latinize: (String) -> String = { $0 }) throws -> RoutePlan {
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard response.code == "Ok", let route = response.routes?.first else {
            throw Failure.noRoute(response.message ?? response.code)
        }
        var steps: [RoutePlan.Step] = []
        var junctions: [Intersection] = []     // every junction along the route, in order
        var startJunction: [Int] = []          // index in `junctions` where each kept step's manoeuvre is
        for s in route.legs.flatMap(\.steps) {
            defer { junctions += s.intersections ?? [] }
            let road = roadName(s, latinize: latinize)
            guard let text = instruction(s.maneuver, road: road) else {
                // Not a decision point: its distance belongs to the step before.
                if !steps.isEmpty { steps[steps.count - 1].distance += s.distance }
                continue
            }
            guard s.maneuver.location.count == 2 else { continue }
            startJunction.append(junctions.count)
            steps.append(RoutePlan.Step(instruction: text, latitude: s.maneuver.location[1],
                                        longitude: s.maneuver.location[0], distance: s.distance))
        }
        for i in steps.indices.dropFirst() {
            steps[i].roadsBefore = roadsBefore(steps[i], between: junctions,
                                               from: startJunction[i - 1] + 1, to: startJunction[i])
        }
        let coords = route.geometry.coordinates.compactMap { $0.count == 2 ? (latitude: $0[1], longitude: $0[0]) : nil }
        return RoutePlan(steps: steps, coordinates: coords, distance: route.distance,
                         expectedTravelTime: route.duration, source: "OpenStreetMap")
    }

    /// Only junctions this close before a turn are counted: further back, "the 3rd left" stops helping.
    static let countWithinMeters = 250.0

    /// Side roads on the turn's side passed in the last `countWithinMeters` before it.
    static func roadsBefore(_ step: RoutePlan.Step, between junctions: [Intersection], from: Int, to: Int) -> Int {
        let arrow = NtorqProtocol.Maneuver.arrow(for: step.instruction)
        let left: Bool
        switch arrow {
        case .left, .sharpLeft: left = true
        case .right, .sharpRight: left = false
        default: return 0
        }
        guard from < to, to <= junctions.count else { return 0 }
        var count = 0
        for j in junctions[from..<to] where j.location.count == 2 {
            let d = Geo.distance(j.location[1], j.location[0], step.latitude, step.longitude)
            if d > 15, d <= countWithinMeters, j.hasRoad(onLeft: left) { count += 1 }
        }
        return count > 3 ? 0 : count      // lots of tiny lanes: counting would confuse more than help
    }

    static func roadName(_ s: Step, latinize: (String) -> String) -> String {
        let name = (s.name ?? "").trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { return latinize(name) }
        return (s.ref ?? "").trimmingCharacters(in: .whitespaces)
    }

    /// English instruction for one manoeuvre, or nil when it isn't a decision point.
    static func instruction(_ m: Maneuver, road: String) -> String? {
        let onto = road.isEmpty ? "" : " onto \(road)"
        let mod = m.modifier ?? "straight"
        switch m.type {
        case "depart":
            return road.isEmpty ? "Start" : "Start on \(road)"
        case "arrive":
            return "Arrive at your destination"
        case "new name", "notification", "exit roundabout", "exit rotary", "use lane":
            return nil
        case "continue":
            if mod == "straight" { return nil }
            return phrase(mod) + onto
        case "roundabout", "rotary":
            if let exit = m.exit, exit > 0 { return "At the roundabout, take the \(ordinal(exit)) exit\(onto)" }
            return "Enter the roundabout\(onto)"
        case "roundabout turn":
            return "At the roundabout, " + phrase(mod).lowercased() + onto
        case "fork":
            return (mod.contains("left") ? "Keep left" : mod.contains("right") ? "Keep right" : "Continue straight") + onto
        case "merge":
            return "Merge " + (mod.contains("left") ? "left" : mod.contains("right") ? "right" : "") + onto
        default:   // turn, end of road, on ramp, off ramp
            return phrase(mod) + onto
        }
    }

    static func phrase(_ modifier: String) -> String {
        switch modifier {
        case "uturn": return "Make a U-turn"
        case "sharp left": return "Turn sharp left"
        case "sharp right": return "Turn sharp right"
        case "slight left": return "Keep left"
        case "slight right": return "Keep right"
        case "left": return "Turn left"
        case "right": return "Turn right"
        default: return "Continue straight"
        }
    }

    static func ordinal(_ n: Int) -> String {
        switch n {
        case 1: return "1st"
        case 2: return "2nd"
        case 3: return "3rd"
        default: return "\(n)th"
        }
    }
}
