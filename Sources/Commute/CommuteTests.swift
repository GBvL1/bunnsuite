import Foundation

enum CommuteTests {
    private static func json(_ s: String) -> Any { try! JSONSerialization.jsonObject(with: Data(s.utf8)) }
    private static func obj(_ s: String) -> [String: Any] { json(s) as! [String: Any] }

    static func run() {
        let check = SelfTest.check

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
    }
}
