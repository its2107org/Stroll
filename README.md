# Stroll

Ian's walking app for New York, for iPhone.

- **Walk:** add shops, cafés or addresses and Stroll works out the quickest walking order (from where you are or a chosen start; ending anywhere or back at the start), draws the route and gives each leg's time. "Start walking" hands the next leg to Maps.
- **On the way:** places of the kinds Ian likes (coffee, bakeries, wine shops and bars, bookshops, galleries, food shops; editable in Settings) within a short detour of the route, with the extra minutes. One tap adds it.
- **Subway:** live location with every station and its lines on the map; live MTA train times for the nearest stations, station search, a home station for the widget.
- **Weekend:** every Thursday morning Stroll searches the web for things to do that weekend, chosen from Ian's interests. Swipe to like or dismiss (later searches learn from it), add to the walk or the calendar.
- **Ask:** a chat with Claude that can search the web, look places up, build and change the walk, check trains and refresh the weekend picks.
- **Widgets:** Train Times (Home and Lock Screen, any station) and This Weekend. **Siri:** "Next train in Stroll", "Plan a walk in Stroll", "What's on this weekend in Stroll", "Ask Stroll".

## How it works

- Walking routes and place search use MapKit. The order is exact (Held–Karp) up to 12 stops, using Maps' own walking times for small walks and a street-grid estimate otherwise.
- Train times come from the MTA's public GTFS-realtime feeds, read by a small built-in decoder. The station list (`Shared/Resources/stations.json`) is made from the MTA's open data by `scripts/make_stations.py`.
- Ask and the weekend search use Claude (Sonnet, with web search) with Ian's own key; if it's already in Decant or Agenda, Stroll uses that one. The Thursday search runs as a background task; if it hasn't run by 6pm Thursday a reminder appears, and it runs whenever the app is opened Thursday to Sunday.
- SwiftUI, iOS 26.1+, iPhone only. The Xcode project is generated from `project.yml` with XcodeGen.

## Workflows

1. **Set up with Apple**: `check`, `identifiers`, `certificates`, `testers`.
2. **Check build and screenshots**: every push; simulator build, self-check (`-StrollSelfTest`, including the live MTA feed and Maps routes), screenshots to the `screenshots` branch.
3. **Build Stroll**: uploads to TestFlight on every push to `main`, monthly, and on demand.
4. **Refresh subway stations**: rebuilds the station list (twice a year, or on demand).
