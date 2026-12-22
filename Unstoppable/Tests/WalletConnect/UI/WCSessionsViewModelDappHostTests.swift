import Testing
@testable import WalletCore

struct WCSessionsViewModelDappHostTests {
    @Test func plainUrlGivesItsHost() {
        #expect(WCSessionsViewModel.dappHost(url: "https://testlab.invalid") == "testlab.invalid")
    }

    @Test func portPathAndQueryAreDropped() {
        #expect(WCSessionsViewModel.dappHost(url: "https://app.example.com:8443/path?q=1") == "app.example.com")
    }

    @Test func hostIsLowercased() {
        #expect(WCSessionsViewModel.dappHost(url: "https://App.Example.COM") == "app.example.com")
    }

    @Test(arguments: ["", "   "])
    func blankUrlGivesNil(url: String) {
        #expect(WCSessionsViewModel.dappHost(url: url) == nil)
    }

    @Test func urlWithoutSchemeGivesNil() {
        #expect(WCSessionsViewModel.dappHost(url: "testlab.invalid") == nil)
    }
}
