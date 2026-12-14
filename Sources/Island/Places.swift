import CoreLocation
import MapKit
import SwiftUI

/// Country, then any city of that country: the countries come from the system (every ISO region, with its
/// flag and name in the app's language), the cities from Apple Maps' search (no key, needs internet).
/// The picked city's coordinates feed the prayer times and the weather; its country picks the prayer method.
@MainActor
final class Places: NSObject, ObservableObject, MKLocalSearchCompleterDelegate, CLLocationManagerDelegate {
    static let shared = Places()
    struct Country: Identifiable, Hashable { let id: String; let name: String; var flag: String {
        id.unicodeScalars.compactMap { UnicodeScalar(127397 + $0.value) }.map(String.init).joined() } }
    struct Hit: Identifiable, Hashable { let id = UUID(); let title: String; let subtitle: String }

    @Published var country: String = UserDefaults.standard.string(forKey: "n.country") ?? Locale.current.region?.identifier ?? "MA" {
        didSet { UserDefaults.standard.set(country, forKey: "n.country"); cityQuery = ""; hits = [] }
    }
    @Published var countryQuery = ""
    @Published var cityQuery = "" { didSet { search() } }
    @Published var hits: [Hit] = []
    @Published var busy = false
    @Published var failed = false
    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = .address
    }

    var countries: [Country] {
        let loc = Locale(identifier: Prefs.shared.lang == .en ? "en" : (Prefs.shared.lang == .ar ? "ar" : "fr"))
        let all = Locale.Region.isoRegions.map(\.identifier)
            .filter { $0.count == 2 && $0.allSatisfy(\.isLetter) }
            .compactMap { id in loc.localizedString(forRegionCode: id).map { Country(id: id, name: $0) } }
            .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        let q = countryQuery.trimmingCharacters(in: .whitespaces).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        guard !q.isEmpty else { return all.filter { $0.id == country } + all.filter { $0.id != country } }
        return all.filter { $0.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).contains(q) || $0.id.lowercased() == q }
    }
    var countryName: String { Locale(identifier: "en").localizedString(forRegionCode: country) ?? country }
    var countryLocal: String { Locale(identifier: Prefs.shared.lang == .en ? "en" : (Prefs.shared.lang == .ar ? "ar" : "fr")).localizedString(forRegionCode: country) ?? country }

    private func search() {
        let q = cityQuery.trimmingCharacters(in: .whitespaces)
        failed = false
        guard q.count >= 2 else { hits = []; completer.cancel(); return }
        completer.queryFragment = q
    }

    nonisolated func completerDidUpdateResults(_ c: MKLocalSearchCompleter) {
        let r = c.results.map { ($0.title, $0.subtitle) }
        onMain { self.hits = r.prefix(4).map { Hit(title: $0.0, subtitle: $0.1) } }
    }
    nonisolated func completer(_ c: MKLocalSearchCompleter, didFailWithError error: Error) {
        onMain { self.hits = []; self.failed = true }
    }

    // MARK: « Localiser »
    private var loc: CLLocationManager?
    @Published var locating = false
    func locate() {
        let m = CLLocationManager(); m.delegate = self; m.desiredAccuracy = kCLLocationAccuracyKilometer
        loc = m; locating = true; failed = false
        m.requestWhenInUseAuthorization()
        m.requestLocation()
    }
    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations l: [CLLocation]) {
        guard let c = l.last else { return }
        CLGeocoder().reverseGeocodeLocation(c) { pm, _ in
            let name = pm?.first?.locality ?? pm?.first?.administrativeArea ?? "?"
            let code = pm?.first?.isoCountryCode
            onMain {
                self.locating = false
                if let code { UserDefaults.standard.set(code, forKey: "n.country"); self.country = code }
                Onboarding.shared.pickCity(Onboarding.City(name: name, lat: c.coordinate.latitude, lng: c.coordinate.longitude))
            }
        }
    }
    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError error: Error) { onMain { self.locating = false; self.failed = true } }

    /// Turns a suggestion into coordinates and saves it as « his » city.
    func pick(_ h: Hit) {
        busy = true
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = [h.title, h.subtitle].filter { !$0.isEmpty }.joined(separator: ", ")
        req.resultTypes = .address
        MKLocalSearch(request: req).start { resp, _ in
            let item = resp?.mapItems.first
            let coord = item?.placemark.coordinate
            let code = item?.placemark.isoCountryCode
            let name = item?.placemark.locality ?? h.title.components(separatedBy: ",").first ?? h.title
            onMain {
                self.busy = false
                guard let coord else { self.failed = true; return }
                if let code, code != self.country { UserDefaults.standard.set(code, forKey: "n.country"); self.country = code }
                Onboarding.shared.pickCity(Onboarding.City(name: name, lat: coord.latitude, lng: coord.longitude))
                self.cityQuery = ""; self.hits = []
            }
        }
    }
}

