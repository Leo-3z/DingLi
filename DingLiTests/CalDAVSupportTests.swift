import XCTest
#if canImport(DingLiCore)
@testable import DingLiCore
#endif

final class CalDAVSupportTests: XCTestCase {
    func testConfigurationNormalizesDingTalkHostAndRejectsInsecureRemoteHTTP() throws {
        let configuration = CalDAVConfiguration(
            server: "calendar.dingtalk.com",
            username: "user@example.com",
            password: "secret"
        )
        try expectEqual(try configuration.normalizedBaseURL().absoluteString, "https://calendar.dingtalk.com/dav/")

        let insecure = CalDAVConfiguration(
            server: "http://calendar.example.com",
            username: "user",
            password: "secret"
        )
        try expectThrowsError(try insecure.normalizedBaseURL())
    }

    func testMultistatusParsesPrincipalHomeAndCalendarData() throws {
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <d:multistatus xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">
          <d:response>
            <d:href>/dav/principals/lin/</d:href>
            <d:propstat>
              <d:prop>
                <d:current-user-principal><d:href>/dav/principals/lin/</d:href></d:current-user-principal>
                <c:calendar-home-set><d:href>/dav/calendars/lin/</d:href></c:calendar-home-set>
              </d:prop>
              <d:status>HTTP/1.1 200 OK</d:status>
            </d:propstat>
          </d:response>
          <d:response>
            <d:href>/dav/calendars/lin/work.ics</d:href>
            <d:propstat>
              <d:prop>
                <d:getetag>"abc"</d:getetag>
                <c:calendar-data><![CDATA[BEGIN:VCALENDAR
        BEGIN:VEVENT
        UID:1
        DTSTART:20261228T010000Z
        DTEND:20261228T020000Z
        SUMMARY:测试会议
        END:VEVENT
        END:VCALENDAR]]></c:calendar-data>
              </d:prop>
              <d:status>HTTP/1.1 200 OK</d:status>
            </d:propstat>
          </d:response>
        </d:multistatus>
        """
        let responses = DAVMultistatusParser.parse(Data(xml.utf8))
        try expectEqual(responses.count, 2)

        let base = URL(string: "https://calendar.dingtalk.com/dav/")!
        try expectEqual(
            DAVMultistatusParser.hrefProperty(named: "calendar-home-set", in: responses[0]),
            "/dav/calendars/lin/"
        )
        let dataText = responses[1].successfulProperties["calendar-data"]?.allText ?? ""
        try expectTrue(dataText.contains("BEGIN:VCALENDAR"))
        try expectTrue(dataText.contains("UID:1"))
        try expectEqual(
            DAVMultistatusParser.resolvedURL(href: responses[1].href, relativeTo: base)?.path,
            "/dav/calendars/lin/work.ics"
        )
    }

    func testMultigetRequestEscapesHrefs() throws {
        let body = CalDAVRequests.multiget(hrefs: ["/dav/a.ics", "/dav/a&b.ics"])
        try expectTrue(body.contains("<d:href>/dav/a.ics</d:href>"))
        try expectTrue(body.contains("<d:href>/dav/a&amp;b.ics</d:href>"))
    }
}
