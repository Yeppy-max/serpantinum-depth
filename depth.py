#!/usr/bin/env python3
"""Finds out which parts of a wallpaper are near and which are far away.

    depth.py status --data DIR                             is everything there?
    depth.py model  --data DIR                             downloads the model
    depth.py map    --data DIR --cache DIR --picture FILE  writes the depth map of a picture

Every command answers with one line of JSON. If something is wrong, it has an "error".
The picture never leaves the computer. Only the download of the model uses the internet.
It needs numpy, onnxruntime and pillow, and never installs them by itself.
"""

import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import platform
import sys
import tempfile
import time
import urllib.request

# Depth Anything V2 Small, Apache-2.0. The address names a commit and the hash is checked,
# so it is always exactly this file.
MODEL_URL = (
    "https://huggingface.co/onnx-community/depth-anything-v2-small/resolve/"
    "4472b7362082ad9968fee890ca0f1e5aca36b93d/onnx/model.onnx"
)
MODEL_SHA256 = "afb6a5c28f3b6bf1618c6e43f02073ef9dfdc70e937502d51603e57b0a1df10c"
MODEL_SIZE = 99_060_839

# What has the packages, by the names distributions give them. Each brings numpy along.
PACKAGES = {
    "arch": "python-onnxruntime-cpu",
    "fedora": "python3-onnxruntime python3-pillow",
}

# Goes up when the maps get better, so that old ones are not used any more
MAP_VERSION = 1
KEPT_MAPS = 24

SHORT_SIDE = 518
LONG_SIDE = 2072
PATCH = 14
MAP_SIDE = 2560


class Problem(Exception):
    def __init__(self, code, detail=""):
        super().__init__(code)
        self.code = code
        self.detail = str(detail).strip()


def answer(**values):
    print(json.dumps(values), flush=True)


def model_file(data):
    return data / "depth-anything-v2-small.onnx"


# Packages and model


def packages():
    """The names of the packages here, for the user to install."""
    try:
        system = platform.freedesktop_os_release()
    except OSError:
        system = {}
    for name in [system.get("ID", ""), *system.get("ID_LIKE", "").split()]:
        if name in PACKAGES:
            return PACKAGES[name]
    return "numpy, onnxruntime, pillow"


def load_packages(data):
    """Goes on only if the packages load, in this python or in the one the user made in DIR/venv."""
    try:
        import numpy
        import onnxruntime
        import PIL.Image
    except ImportError as error:
        own = data / "venv" / "bin" / "python"
        if own.is_file() and "DEPTH_VENV" not in os.environ:
            os.environ["DEPTH_VENV"] = "1"
            os.execv(own, [str(own), *sys.argv])
        raise Problem("packages", packages()) from error


def has_model(data):
    try:
        return model_file(data).stat().st_size == MODEL_SIZE
    except OSError:
        return False


def status(data):
    load_packages(data)
    answer(ready=has_model(data))


def report(data, done):
    """The settings page reads this file while the model is downloaded."""
    replace(data / "progress.json", json.dumps({"done": done, "total": MODEL_SIZE}).encode())


def replace(path, content):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as file:
        file.write(content)
    os.replace(file.name, path)


def download_model(data):
    part = model_file(data).with_suffix(".part")
    request = urllib.request.Request(MODEL_URL, headers={"User-Agent": "serpantinum-depth"})
    digest = hashlib.sha256()
    done = 0
    shown = 0.0
    try:
        with urllib.request.urlopen(request, timeout=60) as response, part.open("wb") as file:
            while chunk := response.read(1 << 18):
                file.write(chunk)
                digest.update(chunk)
                done += len(chunk)
                if done > MODEL_SIZE:
                    break
                if time.monotonic() - shown > 0.3:
                    shown = time.monotonic()
                    report(data, done)
        if done < MODEL_SIZE:
            raise Problem("download", f"stopped after {done} of {MODEL_SIZE} bytes")
        if digest.hexdigest() != MODEL_SHA256:
            raise Problem("wrong_model", f"{done} bytes, sha256 {digest.hexdigest()}")
        os.replace(part, model_file(data))
    except OSError as error:
        raise Problem("download", error) from error
    finally:
        part.unlink(missing_ok=True)


def get_model(data):
    data.mkdir(parents=True, exist_ok=True)
    try:
        if not has_model(data):
            report(data, 0)
            download_model(data)
    finally:
        (data / "progress.json").unlink(missing_ok=True)
    answer(ready=True)


# The map


def model_size(width, height):
    """The size the model gets the picture in: multiples of 14, and not too much for long pictures."""
    scale = min(SHORT_SIDE / min(width, height), LONG_SIDE / max(width, height))
    return tuple(max(PATCH, round(side * scale / PATCH) * PATCH) for side in (width, height))


def look(picture, model):
    """What the model sees: 0 is the farthest point, 1 the nearest."""
    import numpy as np
    import onnxruntime
    from PIL import Image

    small = picture.resize(model_size(*picture.size), Image.Resampling.BICUBIC)
    pixels = np.asarray(small, dtype=np.float32) / 255
    pixels = (pixels - np.float32([0.485, 0.456, 0.406])) / np.float32([0.229, 0.224, 0.225])
    onnxruntime.set_default_logger_severity(3)
    session = onnxruntime.InferenceSession(str(model), providers=["CPUExecutionProvider"])
    depth = session.run(None, {session.get_inputs()[0].name: pixels.transpose(2, 0, 1)[None]})[0].squeeze()
    low, high = float(depth.min()), float(depth.max())
    if not np.isfinite(low) or not np.isfinite(high) or high <= low:
        raise Problem("no_depth")
    return ((depth - low) / (high - low)).astype(np.float32)


