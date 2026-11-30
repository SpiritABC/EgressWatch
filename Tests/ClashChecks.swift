import Foundation

enum ClashChecks {
    static func run() async throws {
        func tun(_ json: String) -> Bool? { ClashProbe.tunEnabled(in: Data(json.utf8)) }
        precondition(tun(#"{"tun":{"enable":true},"other":"ignored"}"#) == true)
        precondition(tun(#"{"tun":{"enable":false}}"#) == false)
        for invalid in ["", "null", "{}", #"{"tun":{}}"#, #"{"tun":{"enable":0}}"#,
                        #"{"tun":{"enable":"false"}}"#, #"{"tun":{"enable":null}}"#] {
            precondition(tun(invalid) == nil)
        }

        precondition(ClashProbe.resolve([true, true], switchEnabled: true) == .healthy)
        precondition(ClashProbe.resolve([false], switchEnabled: true) == .tunOff)
        precondition(ClashProbe.resolve([true], switchEnabled: false) == .tunOff)
        precondition(ClashProbe.resolve([], switchEnabled: true) == .unavailable)
        precondition(ClashProbe.resolve([], switchEnabled: nil) == .unavailable)
        precondition(ClashProbe.resolve([true, false], switchEnabled: true) == .unavailable)
        let yaml = """
        other:
          enable_tun_mode: false
        enable_tun_mode: true # GUI preference
        external-controller-unix: '/some directory/Verge''s socket'
        """
        precondition(ClashProbe.scalar("enable_tun_mode", in: yaml) == "true")
        precondition(ClashProbe.scalar("secret", in: yaml) == nil)
        precondition(ClashProbe.scalar("external-controller-unix", in: yaml) == "/some directory/Verge's socket")
        for valid in ["127.0.0.1:9097", "localhost:9097", "[::1]:9097"] {
            precondition(ClashProbe.loopbackPort(valid) == 9097)
        }
        for invalid in ["192.168.0.1:9097", "remote.example:9097", "0.0.0.0:8080", "localhost:1/foo",
                        "localhost:8080@evil.test", "localhost:-1", "localhost:65536", "localhost:0"] {
            precondition(ClashProbe.loopbackPort(invalid) == nil)
        }
        for state in [ClashStatus.State.healthy, .tunOff, .unavailable, .notRunning] {
            let status = ClashStatus(state: state, checkedAt: Date(timeIntervalSince1970: 300))
            let roundtrip = try JSONDecoder().decode(ClashStatus.self, from: JSONEncoder().encode(status))
            precondition(roundtrip == status)
            precondition(status.requiresClaudeQuit == (state == .notRunning || state == .tunOff))
        }
    }
}
