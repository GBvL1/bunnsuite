import Foundation
import BunnSDK

enum CommuteTests {
    private static func json(_ s: String) -> Any { try! JSONSerialization.jsonObject(with: Data(s.utf8)) }
    private static func obj(_ s: String) -> [String: Any] { json(s) as! [String: Any] }

    static func run() {
        let check = Bunn.check

        // Planner link: parsing, arrive-by filter, leave timer.
        let link = URL(string: "bunnsuite://commute/trip?lat=59.33&lon=18.06&name=Cafe%20X&arrive=1800000000&title=Lunch")!
        let req = TripRequest.parse(link)
        check(req?.name == "Cafe X" && req?.title == "Lunch" && req?.arrive == Date(timeIntervalSince1970: 1_800_000_000) && req?.stop.sid == "59.33,18.06", "trip link parsed")
        check(TripRequest.parse(URL(string: "bunnsuite://commute/trip?lat=abc&lon=1")!) == nil && TripRequest.parse(URL(string: "bunnsuite://commute/trip?lat=95&lon=1")!) == nil, "bad trip links are ignored")
        let tb0 = Date(timeIntervalSince1970: 1_800_000_000 - 3600)
        func trip(_ s: Double, _ e: Double) -> CommuteTrip { CommuteTrip(start: tb0.addingTimeInterval(s * 60), end: tb0.addingTimeInterval(e * 60), legs: []) }
        let ins = TripRequest.inTime([trip(0, 30), trip(20, 50), trip(40, 70)], arrive: req?.arrive)   // arrive = t0 + 60 min
        check(ins.count == 2 && ins[0].start == tb0.addingTimeInterval(20 * 60), "only connections in time, latest departure first")
        check(TripRequest.leaveIn(trip(20, 50), walkMin: 5, now: tb0) == 15 * 60, "leave timer is the departure minus the walk")

        // SL: local Stockholm time (CET = UTC+1), delay from expected vs scheduled, cancelled state.
        let sl = SLProvider.parseDepartures(obj("""
        {"departures":[
         {"destination":"Karolinska sjukhuset","state":"EXPECTED","scheduled":"2026-12-10T22:31:00","expected":"2026-12-10T22:34:37",
          "journey":{"id":1},"stop_point":{"designation":"H"},"line":{"designation":"2","transport_mode":"BUS"}},
         {"destination":"Sofia","state":"CANCELLED","scheduled":"2026-12-10T22:21:00","journey":{"id":2},"stop_point":{"designation":"F"},
          "line":{"designation":"17","transport_mode":"METRO"}}]}
        """))
        check(sl.count == 2 && sl[0].to == "Sofia" && sl[0].cancelled && sl[0].mode == .metro, "sl sorted, cancelled, mode")
        check(sl[1].line == "2" && sl[1].mode == .bus && sl[1].delayMin == 4 && sl[1].platform == "H", "sl delay and platform")
        check(sl[1].scheduled == HTTP.iso.date(from: "2026-12-10T21:31:00Z"), "sl local time is Stockholm")
        let sites = SLProvider.parseSites(json("""
        [{"id":9192,"name":"Slussen","note":"Stockholm","lat":59.32,"lon":18.07},
         {"id":1,"name":"Åkeshov","lat":59.3,"lon":17.9},
         {"id":2,"name":"Old","valid":{"from":"2001-01-01T00:00:00","to":"2002-01-01T00:00:00"}}]
        """))
        check(sites.count == 2, "sl drops expired sites")
        check(SLProvider.filter(sites, "akes").first?.sid == "1" && SLProvider.filter(sites, "s").isEmpty, "sl local search folds diacritics, needs 2 chars")

        // Entur: GeoJSON is lon,lat; departures carry offsets; GraphQL trip legs.
        let enS = EnturProvider.parseStops(obj("""
        {"features":[{"geometry":{"coordinates":[10.75,59.91]},"properties":{"id":"NSR:StopPlace:59872","name":"Oslo S","locality":"Oslo"}},
        {"geometry":{"coordinates":[1,2]},"properties":{"id":"NSR:Quay:1","name":"A quay"}}]}
        """))
        check(enS.count == 1 && enS[0].lat == 59.91 && enS[0].lon == 10.75 && enS[0].sid == "NSR:StopPlace:59872", "entur stops")
        let enD = EnturProvider.parseDepartures(obj("""
        {"data":{"stopPlace":{"estimatedCalls":[
         {"realtime":true,"cancellation":false,"aimedDepartureTime":"2026-12-10T22:11:00+01:00","expectedDepartureTime":"2026-12-10T22:35:02+01:00",
          "destinationDisplay":{"frontText":"Spikkestad"},"serviceJourney":{"line":{"publicCode":"L1","transportMode":"rail"}},"quay":{"publicCode":"8"}},
         {"realtime":true,"aimedDepartureTime":"2026-12-10T22:34:00+01:00","expectedDepartureTime":"2026-12-10T22:34:00+01:00",
          "destinationDisplay":{"frontText":"Lillehammer"},"serviceJourney":{"line":{"publicCode":"RE10","transportMode":"rail"}},"quay":{"publicCode":"11"}}]}}}
        """))
        check(enD.count == 2 && enD[0].to == "Lillehammer" && enD[0].delayMin == 0 && enD[1].delayMin == 24 && enD[1].mode == .train, "entur departures sorted by expected")
        let enT = EnturProvider.parseTrips(obj("""
        {"data":{"trip":{"tripPatterns":[{"aimedStartTime":"2026-12-10T22:49:00+01:00","expectedStartTime":"2026-12-10T22:52:00+01:00",
         "aimedEndTime":"2026-12-10T23:26:00+01:00","expectedEndTime":"2026-12-10T23:26:00+01:00","legs":[
         {"mode":"rail","line":{"publicCode":"R13"},"fromPlace":{"name":"Oslo S"},"toPlace":{"name":"Nationaltheatret"}},
         {"mode":"foot","line":null,"fromPlace":{"name":"Nationaltheatret"},"toPlace":{"name":"Aker brygge"}}]}]}}}
        """))
        check(enT.count == 1 && enT[0].delayMin == 3 && enT[0].legs.count == 2 && enT[0].legs[1].mode == .walk && enT[0].legs[0].line == "R13", "entur trip")

        // transport.opendata.ch: coordinate x is latitude; prognosis uses +0100 without colon.
        let chS = SwissProvider.parseStops(obj("""
        {"stations":[{"id":"8503000","name":"Zürich HB","coordinate":{"type":"WGS84","x":47.378176,"y":8.540212},"icon":"train"}]}
        """))
        check(chS.count == 1 && chS[0].lat == 47.378176 && chS[0].lon == 8.540212, "swiss stops lat/lon order")
        let chD = SwissProvider.parseDepartures(obj("""
        {"stationboard":[{"category":"S","number":"11","to":"Winterthur Seen","stop":{"departureTimestamp":1796938260,"platform":"43/44",
         "prognosis":{"departure":"2026-12-10T22:32:00+0100"}}},
         {"category":"B","number":"31","to":"Bahnhof","stop":{"departureTimestamp":1796938200,"platform":null,"prognosis":{"departure":null}}}]}
        """))
        check(chD.count == 2 && chD[0].line == "31" && chD[0].mode == .bus && chD[0].delayMin == 0, "swiss bus line is number only")
        check(chD[1].line == "S11" && chD[1].mode == .train && chD[1].delayMin == 1 && chD[1].platform == "43/44", "swiss train delay from prognosis")
        let chT = SwissProvider.parseTrips(obj("""
        {"connections":[{"from":{"departureTimestamp":1796938320,"prognosis":{"departure":"2026-12-10T22:32:00+0100"},"station":{"name":"Zürich HB"}},
         "to":{"arrivalTimestamp":1796941860,"prognosis":{"arrival":"2026-12-10T23:31:00+0100"}},
         "sections":[{"journey":{"category":"IC","number":"1"},"departure":{"station":{"name":"Zürich HB"}},"arrival":{"station":{"name":"Bern"}}},
         {"journey":null,"walk":{"duration":120},"departure":{"station":{"name":"Bern"}},"arrival":{"station":{"name":"Bern Bhf"}}}]}]}
        """))
        check(chT.count == 1 && chT[0].legs.count == 2 && chT[0].legs[0].line == "IC1" && chT[0].legs[1].mode == .walk && chT[0].delayMin == 0, "swiss connection")

        // Transitous / MOTIS 2: UTC times, exponent-notation numbers, realTime flag gates the delay.
        let trS = TransitousProvider.parseStops(json("""
        [{"type":"STOP","id":"fi-digitraffic_HKI","name":"Helsinki","lat":6.0171356E1,"lon":2.4941444E1,"country":"FI",
          "areas":[{"name":"Suomi","default":false},{"name":"Helsinki","default":true}]},
         {"type":"STOP","id":"x","name":"Oslo","lat":59.9,"lon":10.7,"country":"NO","areas":[]},
         {"type":"STOP","id":"y","name":"Stockholm C","lat":59.33,"lon":18.06,"country":"SE","areas":[]},
         {"type":"STOP","id":"z","name":"Malmö C","lat":55.6,"lon":13.0,"country":"SE","areas":[]},
         {"type":"ADDRESS","id":"a","name":"Street"}]
        """))
        check(trS.count == 2 && trS[0].detail == "Helsinki, FI" && trS[1].name == "Malmö C", "transitous stops drop native-covered areas")
        let trD = TransitousProvider.parseDepartures(obj("""
        {"stopTimes":[
         {"place":{"departure":"2026-12-10T21:36:00Z","scheduledDeparture":"2026-12-10T21:33:00Z","track":"5"},"mode":"TRAM","realTime":true,
          "headsign":"Kirkkonummi","routeShortName":"L","tripId":"t1","cancelled":false},
         {"place":{"departure":"2026-12-10T21:50:00Z","scheduledDeparture":"2026-12-10T21:40:00Z"},"mode":"BUS","realTime":false,"headsign":"X","routeShortName":"9","tripId":"t2"}]}
        """))
        check(trD.count == 2 && trD[0].delayMin == 3 && trD[0].mode == .tram && trD[1].expected == nil && trD[1].delayMin == 0, "transitous delay only with realtime")
        let trT = TransitousProvider.parseTrips(obj("""
        {"itineraries":[{"startTime":"2026-12-10T21:32:00Z","endTime":"2026-12-11T00:15:00Z","legs":[
         {"mode":"WALK","scheduledStartTime":"2026-12-10T21:32:00Z","scheduledEndTime":"2026-12-10T21:40:00Z","from":{"name":"A"},"to":{"name":"B"}},
         {"mode":"HIGHSPEED_RAIL","routeShortName":"IC 5","scheduledStartTime":"2026-12-10T21:40:00Z","scheduledEndTime":"2026-12-11T00:10:00Z",
          "from":{"name":"B"},"to":{"name":"C"}}]}]}
        """))
        check(trT.count == 1 && trT[0].legs[1].mode == .train && trT[0].legs[1].line == "IC 5" && trT[0].delayMin == 0 && trT[0].end > trT[0].start, "transitous itinerary")

        check(CommuteMode.of("rail") == .train && CommuteMode.of("water") == .ferry && CommuteMode.of("???") == .other, "mode mapping")

        // iRail: times in seconds, delay in seconds, vias split a connection into legs.
        let irD = IRailProvider.parseDepartures(obj("""
        {"departures":{"number":"1","departure":[
         {"delay":"360","station":"Brussels-Central","time":"1796961300","vehicle":"BE.NMBS.IC2003","vehicleinfo":{"shortname":"IC 2003"},
          "platform":"5","canceled":"0","direction":{"name":"Essen"}},
         {"delay":"0","time":"1796961000","vehicle":"BE.NMBS.S10","platform":"?","canceled":"1","direction":{"name":"Dendermonde"}}]}}
        """))
        check(irD.count == 2 && irD[0].cancelled && irD[0].platform == nil && irD[0].line == "S10", "irail sorted, cancelled, unknown platform")
        check(irD[1].delayMin == 6 && irD[1].line == "IC 2003" && irD[1].to == "Essen" && irD[1].platform == "5", "irail delay in seconds becomes minutes")
        let irT = IRailProvider.parseTrips(obj("""
        {"connection":[{"departure":{"station":"A","time":"1000","delay":"60","vehicle":"BE.NMBS.IC1"},
         "arrival":{"station":"C","time":"4000","delay":"0"},
         "vias":{"number":"1","via":[{"station":"B","vehicle":"BE.NMBS.S2","arrival":{"time":"2000","delay":"0"},"departure":{"time":"2300","delay":"0"}}]}}]}
        """))
        check(irT.count == 1 && irT[0].legs.count == 2 && irT[0].legs[0].line == "IC1" && irT[0].legs[1].line == "S2" && irT[0].legs[1].from == "B", "irail vias become legs")
        check(irT[0].delayMin == 1 && irT[0].legs[1].minutes == 28, "irail trip delay and leg minutes")
        let irS = IRailProvider.parseStations(obj("""
        {"station":[{"id":"BE.NMBS.008813003","name":"Brussels-Central","locationX":"4.35","locationY":"50.84"},{"id":"BE.NMBS.1","name":"Gent-Sint-Pieters"}]}
        """))
        check(IRailProvider.filter(irS, "gent").first?.sid == "BE.NMBS.1" && irS[0].lat == 50.84 && irS[0].lon == 4.35, "irail stations: lat is locationY")

        // TfL: predictions only, London local time for journeys.
        let tfD = TflProvider.parseDepartures([
            ["id": "1", "lineName": "Bakerloo", "modeName": "tube", "destinationName": "Elephant & Castle Underground Station", "expectedArrival": "2026-12-11T00:22:59Z", "platformName": "Southbound - Platform 4"],
            ["id": "2", "lineName": "RV1", "modeName": "bus", "towards": "Tower Gateway", "expectedArrival": "2026-12-11T00:20:00Z", "platformName": "null"]])
        check(tfD.count == 2 && tfD[0].line == "RV1" && tfD[0].platform == nil && tfD[0].mode == .bus, "tfl sorted, null platform")
        check(tfD[1].to == "Elephant & Castle" && tfD[1].mode == .metro && tfD[1].delayMin == 0, "tfl destination trimmed, tube is metro")
        let tfT = TflProvider.parseTrips(obj("""
        {"journeys":[{"startDateTime":"2026-12-11T00:15:00","arrivalDateTime":"2026-12-11T00:33:00","legs":[
         {"mode":{"id":"walking"},"routeOptions":[{"name":""}],"departurePoint":{"commonName":"A"},"arrivalPoint":{"commonName":"B"},"departureTime":"2026-12-11T00:15:00","arrivalTime":"2026-12-11T00:25:00"},
         {"mode":{"id":"tube"},"routeOptions":[{"name":"Bakerloo"}],"departurePoint":{"commonName":"B"},"arrivalPoint":{"commonName":"C"},"departureTime":"2026-12-11T00:25:00","arrivalTime":"2026-12-11T00:33:00"}]}]}
        """))
        check(tfT.count == 1 && tfT[0].legs[0].mode == .walk && tfT[0].legs[0].line == nil && tfT[0].legs[1].line == "Bakerloo" && tfT[0].legs[1].minutes == 8, "tfl legs")
        check(tfT[0].start == HTTP.iso.date(from: "2026-12-11T00:15:00Z"), "tfl London winter time is UTC")

        // Nearby: nearest first, one per name; Transitous duplicates hidden where a native provider covers.
        let near = TransitousProvider.parseNearby([
            ["stopId": "a", "name": "Far", "lat": 59.340, "lon": 18.070],
            ["stopId": "b", "name": "Close", "lat": 59.3301, "lon": 18.0601],
            ["stopId": "c", "name": "Close", "lat": 59.3302, "lon": 18.0602]], lat: 59.33, lon: 18.06, limit: 5)
        check(near.map(\.name) == ["Close", "Far"] && near[0].sid == "b", "nearby: nearest first, one per name")
        check(TransitousProvider.isDuplicate(country: "BE", lat: nil, lon: nil) && TransitousProvider.isDuplicate(country: "GB", lat: 51.5, lon: -0.12) && !TransitousProvider.isDuplicate(country: "GB", lat: 53.4, lon: -2.2), "BE and London hidden from Transitous, Manchester kept")

        // Filters, rename, window.
        let deps = [Departure(id: "1", line: "4", mode: .bus, to: "Central", scheduled: Date(), expected: nil),
                    Departure(id: "2", line: "17", mode: .bus, to: "Slussen", scheduled: Date(), expected: nil)]
        check(deps.filter { StopFilter(lines: ["4"], to: nil).allows($0) }.count == 1 && deps.filter { StopFilter(lines: [], to: "Slussen").allows($0) }.first?.line == "17"
              && deps.filter { StopFilter().allows($0) }.count == 2 && !StopFilter().isOn, "stop filter by line and destination")
        let a = CommuteStop(provider: .sl, sid: "1", name: "Home"), b = CommuteStop(provider: .sl, sid: "2", name: "Work")
        check(SavedTrip(from: a, to: b, name: "").title == "Home → Work" && SavedTrip(from: a, to: b, name: "To work").title == "To work", "trip title falls back to the route")
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let d = CommuteData.store
        let saved = [CommuteSettings.fromKey, CommuteSettings.toKey, CommuteSettings.weekdaysKey, CommuteSettings.alwaysKey].map { ($0, d.object(forKey: $0)) }
        d.set(6, forKey: CommuteSettings.fromKey); d.set(19, forKey: CommuteSettings.toKey); d.set(true, forKey: CommuteSettings.weekdaysKey); d.set(false, forKey: CommuteSettings.alwaysKey)
        func at(_ s: String) -> Date { HTTP.iso.date(from: s)! }
        check(CommuteSettings.inWindow(at("2026-12-11T08:00:00Z"), cal: cal) && !CommuteSettings.inWindow(at("2026-12-11T20:00:00Z"), cal: cal)
              && !CommuteSettings.inWindow(at("2026-12-12T08:00:00Z"), cal: cal), "commute window: hours and weekends")
        check(CommuteSettings.nextWindowStart(after: at("2026-12-11T20:30:00Z"), cal: cal) == at("2026-12-14T06:00:00Z"), "next window start skips the weekend")
        d.set(true, forKey: CommuteSettings.alwaysKey)
        check(CommuteSettings.inWindow(at("2026-12-13T03:00:00Z"), cal: cal), "always on ignores hours")
        for (k, v) in saved { if let v { d.set(v, forKey: k) } else { d.removeObject(forKey: k) } }

        // SL can list the same journey twice; the model keeps one.
        let dup = SLProvider.parseDepartures(obj("""
        {"departures":[{"destination":"C","scheduled":"2026-12-10T22:31:00","journey":{"id":7},"stop_point":{"designation":"G"},"line":{"designation":"193","transport_mode":"BUS"}},
                       {"destination":"C","scheduled":"2026-12-10T22:31:00","journey":{"id":7},"stop_point":{"designation":"G"},"line":{"designation":"193","transport_mode":"BUS"}}]}
        """))
        check(dup.count == 2 && Set(dup.map(\.id)).count == 1, "sl duplicate journeys share an id (the model dedupes by it)")

        // Moment: cancelled first, the walk, and the sleepy cases.
        let t0 = Date()
        func row(_ min: Double, delay: Int = 0, cancelled: Bool = false) -> TravelFeed.Row {
            .init(badge: "4", symbol: "bus.fill", title: "X", when: t0.addingTimeInterval(min * 60 + 5), end: nil, delay: delay, cancelled: cancelled, platform: nil)
        }
        let m1 = TravelFeed.Moment(section: .init(title: "T", symbol: "", rows: [row(-5, cancelled: true), row(2), row(9), row(20)]), now: t0, walkMin: 3)
        check(m1.row?.when == row(2).when && m1.cancelled != nil && m1.bad && m1.go && m1.leaveIn == -1 && m1.later.count == 2 && m1.pose == .leap, "moment: cancelled first, walk makes it time to go")
        let m2 = TravelFeed.Moment(section: .init(title: "T", symbol: "", rows: [row(12, delay: 1)]), now: t0, walkMin: 5)
        check(!m2.go && m2.leaveIn == 7 && !m2.bad && m2.pose == .sit && m2.text == "12 min", "moment: plenty of time")
        let m3 = TravelFeed.Moment(section: .init(title: "T", symbol: "", rows: []), now: t0, walkMin: 5)
        let m4 = TravelFeed.Moment(section: .init(title: "T", symbol: "", rows: [row(90)]), now: t0, walkMin: 5)
        check(m3.sleeping && m3.row == nil && m3.text == "Nothing soon" && m3.pose == .sleep && m4.sleeping && !m4.go, "moment: nothing soon, or more than an hour away")

        // Feed: countdown text shared by app and widget.
        let now = Date()
        check(TravelFeed.countdown(now.addingTimeInterval(30), now: now) == "Now" && TravelFeed.countdown(now.addingTimeInterval(7 * 60 + 5), now: now) == "7 min", "countdown text")
    }