/// The step: countries on the left (search + flags), the city search on the right.
struct PlaceStep: View {
    @ObservedObject var pl = Places.shared
    @ObservedObject var p = Prefs.shared
    @ObservedObject var o = Onboarding.shared
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                label("d-globe", L.t("obCountry"))
                field(L.t("obSearchCountry"), text: $pl.countryQuery)
                Scroller {
                    VStack(spacing: 4) {
                        ForEach(Render.still ? Array(pl.countries.prefix(7)) : pl.countries) { c in
                            Button { withAnimation(p.spring) { pl.country = c.id } } label: {
                                HStack(spacing: 10) {
                                    Text(c.flag).font(.system(size: 20))
                                    Text(c.name).font(Fonts.t(13.5, .semibold)).lineLimit(1)
                                    Spacer(minLength: 0)
                                    if pl.country == c.id { Image(systemName: "checkmark.circle.fill").foregroundStyle(.white, p.tint) }
                                }
                                .padding(.horizontal, 10).frame(height: 34)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(pl.country == c.id ? p.tint.opacity(0.2) : p.card2))
                            }.buttonStyle(.island)
                        }
                    }.padding(4)
                }
            }
            .frame(width: 300)

            VStack(alignment: .leading, spacing: 8) {
                label("d-city", L.t("obCityIn") + " " + pl.countryLocal + " " + (pl.countries.first { $0.id == pl.country }?.flag ?? ""))
                field(L.t("obSearchCity"), text: $pl.cityQuery)
                if pl.busy { ProgressView().controlSize(.small).padding(6) }
                VStack(spacing: 4) {
                    ForEach(Array(pl.hits.enumerated()), id: \.element.id) { i, h in
                        Button { pl.pick(h) } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "mappin.circle.fill").font(.system(size: 18)).foregroundStyle(p.tint)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(h.title).font(Fonts.t(14, .semibold)).lineLimit(1)
                                    if !h.subtitle.isEmpty { Text(h.subtitle).font(Fonts.t(11.5)).foregroundStyle(p.muted).lineLimit(1) }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10).frame(height: 42)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(p.card2))
                        }.buttonStyle(.island).appearIn(Double(i) * 0.03)
                    }
                }
                if pl.failed { Text(L.t("obCityFail")).font(Fonts.t(12.5)).foregroundStyle(K.red) }
                Spacer(minLength: 0)
                if !p.city.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.seal.fill").font(.system(size: 22)).foregroundStyle(.white, p.tint)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(p.city) · \(pl.countryLocal)").font(Fonts.t(15, .semibold))
                            if p.faith == .islam || !p.onboarded { Text(L.t("obMethod") + " " + Salat.Method.for(pl.country).name).font(Fonts.t(11.5)).foregroundStyle(p.muted) }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(p.tint.opacity(0.14)))
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity)
        }
        .frame(height: 330)
    }
    func label(_ art: String, _ t: String) -> some View {
        HStack(spacing: 8) { Art.icon(art, 30); Text(t).font(Fonts.t(15, .semibold)).lineLimit(1) }
    }
    func field(_ ph: String, text: Binding<String>) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(p.muted)
            TextField(ph, text: text).textFieldStyle(.plain).font(Fonts.t(14))
        }
        .padding(.horizontal, 12).frame(height: 38)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(p.card2))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(p.tint.opacity(0.35), lineWidth: 1))
    }
}


