import Foundation

struct CalDAVConfiguration: Sendable {
    let server: String
    let username: String
    let password: String

    func normalizedBaseURL() throws -> URL {
        var value = server.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else {
            throw CalDAVError.invalidServer
        }
        if !value.lowercased().hasPrefix("http://") && !value.lowercased().hasPrefix("https://") {
            value = "https://" + value
        }
        guard var components = URLComponents(string: value),
              let host = components.host,
              !host.isEmpty else {
            throw CalDAVError.invalidServer
        }
        if components.scheme?.lowercased() != "https" &&
            components.scheme?.lowercased() != "http" {
            throw CalDAVError.invalidServer
        }
        if components.scheme?.lowercased() == "http" &&
            host.lowercased() != "localhost" &&
            host != "127.0.0.1" {
            throw CalDAVError.secureConnectionRequired
        }
        components.query = nil
        components.fragment = nil
        if host.lowercased().hasSuffix("calendar.dingtalk.com") &&
            (components.path.isEmpty || components.path == "/" || components.path == "/dav") {
            components.path = "/dav/"
        } else if components.path.isEmpty {
            components.path = "/"
        }
        guard let url = components.url else {
            throw CalDAVError.invalidServer
        }
        return url
    }
}

enum CalDAVError: LocalizedError {
    case invalidServer
    case secureConnectionRequired
    case missingCredentials
    case unauthorized
    case forbidden
    case invalidResponse
    case unsupportedServer
    case noCalendars
    case server(status: Int, message: String)
    case transport(String)

    var errorDescription: String? {
        switch self {
        case .invalidServer:
            return "服务器地址无效"
        case .secureConnectionRequired:
            return "为避免账号泄露，仅允许使用 HTTPS 服务器"
        case .missingCredentials:
            return "请填写钉钉 CalDAV 用户名和密码"
        case .unauthorized:
            return "账号或专用密码不正确，请在钉钉日历中重新生成 CalDAV 凭据"
        case .forbidden:
            return "当前凭据没有读取日历的权限"
        case .invalidResponse:
            return "服务器返回了无法识别的日历数据"
        case .unsupportedServer:
            return "该服务器不支持标准的 CalDAV 日历发现"
        case .noCalendars:
            return "连接成功，但没有找到可读取的日历"
        case let .server(status, message):
            return message.isEmpty ? "服务器返回错误（\(status)）" : "服务器返回错误（\(status)）：\(message)"
        case let .transport(message):
            return "网络连接失败：\(message)"
        }
    }
}

struct HTTPResult {
    let data: Data
    let response: HTTPURLResponse

    var statusCode: Int {
        response.statusCode
    }
}

private final class RedirectBlocker: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

final class CalDAVHTTPClient {
    private let configuration: CalDAVConfiguration
    private let normalizedBaseURL: URL

    init(configuration: CalDAVConfiguration) throws {
        self.configuration = configuration
        normalizedBaseURL = try configuration.normalizedBaseURL()
    }

    var baseURL: URL {
        normalizedBaseURL
    }

    func send(
        method: String,
        url: URL,
        headers: [String: String] = [:],
        body: Data? = nil
    ) async throws -> HTTPResult {
        var currentURL = url
        var redirectCount = 0

        while true {
            var request = URLRequest(url: currentURL)
            request.httpMethod = method
            request.httpBody = body
            request.timeoutInterval = 25
            request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            request.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.setValue("application/xml, text/calendar, */*", forHTTPHeaderField: "Accept")
            request.setValue(basicAuthorization, forHTTPHeaderField: "Authorization")
            for (key, value) in headers {
                request.setValue(value, forHTTPHeaderField: key)
            }

            let sessionConfiguration = URLSessionConfiguration.ephemeral
            sessionConfiguration.waitsForConnectivity = true
            sessionConfiguration.timeoutIntervalForRequest = 25
            sessionConfiguration.timeoutIntervalForResource = 45
            sessionConfiguration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            let session = URLSession(
                configuration: sessionConfiguration,
                delegate: RedirectBlocker(),
                delegateQueue: nil
            )

            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await session.data(for: request)
                session.finishTasksAndInvalidate()
            } catch {
                session.invalidateAndCancel()
                throw CalDAVError.transport(error.localizedDescription)
            }

            guard let httpResponse = response as? HTTPURLResponse else {
                throw CalDAVError.invalidResponse
            }

            if [301, 302, 303, 307, 308].contains(httpResponse.statusCode),
               let location = httpResponse.value(forHTTPHeaderField: "Location"),
               let redirected = URL(string: location, relativeTo: currentURL)?.absoluteURL {
                guard redirectCount < 5,
                      redirected.scheme?.lowercased() == "https",
                      redirected.host?.lowercased() == currentURL.host?.lowercased() else {
                    throw CalDAVError.unsupportedServer
                }
                currentURL = redirected
                redirectCount += 1
                continue
            }

            return HTTPResult(data: data, response: httpResponse)
        }
    }

    private var basicAuthorization: String {
        let raw = "\(configuration.username):\(configuration.password)"
        return "Basic " + Data(raw.utf8).base64EncodedString()
    }
}

final class DAVNode {
    let name: String
    let attributes: [String: String]
    var children: [DAVNode] = []
    var text: String = ""

    init(name: String, attributes: [String: String] = [:]) {
        self.name = name
        self.attributes = attributes
    }

