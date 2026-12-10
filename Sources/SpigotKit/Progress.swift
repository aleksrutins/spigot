import Foundation

/// Receives progress reports from long-running install/remove work.
/// The CLI conforms with its terminal Spinner; the GUI conforms with a
/// reporter that publishes progress into its model. The kit itself never
/// renders anything.
public protocol ProgressReporting: AnyObject, Sendable {
    func setMessage(_ message: String)
    func setProgressText(_ progressText: String?)
    func renderNow()
    func pause()
    func resume()
}
