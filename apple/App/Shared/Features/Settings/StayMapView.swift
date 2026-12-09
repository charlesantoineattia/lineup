import HubCore
import HubDesign
import MapKit
import SwiftUI
#if os(iOS)
import UIKit
private typealias PlatformColor = UIColor
#else
import AppKit
private typealias PlatformColor = NSColor
#endif

/// The stays of « Mes positions » on an MKMapView: SwiftUI's `Map` has no clustering, and a
/// month at home or at the office is hundreds of stays at one spot. Stays close together on
/// screen merge into one marker with their number of positions, and come apart as the map
/// zooms in; a line joins them in order; the last one stands apart and never merges.
/// Annotations are added and removed by difference as pages arrive, never all redrawn.
@MainActor
struct StayMapView {
    /// Oldest first.
    let stays: [LocationStay]
    let lastID: LocationStay.ID?
    /// Bumped to fit the map to every stay (a new period, its first page).
    let fitToken: Int
    /// Bumped with `focus` to centre the map on that stay.
    let focus: LocationStay?
    let focusToken: Int
    let select: @MainActor (LocationStay.ID) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(select: select)
    }

    private func makeMap(_ coordinator: Coordinator) -> MKMapView {
        let map = MKMapView()
        map.delegate = coordinator
        map.showsCompass = true
        map.showsScale = true
        return map
    }

    private func updateMap(_ map: MKMapView, _ coordinator: Coordinator) {
        coordinator.select = select
        coordinator.show(stays, lastID: lastID, on: map)
        if coordinator.fitToken != fitToken, !stays.isEmpty {
            coordinator.fitToken = fitToken
            map.showAnnotations(map.annotations, animated: false)
        }
        if coordinator.focusToken != focusToken, let focus {
            coordinator.focusToken = focusToken
            coordinator.centre(on: focus, in: map)
        }
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate {
        var select: @MainActor (LocationStay.ID) -> Void
        var fitToken = 0
        var focusToken = 0
        private var shown: [LocationStay.ID: StayAnnotation] = [:]
        private var line: MKPolyline?
        private var lineIDs: [LocationStay.ID] = []

        init(select: @escaping @MainActor (LocationStay.ID) -> Void) {
            self.select = select
        }

        /// A move has no marker of its own: the line follows its path instead.
        func show(_ all: [LocationStay], lastID: LocationStay.ID?, on map: MKMapView) {
            let stays = all.filter { !$0.isMove }
            var wanted: [LocationStay.ID: LocationStay] = [:]
            for stay in stays { wanted[stay.id] = stay }
            let gone = shown.filter { id, annotation in
                wanted[id] == nil || annotation.isLast != (id == lastID) || annotation.stay != wanted[id]
            }
            if !gone.isEmpty {
                map.removeAnnotations(Array(gone.values))
                for id in gone.keys { shown[id] = nil }
            }
            let added = stays.filter { shown[$0.id] == nil }.map { StayAnnotation($0, isLast: $0.id == lastID) }
            if !added.isEmpty {
                for annotation in added { shown[annotation.stay.id] = annotation }
                map.addAnnotations(added)
            }
            let ids = all.map(\.id)
            if ids != lineIDs {
                lineIDs = ids
                if let line { map.removeOverlay(line) }
                line = nil
                var points = all.flatMap { Self.points(of: $0) }
                if points.count > 1 {
                    let path = MKPolyline(coordinates: &points, count: points.count)
                    map.addOverlay(path, level: .aboveRoads)
                    line = path
                }
            }
        }

        static func points(of stay: LocationStay) -> [CLLocationCoordinate2D] {
            if stay.isMove, let path = stay.path, !path.isEmpty {
                return path.compactMap { $0.count == 2 ? CLLocationCoordinate2D(latitude: $0[0], longitude: $0[1]) : nil }
            }
            return [CLLocationCoordinate2D(latitude: stay.latitude, longitude: stay.longitude)]
        }

        func centre(on stay: LocationStay, in map: MKMapView) {
            let span = max((stay.accuracyM ?? 0) * 4, 600)
            let centre = CLLocationCoordinate2D(latitude: stay.latitude, longitude: stay.longitude)
            map.setRegion(MKCoordinateRegion(center: centre, latitudinalMeters: span, longitudinalMeters: span), animated: true)
            if let annotation = shown[stay.id] {
                map.selectAnnotation(annotation, animated: true)
            }
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
            if let cluster = annotation as? MKClusterAnnotation {
                let view = marker(mapView, "cluster", for: cluster)
                let positions = cluster.memberAnnotations.compactMap { ($0 as? StayAnnotation)?.stay.count }.reduce(0, +)
                view.glyphText = Self.short(positions)
                view.glyphImage = nil
                view.markerTintColor = PlatformColor(Color.hub.tint).withAlphaComponent(0.85)
                view.displayPriority = .defaultHigh
                return view
            }
            guard let stay = annotation as? StayAnnotation else { return nil }
            let view = marker(mapView, stay.isLast ? "last" : "stay", for: stay)
            view.clusteringIdentifier = stay.isLast ? nil : "stay"
            view.displayPriority = stay.isLast ? .required : .defaultLow
            view.titleVisibility = .adaptive
            view.subtitleVisibility = .hidden
            if stay.isLast {
                view.glyphText = nil
                #if os(iOS)
                view.glyphImage = UIImage(systemName: "location.fill")
                #else
                view.glyphImage = NSImage(systemSymbolName: "location.fill", accessibilityDescription: nil)
                #endif
                view.markerTintColor = PlatformColor(Color.hub.tint)
            } else {
                view.glyphImage = nil
                view.glyphText = Self.short(stay.stay.count)
                view.markerTintColor = PlatformColor.systemGray
            }
            return view
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let renderer = MKPolylineRenderer(polyline: line)
            renderer.strokeColor = PlatformColor(Color.hub.tint).withAlphaComponent(0.5)
            renderer.lineWidth = 3
            return renderer
        }

        #if os(iOS)
        func mapView(_ mapView: MKMapView, didSelect annotation: any MKAnnotation) {
            if let stay = annotation as? StayAnnotation { select(stay.stay.id) }
        }
        #else
        func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            if let stay = view.annotation as? StayAnnotation { select(stay.stay.id) }
        }
        #endif

        private func marker(_ map: MKMapView, _ identifier: String, for annotation: any MKAnnotation) -> MKMarkerAnnotationView {
            if let view = map.dequeueReusableAnnotationView(withIdentifier: identifier) as? MKMarkerAnnotationView {
                view.annotation = annotation
                return view
            }
            return MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: identifier)
        }

        /// « 7 », « 512 », « 1,2k »: what fits in a marker.
        static func short(_ count: Int) -> String {
            if count < 1000 { return "\(count)" }
            return "\((Double(count) / 1000).formatted(.number.precision(.fractionLength(1)).locale(.hub)))k"
        }
    }
}

#if os(iOS)
extension StayMapView: UIViewRepresentable {
    func makeUIView(context: Context) -> MKMapView { makeMap(context.coordinator) }
    func updateUIView(_ map: MKMapView, context: Context) { updateMap(map, context.coordinator) }
}
#else
extension StayMapView: NSViewRepresentable {
    func makeNSView(context: Context) -> MKMapView { makeMap(context.coordinator) }
    func updateNSView(_ map: MKMapView, context: Context) { updateMap(map, context.coordinator) }
}
#endif

/// One stay on the map; its title is the place, or the time when it is not named yet.
final class StayAnnotation: NSObject, MKAnnotation {
    let stay: LocationStay
    let isLast: Bool
    let coordinate: CLLocationCoordinate2D
    let title: String?

    init(_ stay: LocationStay, isLast: Bool) {
        self.stay = stay
        self.isLast = isLast
        coordinate = CLLocationCoordinate2D(latitude: stay.latitude, longitude: stay.longitude)
        title = stay.place ?? stay.start.formatted(.dateTime.hour().minute().locale(.hub))
    }
}
