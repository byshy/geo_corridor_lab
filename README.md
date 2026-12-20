# Geo Corridor Lab

Tests [geo_corridor](../geo_corridor) on a real phone: draw a route or place geofences on a map, go
there, and share the log when something is wrong. The map is OpenStreetMap, without an API key.

## Install

Always in release mode: iOS does not start a debug app in the background.

    flutter run --release

On the first start press **Fix** on every red line. On iOS "always" can only be chosen in the
settings the app opens.

## Test

1. **Route**: tap the map point by point, along the roads you will take, then *Follow this route*.
   The bookmark icon saves the drawn route under a name and opens saved ones.
2. **Geofence**: tap the map, choose a radius. Tap its center to remove it.
3. Go there. Press the **flag** when you really leave the route, return or arrive: the log then has
   the truth next to what the package thought.
4. **Log** (top right) > share icon: one file with everything.

To test with the app closed, start a route and swipe the app away. To test geofences alone with the
app open, turn off *Pass locations to the package* in the settings.

On the map: indigo is the active route, red where you were, blue circles the geofences registered
now (green inside: the package thinks you are in it), orange the one around you while off the route,
purple your own geofences. Before you start, the blue circles are all the geofences the route will use,
and the green one is the arrival. The layers button hides and shows the geofences of the route.

## The log

Each line: time, `app` or `bg` (the background handler) with the process id, kind, message.

| Kind | |
|---|---|
| `LOCATION` | Every location, and how far from the route it really is |
| `PACKAGE` | Every geofence event and decision of geo_corridor |
| `STREAM`, `EVENT` | Route events the app and the background handler got |
| `FENCE` | Events of your own geofences |
| `MARK` | What you wrote with the flag |
| `DEVICE` | Permissions, battery settings, and why Android ended the app before |
| `LIFE`, `ALIVE` | Opened, closed, and gaps in which the system paused the app |
| `ACTION`, `USER`, `ERROR`, `START` | |

It contains your locations and is only shared when you share it.
