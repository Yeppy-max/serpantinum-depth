# Depth for Serpantinum

Lets the desktop widgets pass behind whatever is near in your wallpaper: a tree in front of the clock, a mountain in front of the calendar.

![A clock and a calendar that stand behind the trees of the wallpaper](preview.png)

The depth of the picture is worked out on your computer by [Depth Anything V2 Small](https://huggingface.co/onnx-community/depth-anything-v2-small). Your wallpapers are never uploaded.

## Install

You need Serpantinum 2.8.1 or newer, and `python3` with numpy, onnxruntime and pillow. The plugin does not install these by itself.

| Distribution | Command |
| --- | --- |
| Arch and its relatives | `sudo pacman -S python-onnxruntime-cpu` |
| Fedora and its relatives | `sudo dnf install python3-onnxruntime python3-pillow` |
| Any other | See [below](#without-a-package) |

Then install the plugin:

```sh
serpantinum plugin install Yeppy-max/serpantinum-depth
```

And get the model, once:

1. Open **Settings → Plugins → Depth**.
2. Press **Download** and wait until it is done.

That is all. The next few seconds go into the wallpaper you have now, and every new one is done when you choose it.

To remove it together with the model, run `serpantinum plugin remove yeppy-max.depth --purge`.

## Use

Everything is on the page **Settings → Plugins → Depth**. The picture on it shows what is in front, and it changes while you move the sliders.

| Setting | What it does |
| --- | --- |
| Widgets behind the wallpaper | Turns the effect on and off. |
| Soft edges | How gradually the picture goes over the widget, 0 to 50. |
| In front | How much of the picture comes to the front. Every wallpaper has its own value. **Automatic** goes back to the one that was found for it. |
| … passes behind | Switch it off for a widget that should stay in front, for example one with buttons. |

There is also a button for the bar, in **Settings → Bar → General**. A click turns the effect on or off, a right click opens the page.

From a terminal or a key:

```sh
serpantinum plugin ipc yeppy-max.depth toggle
serpantinum plugin ipc yeppy-max.depth status
```

## Good to know

- It works with pictures. A video has no depth here, so the widgets stay in front of it.
- Wallpapers with something clear in the foreground look best. If too much or too little is covered, move **In front**.
- Clicks go through to the widgets, also where they are covered.
- The compositor has to put the newest window of a layer on top. Hyprland, Niri, Mango and Sway from version 1.10 do that. In older versions of Sway the widgets stay in front.

## What it does on your computer

- `exec` runs `python3` with `depth.py`. Nothing stays in the background: it starts for a new wallpaper and ends a few seconds later.
- `network` is for the button **Download**. It gets one file, the model (99 MB), from Hugging Face. The address and the checksum are fixed in `depth.py`, and any other file is refused. Nothing else uses the internet.
- `wallpaper` tells it which picture is on which screen.
- It reads where your widgets are from the file in which the shell keeps them, and does not change it.
- The model is in `~/.local/share/serpantinum/plugin-data/yeppy-max.depth`. The depth of the last 24 wallpapers is kept in the cache folder of the plugin.

## Without a package

If your distribution has no package for onnxruntime, you can put it into a folder that only this plugin uses:

```sh
python3 -m venv ~/.local/share/serpantinum/plugin-data/yeppy-max.depth/venv
~/.local/share/serpantinum/plugin-data/yeppy-max.depth/venv/bin/pip install numpy onnxruntime pillow
```

Then press **Check again** on the page of the plugin. If you had version 1.0.0, this folder is already there and still works.

## Licence

[MIT](LICENSE). The model is not part of this repository. It has the Apache 2.0 licence. The idea comes from [Wallpaper Depth](https://noctalia.dev/plugins/official/wallpaper_depth) for Noctalia.