    /// One real request per provider; prints a line each. Call from a dev hook, not from `run()`.
    static func liveCheck() async {
        func report(_ name: String, _ body: () async throws -> String) async {
            do { print("OK   \(name): \(try await body())") } catch { print("FAIL \(name): \(error)") }
        }
        await report("SL sites+search") { "\(try await SLProvider().searchStops("Slussen").count) hits" }
        await report("SL departures") {
            let s = try await SLProvider().searchStops("Slussen").first!; return "\(try await SLProvider().departures(s).count) departures at \(s.name)"
        }
        await report("Entur search") { "\(try await EnturProvider().searchStops("Oslo S").count) hits" }
        let oslo = CommuteStop(provider: .entur, sid: "NSR:StopPlace:59872", name: "Oslo S", lat: 59.9104, lon: 10.7531)
        let nes = CommuteStop(provider: .entur, sid: "NSR:StopPlace:58368", name: "Nesoddtangen")
        await report("Entur departures") { "\(try await EnturProvider().departures(oslo).count) departures" }
        await report("Entur trip") { "\(try await EnturProvider().trips(from: oslo, to: nes).count) trips" }
        await report("Swiss search") { "\(try await SwissProvider().searchStops("Zürich HB").count) hits" }
        let zh = CommuteStop(provider: .swiss, sid: "8503000", name: "Zürich HB"), be = CommuteStop(provider: .swiss, sid: "8507000", name: "Bern")
        await report("Swiss stationboard") { "\(try await SwissProvider().departures(zh).count) departures" }
        await report("Swiss connections") { "\(try await SwissProvider().trips(from: zh, to: be).count) connections" }
        await report("Transitous search") { "\(try await TransitousProvider().searchStops("Helsinki").count) hits" }
        let hki = CommuteStop(provider: .transitous, sid: "fi-digitraffic_HKI", name: "Helsinki"), tpe = CommuteStop(provider: .transitous, sid: "fi-digitraffic_TPE", name: "Tampere")
        await report("Transitous stoptimes") { "\(try await TransitousProvider().departures(hki).count) departures" }
        await report("Transitous plan") { "\(try await TransitousProvider().trips(from: hki, to: tpe).count) itineraries" }
        let sluss = try? await SLProvider().searchStops("Slussen").first
        if let sluss {
            await report("Transitous plan by coordinate (SL stop to Oslo S)") { "\(try await Transit.trips(from: sluss, to: oslo).count) itineraries" }
        }
        await report("Merged search 'Kobenhavn'") { "\(await Transit.search("Kobenhavn").count) hits" }
        await report("iRail stations+liveboard") {
            let c = try await IRailProvider().searchStops("Brussels-Central").first!; return "\(try await IRailProvider().departures(c).count) departures at \(c.name)"
        }
        await report("iRail connections") {
            let a = try await IRailProvider().searchStops("Brussels-Central").first!, b = try await IRailProvider().searchStops("Antwerp-Central").first!
            return "\(try await IRailProvider().trips(from: a, to: b).count) connections"
        }
        await report("TfL search+arrivals") {
            let s = try await TflProvider().searchStops("Oxford Circus").first!; return "\(try await TflProvider().departures(s).count) arrivals at \(s.name)"
        }
        await report("TfL journey") {
            let a = try await TflProvider().searchStops("Oxford Circus").first!, b = try await TflProvider().searchStops("Waterloo").first!
            return "\(try await TflProvider().trips(from: a, to: b).count) journeys"
        }
        await report("Nearby (Stockholm)") { "\(await Transit.nearby(lat: 59.3326, lon: 18.0649).count) stops" }
    }
}
