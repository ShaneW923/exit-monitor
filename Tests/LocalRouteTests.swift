import Foundation
#if !SELF_TESTING
@testable import ExitMonitor
#endif

func runLocalRouteTests() {
    let environment = ProcessInfo.processInfo.environment
    guard let http = environment["EXIT_TEST_HTTP_PORT"], let socks = environment["EXIT_TEST_SOCKS_PORT"],
          let direct = environment["EXIT_TEST_DIRECT_PORT"] else { preconditionFailure("缺少本地测试服务") }
    let expected = "203.0.113.42"
    let proxy = try! MonitorConfiguration(proxyAddress: "127.0.0.1:" + http, expectedIP: expected).validated()
    let socksProxy = try! MonitorConfiguration(route: .socks5Proxy, proxyAddress: "127.0.0.1:" + socks, expectedIP: expected).validated()
    let system = try! MonitorConfiguration(route: .systemRoute, expectedIP: expected).validated()
    // .invalid cannot resolve. These requests succeed only if the explicit proxy
    // receives them despite conflicting http_proxy / ALL_PROXY / no_proxy values.
    precondition(probe("ipify", "http://probe.invalid/ip", configuration: proxy).ip == expected)
    precondition(probe("Cloudflare", "http://probe.invalid/cdn-cgi/trace", configuration: proxy).ip == expected)
    precondition(probe("ipify", "http://probe.invalid/ip", configuration: socksProxy).ip == expected)
    precondition(probe("ipify", "http://127.0.0.1:" + direct + "/ip", configuration: system).ip == expected)
    print("本地路由集成通过：HTTP代理、SOCKS5远端DNS、系统路由和环境代理覆盖")
}
