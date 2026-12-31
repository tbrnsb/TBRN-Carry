# Draw an animated island

Start with [Flying lap](Flying-lap.island.json) for a moving circuit or [Lotus pond](Lotus-pond.island.json) for still water, a floating flower and a dragonfly. Both use the layer format in TBRN Carry 4013. Keep version 1 for older installations. The new app reads both versions.

![Flying lap during the day and under floodlights](../docs/readme/flying-lap.png)

![Lotus pond in light and dark modes](../docs/readme/lotus-pond.png)

## Try the preview

1. In **Settings → Overview islands**, tap the file icon. Select an `.island.json` file. Leave the schema and prompt files on your computer.
2. Pause the preview. Drag the timeline to look for gaps between moving shapes. Tap the moon to check dark mode. You can change preview brightness without changing the app theme.
3. For Flying lap, tap **Scene 1 of 2** to try the second drawing. The file schedules Saturdays and Sundays from noon to 22:00. You can preview it on any day.
4. To see it on Overview today, turn off **Use schedule from file**, choose **Once** and select today’s date. You can also use **Everyday backdrop**. If other events overlap, tap the arrows beside the date on Overview.
5. Turn on reduced motion on the phone to check your still frame. The Android widget and gallery thumbnails also use this frame.

<img src="../docs/readme/flying-lap-preview.png" width="300" alt="Import preview with pause, timeline and dark mode controls above the weekend schedule">

## Give a design assistant a precise brief

Copy **Island prompt** from **Create your own**. Add the subject and one action. Give the assistant the [JSON schema](island-v2.schema.json) and an example if it accepts files. Here’s a brief for a concert weekend.

> Draw an empty outdoor stage before the opening act. Place a red guitar on a stand at the right, two monitors on the ground and a soft pool of amber light. Let the nearest light move through a small arc over eight seconds. Keep the guitar still. Use a violet sky after 18:00. Show it on Saturday and Sunday from 15:00 to 23:00 local time. Make the poster frame readable at 180 × 50.

Check the silhouette before adding detail. Shrink the image until the smaller elements disappear. If you can still recognise the subject, give it a clear point of contact with the ground. Keep the brightest nearby shape away from the edge of the subject.

## The file at a glance

