import Foundation

/// Free Google Translate web endpoint (`client=gtx`) — no API key, no
/// account, no billing.
///
/// UNOFFICIAL: this is the endpoint the Google Translate web client
/// uses, not the Cloud Translation API. Google can rate-limit it
/// (HTTP 429) or block it at any time, and it may stop working
/// without warning. The keyboard surfaces every failure as a plain
/// message and never hangs on it.
///
/// Swappable by design: the keyboard only depends on
/// `translate(_:to:completion:)`, so a key-based engine (Google
/// Cloud, Microsoft Translator) can replace this file later without
/// touching the keyboard UI.
enum GoogleFreeTranslator {

    enum TranslateError: Error {
        /// Nothing to translate.
        case empty
        /// HTTP status other than 200 (e.g. 429 = rate-limited).
        case httpStatus(Int)
        /// 200 but the body is not the expected JSON shape.
        case badResponse
        /// URLSession error (offline, no Allow Full Access, timeout).
        case network(Error)

        /// Plain Indonesian message for the keyboard result label.
        var userMessage: String {
            switch self {
            case .empty:
                return "Ketik dulu teks yang mau diterjemah."
            case .httpStatus(let code) where code == 429:
                return "Google membatasi sementara (429) — coba lagi sebentar lagi."
            case .httpStatus(let code):
                return "Terjemahan gagal (HTTP \(code)) — coba lagi."
            case .badResponse:
                return "Respons Google tidak bisa dibaca — coba lagi."
            case .network:
                return "Tidak ada koneksi — cek internet / Allow Full Access."
            }
        }
    }

    /// Translates `text` into `target` (BCP 47, e.g. "en", "id").
    /// Source language is auto-detected; the detected code comes back
    /// as `detected` (e.g. "id"). Completion always runs on main.
    ///
    /// v1.9.2: HTTP 429 (Google rate-limiting the shared endpoint)
    /// is retried automatically — up to 3 retries with exponential
    /// backoff (2s, 4s, 8s) — before giving up. `onRetry` is called
    /// on main with (attempt, maxAttempts) before each retry so the
    /// UI can show "Mencoba lagi…". Other failures return at once.
    static func translate(_ text: String, to target: String,
                          onRetry: ((Int, Int) -> Void)? = nil,
                          completion: @escaping (Result<(text: String, detected: String?), TranslateError>) -> Void) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            completion(.failure(.empty))
            return
        }
        var comps = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        comps.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: target),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: text),
        ]
        guard let url = comps.url else {
            completion(.failure(.badResponse))
            return
        }
        var request = URLRequest(url: url, timeoutInterval: 10)
        // The endpoint expects a browser-like client; a bare
        // URLSession user-agent gets a 429 even on a clean IP.
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 26_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.1 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent")
        let maxAttempts = 4 // 1 initial + 3 retries
        let backoffs: [TimeInterval] = [2, 4, 8]
        func attempt(_ number: Int) {
            URLSession.shared.dataTask(with: request) { data, response, error in
                DispatchQueue.main.async {
                    if let error = error {
                        completion(.failure(.network(error)))
                        return
                    }
                    guard let http = response as? HTTPURLResponse else {
                        completion(.failure(.badResponse))
                        return
                    }
                    // v1.9.2: 429 is transient — wait and try again
                    // instead of failing at once.
                    if http.statusCode == 429, number < maxAttempts {
                        onRetry?(number, maxAttempts)
                        let delay = backoffs[number - 1]
                        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                            attempt(number + 1)
                        }
                        return
                    }
                    guard http.statusCode == 200, let data = data else {
                        completion(.failure(.httpStatus(http.statusCode)))
                        return
                    }
                    // Shape: [[["translated","original",...],...],null,"id",...]
                    // First element = segments; each segment's [0] is the
                    // translated chunk; index [2] is the detected source.
                    guard let json = try? JSONSerialization.jsonObject(with: data) as? [Any],
                          let segments = json.first as? [Any] else {
                        completion(.failure(.badResponse))
                        return
                    }
                    var out = ""
                    for segment in segments {
                        if let parts = segment as? [Any], let chunk = parts.first as? String {
                            out += chunk
                        }
                    }
                    guard !out.isEmpty else {
                        completion(.failure(.badResponse))
                        return
                    }
                    let detected = json.count > 2 ? json[2] as? String : nil
                    completion(.success((out, detected)))
                }
            }.resume()
        }
        attempt(1)
    }
}
