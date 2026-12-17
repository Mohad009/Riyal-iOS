import Testing

/// Suites that set the process-wide exchange rates or custom categories, or scan (the
/// rates are in the scan's fingerprint), run inside this one, one suite after another.
/// `.serialized` on a suite orders only its own tests: a rate set by CurrenciesTests while
/// ScanEngineTests ran made an incremental scan read everything, and StoreTests read a
/// custom category another suite had just cleared; both failed now and then.
@Suite(.serialized) enum SharedState {}
