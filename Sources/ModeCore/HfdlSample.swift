import Foundation

/// Invented aircraft traffic, only for the pictures in the README: flights, registrations and addresses do not exist.
public enum HfdlSample {
    public static func traffic(now: Double) -> [(HfdlMessage, [HfdlFlight], [HfdlStation])] {
        func f(_ id: Int, _ icao: String, _ reg: String?, _ flight: String, _ lat: Double, _ lon: Double, _ ago: Double, _ n: Int) -> HfdlFlight {
            var x = HfdlFlight(id: id); x.icao = icao; x.reg = reg; x.flight = flight; x.lat = lat; x.lon = lon; x.last = now - ago; x.count = n; return x
        }
        let fleet = [f(1, "3C0001", "D-DEMO", "DEM101", 50.4, -20.3, 8, 3), f(2, "300001", "I-DEMO", "DEM202", 45.6, -11.8, 31, 2), f(3, "390001", "F-DEMO", "DEM303", 53.2, -31.5, 64, 2), f(4, "340001", nil, "TST404", 41.9, -16.7, 95, 1), f(5, "400001", "G-DEMO", "TST505", 57.1, -25.2, 140, 1)]
        var a = HfdlStation(id: 7, name: HfdlLog.gs(7)), b = HfdlStation(id: 3, name: HfdlLog.gs(3)), c = HfdlStation(id: 17, name: HfdlLog.gs(17))
        a.active = [8942, 6532, 11384]; a.received = [8942: 3, 6532: 1]; a.last = now - 5; b.active = [8977, 11184]; b.received = [8977: 2]; b.last = now - 40; c.active = [8948, 13303]; c.last = now - 90
        let m: [(HfdlMessage.Way, Int, String, [String])] = [
            (.squitter, 300, "SQUITTER  SHANNON", ["FREQ    SHANNON  ACTIVE 11384 8942 6532", "FREQ    REYKJAVIK  ACTIVE 11184 8977"]),
            (.down, 300, "DOWNLINK  ICAO 3C0001 > SHANNON", ["LOGON REQUEST  ICAO 3C0001  GERMANY", "FLIGHT  DEM101", "FREQ    SHANNON  RCVD 8942 6532  TUNED 8942"]),
            (.up, 300, "UPLINK    SHANNON > ICAO 3C0001", ["LOGON CONFIRMED  ACFT ID 41"]),
            (.down, 600, "DOWNLINK  DEM202 > SHANNON", ["FLIGHT  DEM202", "PSN     " + HfdlLog.point(45.6, -11.8) + "  AT 1201:30Z", "LINK    SHANNON 8942  LEG 12  FREQ SEARCHES 2"]),
            (.down, 1200, "DOWNLINK  DEM303 (AC57) > SHANNON", ["ACARS   F-DEMO  H1 SAMPLE MESSAGE", "WX      FL360  WIND 270/85  TEMP M54", "ETA     1435Z  FUEL 18.4"]),
            (.down, 300, "DOWNLINK  DEM101 (AC41) > SHANNON", ["FLIGHT  DEM101", "PSN     " + HfdlLog.point(50.4, -20.3) + "  AT 1202:10Z", "STATS   RX 42 ERR 1  TX 5 ACKD 5"])]
        return m.enumerated().map { i, x in (HfdlMessage(start: Double(i) * 12, rate: x.1, way: x.0, head: x.2, body: x.3), fleet, [a, b, c]) }
    }
}
