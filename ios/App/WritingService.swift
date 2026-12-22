import Foundation
import Observation

struct BackendConnection: Sendable {
    let baseURL: String
    let accessCode: String
    func url(path: String) throws -> URL {
        guard let parts = URLComponents(string: baseURL), parts.scheme == "https",
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil, let root = parts.url else { throw APIError.configuration }
        return root.appendingPathComponent(path)
    }
}

struct WritingRequest: Codable, Sendable {
    var operation: String
    var input: String
    var durationSeconds: Int
    var tone: String
    enum CodingKeys: String, CodingKey {
        case operation, input, tone
        case durationSeconds = "duration_seconds"
    }
}

protocol WritingProviding: Sendable {
    func generate(_ request: WritingRequest, connection: BackendConnection) async throws -> String
}

enum APIError: LocalizedError {
    case configuration, unauthorized, invalidInput, rateLimited, serviceUnavailable, timeout, invalidResponse
    var errorDescription: String? {
        switch self {
        case .configuration: return "文案服务暂未就绪，请联系管理员。"
        case .unauthorized: return "文案服务验证失败，请联系管理员。"
        case .invalidInput: return "请输入 1～10000 字的内容，并检查选项。"
        case .rateLimited: return "请求过于频繁，请稍后重试。"
        case .serviceUnavailable: return "AI 服务暂时不可用，原稿已保留。"
        case .timeout: return "生成超时，请手动重试。"
        case .invalidResponse: return "服务返回了无效结果，原稿已保留。"
        }
    }
}

struct APIClient: WritingProviding {
    // A generation request is never retried automatically.
    func generate(_ request: WritingRequest, connection: BackendConnection) async throws -> String {
        var urlRequest = try makeRequest(connection, path: "api/v1/writing")
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = try JSONEncoder().encode(request)
        let data = try await send(urlRequest)
        struct Reply: Decodable { let text: String }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data),
              !reply.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw APIError.invalidResponse }
        return reply.text
    }

    private func makeRequest(_ connection: BackendConnection, path: String) throws -> URLRequest {
        guard !connection.accessCode.isEmpty else { throw APIError.configuration }
        var request = URLRequest(url: try connection.url(path: path), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 130)
        request.setValue("Bearer \(connection.accessCode)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 130
        config.timeoutIntervalForResource = 135
        let session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await session.data(for: request)
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
            switch http.statusCode {
            case 200: return data
            case 401, 403: throw APIError.unauthorized
            case 422: throw APIError.invalidInput
            case 429: throw APIError.rateLimited
            case 504: throw APIError.timeout
            default: throw APIError.serviceUnavailable
            }
        } catch let error as URLError where error.code == .timedOut {
            throw APIError.timeout
        }
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor @Observable
final class WritingViewModel {
    var operation = "generate"
    var input = ""
    var duration = 60
    var tone = "natural"
    var result = ""
    var error: String?
    private(set) var isLoading = false
    @ObservationIgnored private let client: any WritingProviding
    @ObservationIgnored private var activeID: UUID?
    @ObservationIgnored private var pending: Task<String, Error>?

    init(client: any WritingProviding = APIClient()) { self.client = client }
    var canGenerate: Bool {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.count <= 10000 && !isLoading
    }

    func generate(connection: BackendConnection) async {
        guard canGenerate else { return }
        let id = UUID()
        activeID = id
        isLoading = true
        error = nil
        let request = WritingRequest(operation: operation, input: input.trimmingCharacters(in: .whitespacesAndNewlines), durationSeconds: duration, tone: tone)
        let client = self.client
        let task = Task { try await client.generate(request, connection: connection) }
        pending = task
        defer { if activeID == id { isLoading = false; pending = nil; activeID = nil } }
        do {
            let text = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
            guard activeID == id, !Task.isCancelled else { return }
            result = text
        } catch {
            guard activeID == id, !(error is CancellationError), !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }

    func cancel() {
        activeID = nil
        pending?.cancel()
        pending = nil
        isLoading = false
    }
}
