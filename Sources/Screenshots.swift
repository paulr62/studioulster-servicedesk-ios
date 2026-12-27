#if SCREENSHOTS
import Foundation

/// Sample data for the automated screenshot build. Compiled only when the SCREENSHOTS flag is set
/// (the GitHub screenshot job), never into TestFlight builds. Launch with `-screen <name>`.
enum ScreenshotMode {
    static var screen: String? { UserDefaults.standard.string(forKey: "screen") }
    static var isOn: Bool { screen != nil }

    /// The tab to start on, applied before the first frame so the tab view never has to switch.
    static var initialTab: Router.Tab {
        switch screen {
        case "tickets", "ticket", "new": return .tickets
        case "scan", "asset": return .scan
        case "loans": return .loans
        case "more": return .more
        default: return .home
        }
    }

    /// Sheets open once the tabs are on screen.
    @MainActor
    static func route(_ router: Router) async {
        try? await Task.sleep(for: .milliseconds(800))
        switch screen {
        case "ticket": router.sheetTicket = "T-1042"
        case "asset": router.sheetAsset = "AST-0107"
        case "new": router.sheetNewTicket = true
        default: break
        }
    }
}

enum MockData {
    private static func ago(_ minutes: Double) -> JSON { .string(Fmt.isoString(Date().addingTimeInterval(-minutes * 60))) }
    private static func ahead(_ minutes: Double) -> JSON { .string(Fmt.isoString(Date().addingTimeInterval(minutes * 60))) }
    private static func day(_ offset: Int) -> JSON {
        .string(Fmt.ymd(Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date()))
    }

    static let boot: JSON = [
        "email": "sam.taylor@studioulster.com", "userRole": "Agent", "version": "10.0.0",
        "canLinkCodes": true, "deskUrl": "https://script.google.com/a/macros/studioulster.com/s/DEMO/exec",
        "priorities": ["P1 - Critical", "P2 - High", "P3 - Medium", "P4 - Low"],
        "domains": ["IT & Network", "Stage Systems", "Facilities", "Software"],
        "impacts": ["Shoot stopped", "Shoot at risk", "No impact", "Unknown"],
        "assignees": [["email": "sam.taylor@studioulster.com", "name": "Sam Taylor"],
                      ["email": "jordan.lee@studioulster.com", "name": "Jordan Lee"]],
        "maxUploadBytes": 10_000_000, "unreadNotices": 3,
        "preferences": ["push": true, "status": true, "notes": true, "digest": false],
        "workflows": ["Incident": ["New", "In Progress", "On Hold", "Resolved", "Closed"],
                      "Service Request": ["New", "In Progress", "Fulfilled", "Closed"],
                      "Change": ["New", "Awaiting Approval", "Scheduled", "Completed", "Rejected"],
                      "Maintenance": ["New", "Scheduled", "In Progress", "Completed"]]
    ]

    private static func ticket(_ id: String, _ num: String, _ title: String, status: String, priority: String,
                               type: String = "Incident", updated: Double, sla: JSON) -> JSON {
        ["id": .string(id), "ticket_number": .string(num), "title": .string(title), "status": .string(status),
         "priority": .string(priority), "type": .string(type), "updated": ago(updated), "created": ago(updated + 90), "sla": sla]
    }

    static var tickets: [JSON] {
        [
            ticket("T-1042", "INC-1042", "VP2 render node 07 dropped off the 2110 network", status: "In Progress", priority: "P1 - Critical",
                   updated: 12, sla: ["due": ahead(45), "atRisk": true]),
            ticket("T-1039", "INC-1039", "Brompton processor on VP1 showing a frame-rate warning", status: "New", priority: "P2 - High",
                   updated: 38, sla: ["due": ago(20), "breached": true]),
            ticket("T-1036", "REQ-1036", "New starter laptop for the art department", status: "In Progress", priority: "P3 - Medium",
                   type: "Service Request", updated: 140, sla: ["due": ahead(60 * 26)]),
            ticket("T-1031", "CHG-1031", "Firmware update for the Mocap stage switches", status: "Awaiting Approval", priority: "P3 - Medium",
                   type: "Change", updated: 300, sla: ["due": ahead(60 * 50), "paused": true]),
            ticket("T-1027", "INC-1027", "Printer in the production office is offline", status: "On Hold", priority: "P4 - Low",
                   updated: 60 * 20, sla: ["due": ahead(60 * 70)])
        ]
    }

