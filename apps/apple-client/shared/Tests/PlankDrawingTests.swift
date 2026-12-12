// Run the shared descriptor and registry fixtures in a single Swift compilation.
@main
enum PlankDrawingTests {
    static func main() throws {
        PlankDrawingHandoffTests.main()
        PlankDrawingMigrationTests.main()
        PlankDrawingTrustStateTests.main()
        PlankRelayPickerTests.main()
        try PlankRelayTransportTests.main()
    }
}
