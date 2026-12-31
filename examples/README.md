# Make an Overview island

An island is the illustration behind the date and monthly balance on Overview. Pick the dates in the app or include them in a JSON file. The same file can hold a whole season of drawings.

**For animated designs**, open the [layer and motion guide](ANIMATION.md). You can download [Flying lap](Flying-lap.island.json) or [Lotus pond](Lotus-pond.island.json) and preview both without changing the date. Use the [JSON schema](island-v2.schema.json) in your editor.

![Race weekend changes from sun to floodlights](../docs/readme/race.png)

**Try it on your phone.** Download [Race weekend](Race-weekend.island.json) with GitHub’s **Download raw file** button. In **Settings → Overview islands**, tap the file icon. Pick the JSON, step through both drawings and choose **Save island**. The preview works on weekdays too.

| File | Try this |
| --- | --- |
| [Race weekend](Race-weekend.island.json) | Leave **Use schedule from file** on. Saturdays and Sundays run from noon to 22:00. The floodlights come on at 18:00. |
| [Fewa Lake](Fewa.island.json) | Choose **Everyday backdrop** for alternating drawings. A celebration takes priority. |
| [Fewa through the day](Fewa-day.island.json) | Watch the light change at 06:00, 10:00, 16:00 and 18:00. |
| [Apex](Apex.theme.json) | Compare both modes, then apply the racing palette. |
| [Juniper](Juniper.theme.json) | Try the original two-colour file format. |

## Make the race calendar yours

Race weekend is a recurring illustration. For a real season, check the organiser’s calendar and convert session times to your phone’s local time. The app reads a copy of your file and has no live race feed. Import a revised copy and remove the old one if a weekend moves.

In [Race weekend](Race-weekend.island.json), replace the value of `metadata.schedule` with **one** of the objects below. Keep `version`, `name` and `scenes` at the top level.

### A weekly window

```json
{
  "calendar": "ad",
  "start": "2026-01-01",
  "until": "2026-12-31",
  "repeat": "weekly",
  "weekdays": [6, 7],
  "from": "12:00",
  "to": "22:00"
}
```

Use `once` for one day, `daily` for a backdrop or `yearly` for an anniversary. Include `weekdays` only with `weekly`. Monday is 1 and Sunday is 7. The first and last dates count. Omit `until` to keep a repeating schedule going.

### Individual dates with different artwork

These sample dates let you test a Christmas overlap and a late finish. They illustrate the format and have no connection to an official race schedule.

```json
{
  "calendar": "ad",
  "dates": [
    { "date": "2026-12-25", "from": "13:30", "to": "16:00", "scene": 1 },
    { "date": "2026-12-27", "from": "21:00", "to": "01:15", "scene": 2 }
  ]
}
```

- Put **one window per start date**. If you supply a shared `from` or `to` alongside `dates`, each entry inherits it unless you override it.
- At 13:30 on Christmas Day the race appears. Tap the arrows beside the date to choose **Christmas** or **Race weekend**. At 16:00 the race leaves the list. Tap **Use automatic order** to undo a choice.
- The second window runs into December 28. A choice made on December 27 expires at midnight. The event itself continues until 01:15.
- `scene` counts from 1 in file order. Leave it out to follow the drawing’s own clock. You can assign different scenes to qualifying and race day.
- The app follows the phone’s wall clock, including when you travel. It accepts `HH:mm` from `00:00` through `23:59`. Omit both times for a full day. The end minute falls outside the window.

### A Bikram Sambat anniversary

```json
{ "calendar": "bs", "start": "2083-01-01", "repeat": "yearly" }
```

This starts on Baisakh 1, 2083. Switching your display to AD keeps the anniversary on Baisakh 1. A year without the specified day has no occurrence. Dates must fall within 2000–2100 AD after conversion. For a holiday that moves each year, use a list of confirmed dates or the [built-in festival calendar](../docs/festival-dates.md).

## Draw a simple version 1 scene

Expand **Create your own** and copy **Island prompt**. Add the subject, a distinctive detail and the times you want. For example, try “Draw a fishing boat on Fewa Lake. Keep the red sail in the same spot at dawn and dusk. Move one reflection. Show it on weekends from 05:00 until 20:00.”

You can also write the JSON by hand. Save this as `moon.island.json` and choose a date in the app.

```json
{
  "version": 1,
  "name": "Moonrise",
  "scenes": [{
    "sky": "#364968",
    "darkSky": "#162A42",
    "footer": "#102638",
    "darkFooter": "#0E1A2C",
    "tint": 0.06,
    "shapes": [
      ["circle", "#FFE1AC", 245, 46, 28],
      ["curve", "#254462", 0, 68, 120, 18, 220, 98, 360, 54, 360, 90, 360, 100, 360, 100, 210, 100, 90, 100, 0, 100],
      ["rect", "#102638", 0, 78, 360, 22, 0],
      ["rect", "#FFC887", 226, 82, 31, 2, 1]
    ],
    "motion": { "layer": 3, "dx": 6, "dy": 0, "seconds": 6 }
  }]
}
```