/// The city, simple: one field for the whole world (the country comes with the city), or « Localiser ».
struct CityStep: View {
    @ObservedObject var pl = Places.shared
    @ObservedObject var p = Prefs.shared
    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 8) {
                Text(L.t("obWhere")).font(Fonts.t(31, .bold)).foregroundStyle(.white)
                Text(L.t("obWhereSub")).font(Fonts.t(16, .medium)).foregroundStyle(.white).multilineTextAlignment(.center)
            }
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.8))
                    TextField(L.t("obSearchCity"), text: $pl.cityQuery).textFieldStyle(.plain).font(Fonts.t(16, .semibold)).foregroundStyle(.white)
                    if pl.busy { ProgressView().controlSize(.small) }
                }
                .padding(.horizontal, 14).frame(width: 380, height: 46)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(white: 0.1)))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(p.tint, lineWidth: 2))
                Button { pl.locate() } label: {
                    HStack(spacing: 6) { if pl.locating { ProgressView().controlSize(.small) } else { Image(systemName: "location.fill") }; Text(L.t("obLocate")) }
                        .font(Fonts.t(14, .semibold)).foregroundStyle(.white).padding(.horizontal, 14).frame(height: 46)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(white: 0.14)))
                }.buttonStyle(.island)
            }
            VStack(spacing: 4) {
                ForEach(Array(pl.hits.enumerated()), id: \.element.id) { i, h in
                    Button { pl.pick(h) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "mappin.circle.fill").font(.system(size: 17)).foregroundStyle(p.tint)
                            Text(h.title).font(Fonts.t(14.5, .semibold)).foregroundStyle(.white).lineLimit(1)
                            Text(h.subtitle).font(Fonts.t(12.5, .medium)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12).frame(width: 520, height: 36)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(white: 0.12)))
                    }.buttonStyle(.island).appearIn(Double(i) * 0.03)
                }
            }
            if pl.failed { Text(L.t("obCityFail")).font(Fonts.t(12.5, .semibold)).foregroundStyle(K.red) }
        }
    }
}

/// The picked city on a dark map, with its next prayer (or the weather).
struct CityMap: View {
    @ObservedObject var p = Prefs.shared
    @ObservedObject var pl = Places.shared
    var body: some View {
        let d = UserDefaults.standard
        let c = CLLocationCoordinate2D(latitude: d.object(forKey: "n.lat") as? Double ?? 34.02, longitude: d.object(forKey: "n.lng") as? Double ?? -6.84)
        ZStack(alignment: .bottomTrailing) {
            if Render.still {
                RoundedRectangle(cornerRadius: 20).fill(Color(red: 0.08, green: 0.1, blue: 0.2))
            } else {
                Map(initialPosition: .region(MKCoordinateRegion(center: c, span: MKCoordinateSpan(latitudeDelta: 0.6, longitudeDelta: 0.6)))) {
                    Marker(p.city, coordinate: c).tint(p.tint)
                }
                .mapStyle(.standard(emphasis: .muted))
                .environment(\.colorScheme, .dark)
                .id("\(c.latitude),\(c.longitude)")
                .allowsHitTesting(false)
            }
            HStack(spacing: 6) {
                Text("\(pl.countries.first { $0.id == pl.country }?.flag ?? "") \(p.city)").font(Fonts.t(13, .bold))
                if p.faith == .islam || p.faith == .unsaid {
                    let (pr, t) = Salat.next()
                    Text("· \(pr.label) \(Model.clock(t))").font(Fonts.t(13, .semibold))
                }
            }
            .foregroundStyle(.white).padding(.horizontal, 12).frame(height: 30)
            .background(Capsule().fill(Color.black.opacity(0.85)))
            .padding(10)
        }
        .frame(width: 420, height: 180)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.white.opacity(0.18)))
        .shadow(color: .black.opacity(0.6), radius: 20, y: 8)
    }
}
