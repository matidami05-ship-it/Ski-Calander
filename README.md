# Ski Calendar

An iPhone calendar for the calendars you already have (iCloud, Google, Outlook and any others set up on the phone).

- **Days:** every day in one list, with the forecast and a thin line showing where the day's events fall
- **Month:** events in a grid, or one month shaded by how busy each day is
- **Week:** hours or cards
- **Year:** twelve small months, shaded the same way
- Type "Dinner with Sam Friday 6pm for 2 hours at Culver's" and the event fills in
- Tap an empty hour to add an event there
- Repeats, alerts, places, links, notes, duplicate, and "this one" or "this and future" changes
- Combines the same event when it's in two calendars, such as holidays
- Its own alerts before events, with snooze
- Search, six looks, a morning summary notification, and Home Screen and Lock Screen widgets
- iPhone Duo: buttons down the side of the outer display, two panes on the inner one

Invitations are shown, but replies happen in Apple's Calendar app because iOS doesn't let other apps send them.

## Install (TestFlight)

Every push to `main` compiles the app and uploads it to TestFlight.

1. Repo › Settings › Secrets and variables › Actions: `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_CONTENT`, `APPLE_TEAM_ID` (same values as the other Ski apps). The same key unlocks the saved signing certificate in `signing/`, so no new certificate is created.
2. App Store Connect › Apps › **+** › New App, bundle ID `com.skistudio.calendar`, then re-run the workflow.

The `screenshots` file on each run has pictures of the app with sample events.

## Project

SwiftUI, iOS 18 or later. `project.yml` generates the Xcode project with XcodeGen. Weather comes from [Open-Meteo](https://open-meteo.com/).
