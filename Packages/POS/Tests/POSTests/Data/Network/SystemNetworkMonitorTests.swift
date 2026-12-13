// DATA › Network: the REAL connectivity monitor (`NWPathMonitor`) ≈ Android's `AndroidNetworkMonitor`
// (a `ConnectivityManager.NetworkCallback` in a `callbackFlow`). We can't switch the Mac's Wi-Fi off in a unit test,
// so these cover the part we control: the Sync Lab "simulate offline" switch layered on top of the real state.

import Foundation
import Testing
@testable import POS

@Suite struct SystemNetworkMonitorTests {
    @Test func `simulating offline makes the stream say offline, whatever the real network is`() async {
        let monitor = SystemNetworkMonitor()
        monitor.setSimulateOffline(true)
        #expect(monitor.simulatingOffline)
        // `currentlyOnline()` reads the first value of `isOnline` ≈ `isOnline.first()` on a Flow.
        #expect(await monitor.currentlyOnline() == false)
    }

    @Test func `turning the switch off clears the flag again`() async {
        let monitor = SystemNetworkMonitor()
        monitor.setSimulateOffline(true)
        monitor.setSimulateOffline(false)
        #expect(!monitor.simulatingOffline)
        // We don't assert `true` here: that depends on the machine's real network (CI may be offline).
    }

    @Test func `each reader gets its own stream that starts with the current value`() async {
        // ≈ a cold `Flow`: every `collect` starts fresh. Two readers must not steal values from each other.
        let monitor = SystemNetworkMonitor()
        monitor.setSimulateOffline(true)
        async let first = monitor.isOnline.firstValue()
        async let second = monitor.isOnline.firstValue()
        #expect(await first == false)
        #expect(await second == false)
    }
}