| Field | Purpose |
| --- | --- |
| `version` | Set to the number `2` for layered islands. Theme files use version 1. |
| `name` | A short name you can recognise in the overlap picker. Use 1–48 characters. |
| `metadata.schedule` | Optional. Choose [specific dates, weekends or an anniversary](README.md#make-the-race-calendar-yours). You can override the schedule at import. |
| `palette` | Optional. Define up to 64 colours. A key starts with a letter and may contain digits, hyphens and underscores. Maximum 32 characters. |
| `scenes` | One or more drawings. Use a different `from` for each time of day. Pin a drawing to a date with a one-based scene number. |

You can hand-edit the files. Keep a copy of the original. The importer reads UTF-8 JSON up to 2 MB. Use double quotes and remove comments, trailing commas and Markdown fences. A design can contain drawing instructions, colours, times and motion. The app rejects unknown drawing fields.

### Scene

Draw on a **360 × 100** strip. Measure rightward and downward from the top left. Keep the important details inside x 24–336 and y 6–92. The header above the strip uses `sky`, and the money row uses `footer`. Keep their edges continuous.

| Field | Value |
| --- | --- |
| `sky`, `footer` | A hex value or a palette reference. Supply sky for each scene. Omit footer for the app’s own colour. |
| `darkSky`, `darkFooter` | Optional hex overrides for dark mode. |
| `tint` | 0 to 1. Start at 0.08 for a little of the active theme. Use an explicit light and dark pair to control both modes. |
| `from` | Local HH:mm. The most recent scene continues across midnight. |
| `seconds` | Loop duration from 1 to 60 seconds. Default 8. |
| `poster` | A position in the loop from 0 to 1. Try 0.25 for a quarter of the way through. Default 0. |
| `layers` | 1–32 groups drawn from back to front. Up to 512 shapes in total. |

### Paint

A colour can be a literal like `"#1F504A"` or a reference like `"@lake"`. In the palette, use `"lake": {"light":"#1F7469","dark":"#183F56"}` to art-direct both modes. A single hex entry uses automatic darkening in dark mode.

Use a gradient in place of any **shape** colour. Pick one direction or centre and radius.

```json
{"linear":[0,42,0,100],"colors":["#AAC9C7","#317172","#102C3F"],"stops":[0,0.45,1]}
```

```json
{"radial":[120,32,22],"colors":["#FFF8DF","#E6A55F"]}
```

Use 2–8 colours. Omit stops for even spacing. Otherwise supply one increasing stop per colour from 0 to 1. Keep the first and last points of a linear gradient distinct and the radius of a radial gradient positive.

### Layer

Put the shapes that move together into one layer. For a car, keep the chassis separate from the wheels and put the spokes on a layer centred on their axle. Add a fixed shadow underneath. In Flying lap, the front wheel turns more often than the larger rear wheel.

| Key | Meaning |
| --- | --- |
| `name` | Optional label for editing, up to 48 characters |
| `shapes` | 1–256 drawing arrays |
| `opacity` | 0–1, applied to each shape. Overlapping translucent shapes can darken each other. |
| `clip` | Optional fixed window `[left, top, width, height, cornerRadius]`. A moving shape can pass behind its edge. |
| `motion` | Optional track. Leave it out for a still layer. |

| Shape | Numbers after the paint |
| --- | --- |
| `circle` | Centre x, centre y, radius |
| `ellipse` | Centre x, centre y, horizontal radius, vertical radius |
| `rect` | Left, top, width, height, corner radius |
| `polygon` | 3–64 coordinate pairs |
| `curve` | Start x and y, followed by 1–21 cubic segments. The last point connects to the first. |
| `line` | Stroke width followed by 2–64 coordinate pairs |
| `spline` | Stroke width, start x and y, then 1–21 cubic segments. The ends stay open. |

A cubic segment takes six numbers. Give the first control point, second control point, then the endpoint. Each point needs x and y. Keep coordinates within ±720. Use positive sizes and stroke widths from 0.1 to 40. Prefer strokes above 1.2 for small widgets.

### Motion

Here’s a single layer you can place inside a scene’s `layers` array. The wheel turns twice per scene loop.

```json
{
  "name": "Wheel",
  "shapes": [
    ["circle","#141E2D",110,67,16],
    ["line","#F2E1CC",2,100,67,120,67],
    ["line","#F2E1CC",2,110,57,110,77]
  ],
  "motion": {
    "pivot": [110,67],
    "cycles": 2,
    "ease": "linear",
    "frames": [[0,0,0,0,1,1],[1,0,0,360,1,1]]
  }
}
```

Each frame is **[time, x offset, y offset, clockwise degrees, scale, opacity]**. Use 2–24 frames in increasing time order. Start at 0 and end at 1. Measure each offset from the original drawing. Rotation and scale act around the fixed pivot before translation.

| Control | Range | Useful starting point |
| --- | --- | --- |
| x and y offsets | ±720 and ±200 | 4 pixels of drift for a cloud |
| Rotation | ±1440 degrees | A reed leaning 3° around its base |
| Scale | 0.05–4 | Grow a ripple from 0.2 to 1.2 as it fades |
| Opacity | 0–1 | Fade to zero at the edge of a clip |
| `cycles` | 1–12 whole repeats | 2 makes a four-second track in an eight-second scene |
| `phase` | 0–1 initial cycle offset | Stagger two ripples by 0.5 |
| `ease` | `smooth` or `linear` | Smooth for sway, linear for constant rotation or scrolling |
| `pivot` | A point in scene coordinates | Wheel hub, stem base or centre of a reflection. Default [0,0]. |

### Before you save

- Scrub across the loop boundary. Match the first and last poses, complete a whole turn or repeat one tile of scenery. Check the edges at the furthest offset.
- Inspect both brightness modes and the still frame. A subject with opacity zero at the poster time disappears from the widget.
- Use the schema to check field types, shape lengths and ranges. The importer also checks real calendar dates, unique start days, palette references, timeline order, gradient stops and the total shape count. It reports the scene and layer for drawing errors.
- The app keeps its own copy of each imported file. Back up from **Settings → Data and backup** to keep designs with your records.

[Schedules and theme files](README.md)
