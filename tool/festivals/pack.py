"""Package Flutter captures as an offline gallery with on-demand, lossless motion."""
import base64
import json
from pathlib import Path
import shutil
import struct

SOURCE = Path(__file__).resolve().parent
ROOT = SOURCE.parents[1]
SHOTS = ROOT / "build" / "festivals"
OUT = SHOTS / "TBRN-Carry-Holiday-Edition.html"
ASSETS = OUT.with_suffix(".assets")


def copy_image(path, suffix):
    target = ASSETS / (path.stem + suffix + ".png")
    shutil.copyfile(path, target)
    return f"{ASSETS.name}/{target.name}"


def dimensions(png):
    with png.open("rb") as file:
        return struct.unpack(">II", file.read(24)[16:24])


def rendering(name, duration):
    image = SHOTS / (name + ".png")
    motion = SHOTS / "motion" / image.name
    width, height = dimensions(image)
    frames = 72 if duration > 1800 else 36
    if width != 720 or dimensions(motion) != (720 * 4, 200 * (frames // 4)):
        raise ValueError(f"Regenerate both stills and motion for {name}")
    # The frame position is in logical pixels. Stills and motion are both 2x.
    top = float(motion.with_suffix(".txt").read_text()) * 200 / height
    return {
        "src": copy_image(image, ""),
        "sprite": copy_image(motion, "-motion"),
        "top": top,
    }


def main():
    items = json.loads((SHOTS / "manifest.json").read_text())
    ASSETS.mkdir(exist_ok=True)
    for item in items:
        for theme in ("light", "dark"):
            item[theme] = [
                rendering(f"{item['id']}-{choice}-{theme}", item["duration"])
                for choice in ("a", "b")
            ]
    fonts = ROOT / "assets" / "fonts"
    template = (SOURCE / "gallery.html").read_text()
    font = base64.b64encode((fonts / "BricolageGrotesque.ttf").read_bytes()).decode("ascii")
    html = template.replace("FONTDATA", font)
    html = html.replace("/* LICENSE */", "/* " + (fonts / "OFL.txt").read_text() + " */")
    manifest = json.dumps(items, ensure_ascii=False, separators=(",", ":"))
    OUT.write_text(html.replace("const festival=DATA;", "const festival=" + manifest + ";"))
    print(len(items), "pairs in", OUT)


if __name__ == "__main__":
    main()