    static var ticketDetail: JSON {
        ["ticket": [
            "id": "T-1042", "ticket_number": "INC-1042", "version": 4,
            "title": "VP2 render node 07 dropped off the 2110 network",
            "status": "In Progress", "priority": "P1 - Critical", "type": "Incident",
            "assignee": "sam.taylor@studioulster.com", "requester_email": "jordan.lee@studioulster.com",
            "created": ago(110), "updated": ago(12), "domain": "Stage Systems", "shoot_impact": "Shoot at risk",
            "production": "Northern Lights", "stage": "VP2", "asset_id": "AST-0107",
            "desc": "Node 07 lost its PTP lock during the morning block and is no longer showing in the frustum. The other nodes are fine.",
            "sla": ["due": ahead(45), "atRisk": true],
            "canEdit": true, "canRate": false,
            "attachments": [["name": "ptp-status.png", "size": 248_000, "file_id": "F1"]],
            "timeline": [
                ["author_email": "automation", "t": ago(110), "txt": "Ticket created from the mobile app."],
                ["author_email": "jordan.lee@studioulster.com", "t": ago(100), "txt": "It dropped out mid-take. We've moved to the backup node for now."],
                ["author_email": "sam.taylor@studioulster.com", "t": ago(40), "txt": "Checked the switch port, link is up. Re-seating the DPU cable next.", "isInternal": true],
                ["author_email": "sam.taylor@studioulster.com", "t": ago(12), "txt": "On my way to VP2 now. I'll update you in 15 minutes."]
            ]
        ], "children": []]
    }

    private static func asset(_ id: String, _ desc: String, serial: String, custody: JSON) -> JSON {
        ["id": .string(id), "description": .string(desc), "serial_number": .string(serial), "status": "Active", "version": 3,
         "category": "Camera & Tracking", "manufacturer": "Sony", "location": "IT Stores", "custody": custody]
    }

    static var loans: [JSON] {
        [
            asset("AST-0107", "Sony FX6 camera body", serial: "FX6-4471", custody: [
                "state": "Out", "holder_email": "sam.taylor@studioulster.com", "holder_name": "Sam Taylor",
                "location_name": "VP2", "production_name": "Northern Lights", "out_at": ago(60 * 26), "due_back": day(0)]),
            asset("AST-0212", "Vive Mars tracker kit", serial: "VMT-0912", custody: [
                "state": "Out", "holder_email": "jordan.lee@studioulster.com", "holder_name": "Jordan Lee",
                "location_name": "Mocap stage", "out_at": ago(60 * 72), "due_back": day(-2)]),
            asset("AST-0044", "DJI RS 4 Pro gimbal", serial: "RS4-1180", custody: [
                "state": "Out", "holder_email": "sam.taylor@studioulster.com", "holder_name": "Sam Taylor",
                "location_name": "Off site", "out_at": ago(60 * 5), "due_back": day(5)])
        ]
    }

    static var assetDetail: JSON {
        var a = loans[0]
        if case .object(var o) = a {
            o["codes"] = [["value": "NFC:04A1B2C3D4E5F6", "kind": "nfc"], ["value": "4548736130821", "kind": "barcode"]]
            o["owner_email"] = "it@studioulster.com"
            a = .object(o)
        }
        return ["asset": a, "canLink": true, "canEdit": true, "canCustody": true, "history": [
            ["action": "Check out", "at": ago(60 * 26), "holder_email": "sam.taylor@studioulster.com", "location_name": "VP2", "due_back": day(0)],
            ["action": "Check in", "at": ago(60 * 50), "actor_email": "jordan.lee@studioulster.com", "location_name": "IT Stores"],
            ["action": "Link code", "at": ago(60 * 24 * 9), "actor_email": "sam.taylor@studioulster.com", "code": "NFC:04A1B2C3D4E5F6"]
        ]]
    }

    static func respond(_ fn: String, _ args: [JSON]) -> JSON {
        switch fn {
        case "fetchAsyncBootData": return boot
        case "listTickets": return ["items": .array(tickets), "hasMore": false]
        case "getDashboard": return ["active": 14, "critical": 2, "unassigned": 3, "breached": 1, "atRisk": 4, "pendingApproval": 1]
        case "getTicket": return ticketDetail
        case "myLoans": return ["items": .array(loans.filter { $0["custody"]["holder_email"].string.hasPrefix("sam") }), "today": day(0)]
        case "listLoans":
            let mine = args.first?["mine"].bool == true
            return ["items": .array(mine ? loans.filter { $0["custody"]["holder_email"].string.hasPrefix("sam") } : loans), "today": day(0)]
        case "getAsset": return assetDetail
        case "getNoticeCount": return ["unread": 3]
        case "v8Query": return ["items": [
            ["id": "N1", "title": "INC-1042 was assigned to you", "status": "Unread", "created": ago(15), "ticket_id": "T-1042", "version": 1],
            ["id": "N2", "title": "SLA warning: INC-1039 is due soon", "status": "Unread", "created": ago(50), "ticket_id": "T-1039", "version": 1],
            ["id": "N3", "title": "CHG-1031 needs your approval", "status": "Read", "created": ago(300), "ticket_id": "T-1031", "version": 1]]]
        case "listLocations": return ["items": [["id": "LOC-VP1", "name": "VP1", "status": "Managed"], ["id": "LOC-VP2", "name": "VP2", "status": "Managed"],
                                                ["id": "LOC-IT", "name": "IT Stores", "status": "Managed"]]]
        case "listActiveProductions": return ["items": [["id": "PRD-1", "title": "Northern Lights"]]]
        default: return ["items": [], "success": true]
        }
    }
}
#endif
