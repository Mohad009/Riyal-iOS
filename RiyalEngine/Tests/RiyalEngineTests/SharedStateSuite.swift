import Testing

/// Suites that set the process-wide exchange rates, or scan (the rates are in the scan's
/// fingerprint), run inside this one, one suite after another. `.serialized` on a suite
/// orders only its own tests: a rate set by CurrenciesTests while ScanEngineTests ran
/// made an incremental scan read everything, and the test failed now and then on CI.
@Suite(.serialized) enum SharedState {}
