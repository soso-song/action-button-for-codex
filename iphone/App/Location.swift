import CoreLocation
import MapKit

/// Where a question was asked. It is sent once with the recording and not kept on the iPhone.
struct Place: Encodable, Equatable {
    let latitude: Double
    let longitude: Double
    let accuracy: Int
    var address: String?

    init?(_ fix: CLLocation, now: Date = Date()) {
        guard (-5...25).contains(now.timeIntervalSince(fix.timestamp)), CLLocationCoordinate2DIsValid(fix.coordinate),
              fix.horizontalAccuracy.isFinite, (0...5000).contains(fix.horizontalAccuracy) else { return nil }
        latitude = (fix.coordinate.latitude * 100_000).rounded() / 100_000
        longitude = (fix.coordinate.longitude * 100_000).rounded() / 100_000
        accuracy = max(1, Int(fix.horizontalAccuracy.rounded(.up)))
    }
}

/// Takes one location fix per question, while the person talks. Off until someone turns it on.
@MainActor final class PlaceFinder: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = PlaceFinder()
    static let key = "place"
    @Published private(set) var status = CLAuthorizationStatus.notDetermined
    private lazy var manager: CLLocationManager = {
        let manager = CLLocationManager()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        return manager
    }()
    private var place: Place?
    private var search = UUID()
    private var looking = false
    var allowed: Bool { status == .authorizedWhenInUse || status == .authorizedAlways }

    func askPermission() {
        status = manager.authorizationStatus
        if status == .notDetermined { manager.requestWhenInUseAuthorization() }
    }

    func start() {
        stop()
        guard UserDefaults.standard.bool(forKey: Self.key) else { return }
        status = manager.authorizationStatus
        guard allowed else { return }
        looking = true
        manager.startUpdatingLocation()
    }

    func finish(send: Bool) -> Place? {
        defer { stop() }
        guard send, looking else { return nil }
        return place ?? manager.location.flatMap { Place($0) }
    }

    private func stop() {
        if looking { manager.stopUpdatingLocation() }
        looking = false
        search = UUID()
        place = nil
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.status = self.manager.authorizationStatus }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            guard self.looking, self.place == nil, let fix = locations.last, let place = Place(fix) else { return }
            self.manager.stopUpdatingLocation()
            self.place = place
            guard place.accuracy <= 100, let request = MKReverseGeocodingRequest(location: fix) else { return }
            let search = self.search
            let address = try? await request.mapItems.first?.address?.fullAddress
            guard self.search == search, let address else { return }
            self.place?.address = String(address.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(160))
        }
    }
}