def blur(values, radius):
    """The mean of the square around every pixel."""
    import numpy as np

    padded = np.pad(values, ((radius + 1, radius), (radius + 1, radius)), mode="edge")
    sums = padded.astype(np.float64).cumsum(axis=0).cumsum(axis=1)
    side = 2 * radius + 1
    total = sums[side:, side:] - sums[:-side, side:] - sums[side:, :-side] + sums[:-side, :-side]
    return (total / (side * side)).astype(np.float32)


def refine(depth, picture):
    """Pulls the soft edges of the map to those of the picture (guided filter, He et al. 2010)."""
    import numpy as np
    from PIL import Image

    guide = np.asarray(picture.convert("L"), dtype=np.float32) / 255
    depth = np.asarray(Image.fromarray(depth).resize(picture.size, Image.Resampling.BICUBIC), dtype=np.float32)
    radius = max(2, round(max(picture.size) / 240))
    mean_guide, mean_depth = blur(guide, radius), blur(depth, radius)
    slope = blur(guide * depth, radius) - mean_guide * mean_depth
    slope /= blur(guide * guide, radius) - mean_guide * mean_guide + 0.001
    rest = mean_depth - slope * mean_guide
    return np.clip(blur(slope, radius) * guide + blur(rest, radius), 0, 1)


def natural_cut(depth):
    """The depth that separates near from far best (Otsu)."""
    import numpy as np

    share = np.histogram(depth, bins=256, range=(0, 1))[0] / depth.size
    below = share.cumsum()
    moment = (share * np.arange(256)).cumsum()
    apart = (moment[-1] * below - moment) ** 2 / np.maximum(below * (1 - below), 1e-9)
    # Between two clear groups many values are equally good. The middle one keeps away from both.
    return float(np.flatnonzero(apart >= apart.max() * 0.999).mean() / 255)


def make_map(data, wallpaper, target):
    from PIL import Image, UnidentifiedImageError

    # Wallpapers may be huge, and this one was chosen by the user
    Image.MAX_IMAGE_PIXELS = None
    try:
        with Image.open(wallpaper) as file:
            # Lets JPEG skip detail that is thrown away anyway
            file.draft("RGB", (MAP_SIDE, MAP_SIDE))
            picture = file.convert("RGB")
    except (UnidentifiedImageError, OSError, ValueError) as error:
        raise Problem("unreadable", error) from error
    scale = min(1, MAP_SIDE / max(picture.size))
    if scale < 1:
        size = tuple(max(1, round(side * scale)) for side in picture.size)
        picture = picture.resize(size, Image.Resampling.LANCZOS)

    depth = refine(look(picture, model_file(data)), picture)
    # The shell cuts by transparency, so that is where the depth goes
    alpha = Image.fromarray((depth * 255).round().astype("uint8"))
    layer = Image.new("LA", alpha.size, 255)
    layer.putalpha(alpha)
    with tempfile.NamedTemporaryFile(dir=target.parent, suffix=".tmp", delete=False) as file:
        layer.save(file, format="PNG", compress_level=3)
    os.replace(file.name, target)
    # Written last: a map without it is made again
    replace(target.with_suffix(".json"), json.dumps({"cut": round(natural_cut(depth), 3)}).encode())


def forget_old(cache):
    maps = sorted(cache.glob("*.png"), key=lambda path: path.stat().st_mtime, reverse=True)
    for path in maps[KEPT_MAPS:]:
        path.unlink(missing_ok=True)
        path.with_suffix(".json").unlink(missing_ok=True)


def depth_map(data, cache, wallpaper):
    if not wallpaper.is_file():
        raise Problem("missing", wallpaper)
    digest = hashlib.sha256()
    with wallpaper.open("rb") as file:
        while chunk := file.read(1 << 20):
            digest.update(chunk)
    target = cache / f"{digest.hexdigest()[:32]}-{MAP_VERSION}.png"
    facts = target.with_suffix(".json")
    cache.mkdir(parents=True, exist_ok=True)

    with (cache / "lock").open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if not target.is_file() or not facts.is_file():
            load_packages(data)
            if not has_model(data):
                raise Problem("no_model")
            os.nice(10)
            make_map(data, wallpaper, target)
            forget_old(cache)
        os.utime(target)
        answer(map=str(target), cut=json.loads(facts.read_text())["cut"])


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("command", choices=("status", "model", "map"))
    parser.add_argument("--data", type=Path)
    parser.add_argument("--cache", type=Path)
    parser.add_argument("--picture", type=Path)
    args = parser.parse_args()
    needs = {"status": ("data",), "model": ("data",), "map": ("data", "cache", "picture")}
    for name in needs[args.command]:
        if getattr(args, name) is None:
            parser.error(f"{args.command} needs --{name}")
    try:
        if args.command == "status":
            status(args.data)
        elif args.command == "model":
            get_model(args.data)
        else:
            depth_map(args.data, args.cache, args.picture)
    except Problem as problem:
        answer(error=problem.code, detail=problem.detail)
        return 1
    except Exception as error:
        answer(error="failed", detail=f"{type(error).__name__}: {error}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
