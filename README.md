# Geo Corridor Lab

Tests [geo_corridor](https://pub.dev/packages/geo_corridor) on a real phone: draw one or more routes on a map, go
there, and share the log when something is wrong. The map is OpenStreetMap, without an API key.

## Install

Always in release mode: iOS does not start a debug app in the background.

    flutter run --release

On the first start press **Fix** on every problem shown above the map. On iOS "always" can only be chosen in the
settings the app opens.

To test a local copy of geo_corridor, create a `pubspec_overrides.yaml`, which is not in git:

```yaml
dependency_overrides:
  geo_corridor:
    path: ../geo_corridor
```

Do not commit the `pubspec.lock` this changes.

## Test

1. **Draw** a route: tap the map point by point, along the roads you will take, then
   *Save the route*. Tapping a point removes it.
2. For a second way to the same place, open the menu of the first route and choose
   *Draw another one that begins like it*. Remove the points after the fork and tap on.
3. **Choose** one or more routes in the list, then *Follow*. The numbers are the order in which the
   package gets them: on a road they share, number 1 counts.
4. Go there. Press **Note what happened** when you really change the route, leave, return or arrive:
   the log then has the truth next to what the package thought.
5. **Log** (top right) > share icon: one file with everything.

To test with the app closed, follow a route and swipe the app away. To test geofences alone with the
app open, turn off *Use live locations while the app is open* in the settings.

*Test single geofences* in the menu is for geofences without a route: tap the map, choose a radius.
Tap its center to remove it.

Every route has a color, and so do its geofences; they are darker while the package thinks you are in
them. Blue is you, the dotted line where you were, orange the events and the geofence around you while
you are away from all routes, purple your single geofences. The menu hides and shows the geofences of
the routes.

## The log

> **The log contains exact locations**, with times: where you drove, and probably where you live. Do
> not attach it to a public issue. Share only the lines that matter, without the coordinates.

Each line: time, `app` or `bg` (the background handler) with the process id, kind, message.

| Kind | |
|---|---|
| `LOCATION` | Every location, and how far from each route it really is |
| `PACKAGE` | Every geofence event and decision of geo_corridor |
| `STREAM`, `EVENT` | Route events the app and the background handler got |
| `FENCE` | Events of your own geofences |
| `MARK` | What you noted on the way |
| `DEVICE` | Permissions, battery settings, and why Android ended the app before |
| `LIFE`, `ALIVE` | Opened, closed, and gaps in which the system paused the app |
| `ACTION`, `USER`, `ERROR`, `START` | |

### On a computer

With the phone connected, also for a release build:

    python3 tool/pull_log.py            # Android
    python3 tool/pull_log.py ios NAME   # iOS, with the name or id of the phone

It puts everything in one file in `drives/`, which is not in git. The app does not have to be open.
`--since 14:30` takes only what happened today from then on.

The log contains your locations. It stays on the phone until you share or fetch it. On Android it is
in the shared storage, where other apps cannot read it but a computer with USB debugging can.

## License

Apache 2.0, see [LICENSE](LICENSE).
