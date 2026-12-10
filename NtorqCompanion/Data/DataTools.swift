import CoreTransferable
import Foundation
import RideCore
import SwiftData
import UniformTypeIdentifiers

/// A CSV file for the share sheet.
struct CSVFile: Transferable {
    let name: String
    let text: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { file in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(file.name)
            try Data(file.text.utf8).write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}

/// Export, retention and deletion: the privacy controls.
enum DataTools {

    static func ridesCSV(_ rides: [Ride]) -> CSVFile {
        let iso = ISO8601DateFormatter()
        var lines = ["started,ended,distance_km,duration_min,moving_min,avg_kph,max_kph,start_lat,start_lon,end_lat,end_lon,source,note"]
        for r in rides.sorted(by: { $0.startedAt < $1.startedAt }) {
            lines.append([
                iso.string(from: r.startedAt), r.endedAt.map(iso.string) ?? "",
                fmt(r.distanceKm, 2), fmt(r.durationSeconds / 60, 1), fmt(r.movingSeconds / 60, 1),
                fmt(r.averageSpeedKph, 1), fmt(r.maxSpeedKph, 1),
                r.startLatitude.map { fmt($0, 6) } ?? "", r.startLongitude.map { fmt($0, 6) } ?? "",
                r.endLatitude.map { fmt($0, 6) } ?? "", r.endLongitude.map { fmt($0, 6) } ?? "",
                r.sourceRaw, quote(r.note),
            ].joined(separator: ","))
        }
        return CSVFile(name: "ntorq-rides.csv", text: lines.joined(separator: "\n"))
    }

    static func fuelCSV(_ entries: [FuelEntry]) -> CSVFile {
        let iso = ISO8601DateFormatter()
        var lines = ["date,litres,price_per_litre,total,odometer_km,full_tank,note"]
        for e in entries.sorted(by: { $0.date < $1.date }) {
            lines.append([iso.string(from: e.date), fmt(e.litres, 2), "\(e.pricePerLitre)", "\(e.totalCost)",
                          fmt(e.odometerKm, 1), e.isFullTank ? "yes" : "no", quote(e.note)].joined(separator: ","))
        }
        return CSVFile(name: "ntorq-fuel.csv", text: lines.joined(separator: "\n"))
    }

    static func serviceCSV(_ records: [MaintenanceRecord], _ expenses: [Expense]) -> CSVFile {
        let iso = ISO8601DateFormatter()
        var lines = ["date,type,item,odometer_km,cost,notes"]
        for r in records.sorted(by: { $0.date < $1.date }) {
            lines.append([iso.string(from: r.date), "service", quote(r.kindRaw), r.odometerKm.map { fmt($0, 0) } ?? "",
                          "\(r.cost)", quote(r.notes)].joined(separator: ","))
        }
        for e in expenses.sorted(by: { $0.date < $1.date }) {
            lines.append([iso.string(from: e.date), "expense", quote(e.categoryRaw), "", "\(e.amount)", quote(e.note)].joined(separator: ","))
        }
        return CSVFile(name: "ntorq-service-expenses.csv", text: lines.joined(separator: "\n"))
    }

    static func awayCSV(_ uses: [AwayUse]) -> CSVFile {
        let iso = ISO8601DateFormatter()
        var lines = ["from,to,extra_km,trip_reset,fuel_bars_used,moved_m,phone_ride_km,by_others,details"]
        for u in uses.sorted(by: { $0.from < $1.from }) {
            lines.append([iso.string(from: u.from), iso.string(from: u.to), u.distanceKm.map { fmt($0, 1) } ?? "",
                          u.tripReset ? "yes" : "no", "\(u.fuelBarsUsed)", u.movedMeters.map { fmt($0, 0) } ?? "",
                          fmt(u.phoneRideKm, 1), u.byOthers ? "yes" : "no", quote(u.reasons)].joined(separator: ","))
        }
        return CSVFile(name: "ntorq-used-while-away.csv", text: lines.joined(separator: "\n"))
    }

    /// Removes GPS routes older than `months` (totals stay). 0 = keep forever.
    static func applyRetention(months: Int, context: ModelContext) {
        guard months > 0, let cutoff = Calendar.current.date(byAdding: .month, value: -months, to: Date()) else { return }
        let old = ((try? context.fetch(FetchDescriptor<Ride>(predicate: #Predicate { $0.startedAt < cutoff }))) ?? [])
            .filter { $0.track != nil }
        old.forEach { $0.track = nil }
        if !old.isEmpty { try? context.save() }
    }

    /// Deletes every GPS route and start/end place, keeping distances and times.
    static func deleteLocationHistory(context: ModelContext, parking: ParkingTracker) {
        for r in (try? context.fetch(FetchDescriptor<Ride>())) ?? [] {
            r.track = nil
            r.startLatitude = nil; r.startLongitude = nil
            r.endLatitude = nil; r.endLongitude = nil
        }
        for u in (try? context.fetch(FetchDescriptor<AwayUse>())) ?? [] {
            u.parkedLatitude = nil; u.parkedLongitude = nil
            u.foundLatitude = nil; u.foundLongitude = nil
        }
        try? context.save()
        parking.clear()
    }

    static func deleteEverything(context: ModelContext, parking: ParkingTracker, inbox: Inbox) {
        try? context.delete(model: Ride.self)
        try? context.delete(model: FuelEntry.self)
        try? context.delete(model: MaintenanceRecord.self)
        try? context.delete(model: Expense.self)
        try? context.delete(model: AwayUse.self)
        try? context.save()
        parking.clear()
        inbox.clear()
    }

    private static func fmt(_ v: Double, _ digits: Int) -> String { String(format: "%.\(digits)f", v) }

    /// CSV-safe text: quoted, inner quotes doubled.
    private static func quote(_ s: String) -> String {
        s.isEmpty ? "" : "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