    var allText: String {
        if children.isEmpty {
            return text
        }
        return text + children.map(\.allText).joined()
    }

    func firstDescendant(named name: String) -> DAVNode? {
        let lowered = name.lowercased()
        if self.name.lowercased() == lowered {
            return self
        }
        for child in children {
            if let result = child.firstDescendant(named: name) {
                return result
            }
        }
        return nil
    }

    func descendants(named name: String) -> [DAVNode] {
        let lowered = name.lowercased()
        var result: [DAVNode] = []
        if self.name.lowercased() == lowered {
            result.append(self)
        }
        for child in children {
            result.append(contentsOf: child.descendants(named: name))
        }
        return result
    }
}

private final class DAVXMLTreeBuilder: NSObject, XMLParserDelegate {
    var root: DAVNode?
    private var stack: [DAVNode] = []

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let localName = elementName.split(separator: ":").last.map(String.init) ?? elementName
        let node = DAVNode(name: localName, attributes: attributeDict)
        if let parent = stack.last {
            parent.children.append(node)
        } else {
            root = node
        }
        stack.append(node)
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        stack.last?.text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let value = String(data: CDATABlock, encoding: .utf8) {
            stack.last?.text += value
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        _ = stack.popLast()
    }
}

struct DAVResponse {
    let href: String
    let successfulProperties: [String: DAVNode]
}

enum DAVMultistatusParser {
    static func parse(_ data: Data) -> [DAVResponse] {
        let parser = XMLParser(data: data)
        let builder = DAVXMLTreeBuilder()
        parser.delegate = builder
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        guard parser.parse(), let root = builder.root else {
            return []
        }

        return root.descendants(named: "response").compactMap { responseNode in
            guard let href = responseNode.children.first(where: { $0.name.lowercased() == "href" })?
                .allText.trimmingCharacters(in: .whitespacesAndNewlines),
                  !href.isEmpty else {
                return nil
            }

            var properties: [String: DAVNode] = [:]
            for propstat in responseNode.children.filter({ $0.name.lowercased() == "propstat" }) {
                let status = propstat.children.first(where: { $0.name.lowercased() == "status" })?
                    .allText ?? ""
                if !status.isEmpty && !status.contains(" 200 ") {
                    continue
                }
                guard let prop = propstat.children.first(where: { $0.name.lowercased() == "prop" }) else {
                    continue
                }
                for child in prop.children {
                    properties[child.name.lowercased()] = child
                }
            }
            return DAVResponse(href: href, successfulProperties: properties)
        }
    }

    static func hrefProperty(named name: String, in response: DAVResponse) -> String? {
        response.successfulProperties[name.lowercased()]?
            .firstDescendant(named: "href")?
            .allText
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func resolvedURL(href: String, relativeTo baseURL: URL) -> URL? {
        if let absolute = URL(string: href), absolute.scheme != nil {
            return absolute
        }
        return URL(string: href, relativeTo: baseURL)?.absoluteURL
    }

    static func normalizedURLKey(_ url: URL) -> String {
        var value = url.absoluteString
        while value.hasSuffix("/") {
            value.removeLast()
        }
        return value.lowercased()
    }
}

enum CalDAVRequests {
    static let principalDiscovery = """
    <?xml version="1.0" encoding="utf-8"?>
    <d:propfind xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">
      <d:prop>
        <d:current-user-principal/>
        <c:calendar-home-set/>
      </d:prop>
    </d:propfind>
    """

    static let homeSet = """
    <?xml version="1.0" encoding="utf-8"?>
    <d:propfind xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">
      <d:prop>
        <c:calendar-home-set/>
      </d:prop>
    </d:propfind>
    """

    static let calendars = """
    <?xml version="1.0" encoding="utf-8"?>
    <d:propfind xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav" xmlns:a="http://apple.com/ns/ical/">
      <d:prop>
        <d:resourcetype/>
        <d:displayname/>
        <c:supported-calendar-component-set/>
        <a:calendar-color/>
      </d:prop>
    </d:propfind>
    """

    static let calendarEntries = """
    <?xml version="1.0" encoding="utf-8"?>
    <d:propfind xmlns:d="DAV:">
      <d:prop>
        <d:getetag/>
        <d:resourcetype/>
      </d:prop>
    </d:propfind>
    """

    static func calendarQuery(rangeStart: String, rangeEnd: String) -> String {
        """
        <?xml version="1.0" encoding="utf-8"?>
        <c:calendar-query xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">
          <d:prop>
            <d:getetag/>
            <c:calendar-data/>
          </d:prop>
          <c:filter>
            <c:comp-filter name="VCALENDAR">
              <c:comp-filter name="VEVENT">
                <c:time-range start="\(rangeStart)" end="\(rangeEnd)"/>
              </c:comp-filter>
            </c:comp-filter>
          </c:filter>
        </c:calendar-query>
        """
    }

    static func multiget(hrefs: [String]) -> String {
        let hrefXML = hrefs.map { "<d:href>\(xmlEscaped($0))</d:href>" }.joined()
        return """
        <?xml version="1.0" encoding="utf-8"?>
        <c:calendar-multiget xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">
          <d:prop>
            <d:getetag/>
            <c:calendar-data/>
          </d:prop>
          \(hrefXML)
        </c:calendar-multiget>
        """
    }

    static func xmlEscaped(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
