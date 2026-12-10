# Studio Ulster Service Desk — iOS app

Companion app to the Studio Ulster service desk (Apps Script + Supabase, release 10 or later).

- Log tickets, reply, attach photos and files, rate resolved tickets
- Agents: assigned-to-me list, dashboard, update status / priority / assignee, internal notes and time, change approvals
- Scan asset barcodes, QR labels and serial numbers; read and write NFC stickers
- Check items out to yourself (location, production, due date) and return them; overdue reminders
- Push notifications for ticket updates, SLA warnings and return reminders

Sign-in is Google, restricted to studioulster.com accounts. The server checks every request.

## Building

There is no Mac involved: GitHub Actions builds the app.

- **Every push to `main`** compiles the app (no signing) to catch errors.
- **Actions → Build iOS app → Run workflow** builds, signs and uploads to TestFlight. It also runs on the 1st of each month so testers never hit the 90-day build expiry.

Repository secrets needed for TestFlight builds:

| Secret | What it is |
|---|---|
| `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` | App Store Connect API key (same as the fitness app) |
| `APPLE_TEAM_ID` | Apple Developer team ID |
| `GOOGLE_IOS_CLIENT_ID` | The iOS OAuth client ID from Google Cloud (`….apps.googleusercontent.com`) |
| `DESK_API_URL` | The `…/exec` URL of the service desk's **Mobile API** deployment (Studio Ulster only) |

Server-side setup (Supabase migration, Edge Function, Script Properties) is in `DEPLOY-v10.md` in the service desk code folder.

## Code layout

- `project.yml` — XcodeGen project (bundle ID `com.studioulster.servicedesk`, iOS 17+)
- `Sources/API.swift` — calls server functions with a fresh Google ID token
- `Sources/Session.swift` — sign-in and start-up data
- `Sources/Tickets*.swift`, `NewTicketView.swift` — tickets
- `Sources/ScanView.swift`, `Scanner.swift`, `AssetView.swift`, `LoansView.swift` — scanning, NFC and custody
- `Sources/Push.swift` — push registration and notification taps