Draw back to front on a **360 × 100** canvas. The origin sits at the top left. Positive y points down. Use six-digit hex colours for all fills.

| Shape | Values after the shape name and colour |
| --- | --- |
| `circle` | Centre x, centre y, radius |
| `rect` | Left, top, width, height, corner radius |
| `polygon` | 3 to 64 pairs of x and y coordinates |
| `curve` | Start x and y, then 1 to 21 cubic segments. Each segment takes two control points and an end point. The path closes back to the start. |

Keep each scene to 1–160 shapes and coordinates within ±720. Use `sky` behind the date and `footer` behind Spent and Income. Add `darkSky` and `darkFooter` for night mode. Set `tint` from 0 to 1 to blend in the current theme. The default is 0.18.

A scene’s `from` changes the drawing **inside** an active window. The latest start wins, including across midnight. Drawings with matching starts rotate by day, week, year or listed date. A pinned scene overrides rotation. Motion counts layers from **zero**, so 3 moves the fourth shape. Each offset can range from −36 to 36 and one pass takes 2–60 seconds. Reduced motion keeps the illustration still.

## Design a theme

<img src="../docs/readme/apex.png" width="260" alt="Apex light and dark samples with separate colours for income, expenses and totals">

Copy **Theme prompt** or edit [Apex](Apex.theme.json). Give the theme a distinct name. Importing the same name updates that palette. Find it again under **Settings → Appearance → Theme**, or choose it for a widget.

| Role | Where to look in the preview |
| --- | --- |
| `background` and `surface` | The page and the card on top |
| `primary` and `accent` | The add button and the sun or moon |
| `text` and `data` | The mode label and balance |
| `success` and `error` | The positive and negative amounts |
| `island` and `receipt` | The Overview sky and receipt paper |

Version 2 requires all ten roles in both `light` and `dark`. Use six-digit hex colours such as `#FFFCF5`. Keep the paper and sky close to the card in brightness. Test the numbers in each mode. Version 1 still accepts a single colour or a set of roles with just `primary` required.

Choose **Settings → Appearance → Islands and custom themes**. Pick Mountains, Pine ridge, Dot skyline or one of your enabled imports. Enable **Remember scenery by theme** to give each palette its own default. Scheduled scenes and celebrations keep their time slots. Mountains keeps the original composition. Pick **Mountains · day and night**, Pine ridge or Dot skyline to follow the local hour. **Match receipt to theme** switches between the palette’s paper and classic ivory.

## Saved place cards

Open **Places**, pick a saved place and tap the brush on its icon. The app includes [Stillwater](Stillwater.card.json), [Switchbacks](Switchbacks.card.json) and [Ginkgo](Ginkgo.card.json) offline. To make a variation, change its name and artwork, then choose **Create or import**. Open your JSON file or tap **Paste JSON**. Use **Save design** to keep the card in your library. Closing the editor discards the preview.

To commission a design, tap **Copy card prompt** and add a short description of the background. The prompt contains a working example. Your place name, icon, notes and coordinates stay out of the file.

| Part | What to put in the file |
| --- | --- |
| Identity | Set `type` to `place-card`, `version` to `1` and `name` to a unique name up to 40 characters long. |
| Paper | Optional `paper` and `nightPaper` colours use `#RRGGBB`. Omit both to follow the theme. |
| Composition | Draw on a 360 × 200 canvas. Keep the left half clear for text. Put the main shape near (255, 110), below the icon. The edges can crop on taller cards. |
| Layers | Supply 1–24 `layers` in drawing order. Each needs either a `circle` array of x, y and radius, or a `path` array of 2–64 commands. |
| Paths | Begin with `["M",x,y]`. Use `L` for a line, `Q` for one control point, `C` for two and `Z` to close. Coordinates range from −720 to 720. |
| Ink | Optional `color` accepts `ink` for automatic contrast or a hex colour. Set `stroke` from 0.5 to 32 for an outline. Leave it out for a fill. |

Use a UTF-8 file up to 32 KB. Cards contain static drawings. The app handles the transitions. A full backup includes your library of up to 32 imported cards and the choices for each place. To delete a design, first change any places that use it, including archived places.

## Storage and widgets

Use a short name (up to 48 characters) and keep each UTF-8 JSON file under 2 MB. The island library has a separate limit of 4,194,304 JSON characters. The importer accepts drawing instructions and colours. It cannot run scripts or fetch remote images. A full backup includes your imported designs and schedules.

Choose **Settings → Widgets → At a glance**. Turn on **Hide money** for the illustration and date alone. **Hide amounts** at the top of the gallery applies across widgets.

Android controls redraw timing. The widget uses still images for eight days, with up to 24 timed slots per day including midnight and a shared limit for precomputed artwork. Dense schedules can fall back to a snapshot. Open the app to refresh. After eight days without a refresh, expect a weekday and plain scenery.

[Back to TBRN Carry](../README.md)
