import Foundation
import Testing
@testable import ShlumApp

struct BotDashboardAddressTests {
    @Test func addressWithoutSchemeUsesHTTPS() throws {
        let address = try BotDashboardAddress.parse("  example.com/bot-x7 \n").get()
        #expect(address.url.absoluteString == "https://example.com/bot-x7")
    }

    @Test func plainHTTPIsRefusedOutsideTheHomeNetwork() {
        #expect(BotDashboardAddress.parse("http://example.com/bot") == .failure(.needsHTTPS))
        #expect(BotDashboardAddress.parse("http://172.32.0.5:8765/") == .failure(.needsHTTPS))
        #expect(BotDashboardAddress.parse("http://8.8.8.8/") == .failure(.needsHTTPS))
    }

    @Test(arguments: [
        "http://dashboard.local:8765/",
        "http://192.168.1.20:8765/",
        "http://10.0.0.7/",
        "http://172.20.1.1/",
        "http://localhost:8765/",
    ])
    func plainHTTPIsAllowedOnTheHomeNetwork(text: String) {
        #expect((try? BotDashboardAddress.parse(text).get()) != nil)
    }

    @Test func emptyAndNonWebInputIsRejected() {
        #expect(BotDashboardAddress.parse("   ") == .failure(.empty))
        #expect(BotDashboardAddress.parse("ftp://example.com/") == .failure(.notAWebAddress))
        #expect(BotDashboardAddress.parse("https://") == .failure(.notAWebAddress))
        #expect(BotDashboardAddress.parse("not a url") == .failure(.notAWebAddress))
    }

    @Test func folderGlanceShowsTheBareHost() throws {
        let address = try BotDashboardAddress.parse("https://www.example.com/hidden").get()
        #expect(address.displayHost == "example.com")
    }
}
