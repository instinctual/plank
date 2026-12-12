import Foundation

/// Exercise Foundation's real TLS challenge path for polling and sign-in.
@main
struct PlankServerInfoTests {
    static func main() async throws {
        let ports = CommandLine.arguments.dropFirst().dropLast().compactMap { UInt16($0) }
        precondition(ports.count == 4)
        let hosts = ports.map { HostBookmark(name: "Fixture", address: "127.0.0.1", port: $0) }
        let expectedPin = CommandLine.arguments.last!
        let client = try PlankHTTPClient(host: hosts[0])
        defer { client.cancel() }
        async let poll = PlankHTTPClient.bookmarkStatus(hosts[0])
        let identity = try await client.fetchServerInfo()
        let status = await poll
        precondition(status.state == .online && identity.supportsAuthentication)
        let actualPin = client.serverKey?.map { String(format: "%02x", $0) }.joined()
        precondition(actualPin == expectedPin && client.sessionToken == nil)

        let rejected = await PlankHTTPClient.bookmarkStatus(hosts[1])
        precondition(rejected == .certificateError)
        let weak = try PlankHTTPClient(host: hosts[1])
        defer { weak.cancel() }
        do {
            _ = try await weak.fetchServerInfo()
            fatalError("An undersized RSA key reached sign-in")
        } catch PlankHTTPError.invalidCertificate {
            precondition(weak.serverKey == nil)
        }
        let redirect = try PlankHTTPClient(host: hosts[2])
        defer { redirect.cancel() }
        do {
            _ = try await redirect.fetchServerInfo()
            fatalError("A redirected discovery request was accepted")
        } catch PlankHTTPError.rejected(302, _) {}

        let oversized = try PlankHTTPClient(host: hosts[3])
        defer { oversized.cancel() }
        do {
            _ = try await oversized.fetchServerInfo()
            fatalError("An oversized server-info reply was accepted")
        } catch PlankHTTPError.invalidResponse(let reason) {
            precondition(reason.contains("too much server information"))
        }
        print("Vision HTTPS bookmark polling, sign-in key, certificate refusal, redirects and reply limit passed.")
    }
}
