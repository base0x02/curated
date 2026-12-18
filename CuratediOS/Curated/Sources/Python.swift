import Foundation
import JavaScriptCore

/// The app's own Python 3.14 (BeeWare's Python.xcframework, set up by the "Install Python" build phase), for running
/// yt-dlp on the phone (`PhoneDownloader`). Python files are in the bundle's `app/` folder (`Downloader/app`), yt-dlp
/// and friends in its site-packages (`Downloader/app_packages`, fetched by `Downloader/fetch.sh`).
enum Python {
    private static let startResult: String? = {
        let resources = Bundle.main.resourcePath!
        let jsEval: CuratedJSEval = { code in strdup(evaluateJavaScript(String(cString: code)))! }
        guard let error = curated_py_start(resources + "/python", resources + "/app", jsEval) else { return nil }
        defer { free(error) }
        let message = String(cString: error)
        Diagnostics.log("Python didn't start: \(message)")
        return message
    }()

    /// `module.function(argument)` on a background thread, returning its string. Throws with the traceback when
    /// Python raises. Calls can overlap: each takes the GIL, which yt-dlp lets go of while it waits on the network.
    static func call(_ module: String, _ function: String, _ argument: String) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                if let error = startResult {
                    continuation.resume(throwing: PythonError(message: "Python didn't start: \(error)"))
                    return
                }
                let raw = curated_py_call(module, function, argument)
                let text = String(cString: raw)
                free(raw)
                if text.hasPrefix("!") {
                    continuation.resume(throwing: PythonError(message: String(text.dropFirst())))
                } else {
                    continuation.resume(returning: text)
                }
            }
        }
    }

    /// Runs a script in a fresh JavaScriptCore context and returns what it `console.log`s, or "!message" if it
    /// throws. yt-dlp's YouTube challenge solver comes here (`curated_jsc.py`) in place of Deno.
    nonisolated static func evaluateJavaScript(_ code: String) -> String {
        let context = JSContext()!
        var output = ""
        var failure: String?
        context.exceptionHandler = { _, value in failure = value?.toString() ?? "unknown error" }
        let log: @convention(block) () -> Void = {
            let parts: [String] = (JSContext.currentArguments() ?? []).map { (($0 as? JSValue)?.toString()) ?? "" }
            output += parts.joined(separator: " ") + "\n"
        }
        let console = JSValue(newObjectIn: context)!
        console.setObject(log, forKeyedSubscript: "log" as NSString)
        context.setObject(console, forKeyedSubscript: "console" as NSString)
        context.evaluateScript(code)
        if let failure { return "!" + failure }
        return output
    }
}

struct PythonError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
