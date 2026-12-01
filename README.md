<p align="center">
  <img src="assets/logo.png" width="96" alt="FOpenCode logo">
</p>

<h1 align="center">FOpenCode</h1>

<p align="center">
  A featherweight desktop chat for the AI models running on your own machine.<br>
  It leaves every spare bit of CPU, RAM, and GPU to the model.
</p>

<p align="center">
  <img src="assets/screenshot.png" width="720" alt="FOpenCode answering a coding question with a local model">
</p>

FOpenCode is a small window that talks to [Ollama](https://ollama.com). You pick
a model, ask it things, and watch the answer stream in. It shows live counters
for the reply's tokens, its speed, and how full the context window is. Nothing
leaves your computer: no accounts, no cloud, and no telemetry.

Local models need every resource they can get, so FOpenCode is built to stay out
of their way:

- **No GPU at all.** It draws with the CPU's software renderer, so all of your
  VRAM goes to the model.
- **About 90 MB of RAM**, and zero CPU while idle.
- **Repaints at most ten times a second** while a reply streams, rather than
  once per token.

## Features

- **Live counters** for reply tokens, tokens per second, and context used out of
  the model's window, with a bar that turns red as the context fills.
- **Thinking on or off** (Ctrl+T) for reasoning models. The model's reasoning is
  folded into one "Thought · N tokens" line that you can open.
- **Code blocks** with syntax labels, sideways scrolling, and a Copy button.
- **Saved chats, only when you want them.** Ctrl+S keeps a chat, and after that
  it saves itself after every reply. Leaving an unsaved chat asks whether to
  **Save** or **Delete** it, so nothing piles up by accident.
- **Transfer to a new chat.** When the context gets close to full, one click has
  the model write a short handover summary and starts a fresh chat from it. You
  keep going on the same topic with an almost empty context.
- **The model stays loaded** while the window is open, so replies never wait for
  it to load from disk. Closing the window hands it back to Ollama's normal idle
  timeout.
- **Follows your Omarchy theme** live, and has an optional bar button that uses
  the app's logo.

## Getting started

### 1. Install Ollama and a model

FOpenCode doesn't come with any models. You choose and download your own with
Ollama:

```sh
# Arch / Omarchy
sudo pacman -S ollama            # or ollama-cuda / ollama-rocm for GPU acceleration
sudo systemctl enable --now ollama

# Any other Linux: see https://ollama.com/download

ollama pull qwen3:8b             # for example, a good all-rounder for 8 GB of VRAM
```

Browse [ollama.com/library](https://ollama.com/library) for others. Pick one
that fits your graphics card. Models bigger than your VRAM still run, with part
of the work done on the CPU, but they run slower. Any GGUF model on Hugging Face
works too:

```sh
ollama pull hf.co/<user>/<repo>:<quant>
```

### 2. Install FOpenCode

**Arch Linux / Omarchy: prebuilt package**

Download the latest `fopencode-*.pkg.tar.zst` from
[Releases](../../releases), then:

```sh
sudo pacman -U fopencode-*.pkg.tar.zst
```

**Arch Linux / Omarchy: from source**

```sh
git clone https://github.com/F-J3fr/FOpenCode.git
cd FOpenCode
bin/install
```

**Other distributions**

Install Qt 6 (base, declarative/Qt Quick with Controls and Shapes, and Wayland)
with `qmake6`, `make`, and a C++17 compiler. Then:

```sh
git clone https://github.com/F-J3fr/FOpenCode.git
cd FOpenCode
bin/build
./build/fopencode
```

### 3. Run it

Open **FOpenCode** from your app launcher, or run it from a terminal:

```sh
fopencode              # the model you used last, or the first one Ollama has
fopencode qwen3:8b     # a specific model
```

You can switch models at any time from the drop-down at the top of the window.
FOpenCode talks to `127.0.0.1:11434`, or to `OLLAMA_HOST` when that is set, so
it also works with Ollama running on another machine.

To make the whole window smaller or larger, add a `zoom` line to
`~/.config/fopencode/fopencode.conf` under `[General]`, for example `zoom=0.9`
or `zoom=1.2`. It takes effect the next time FOpenCode opens.

## Give the model a big enough context

Ollama gives models a small context window by default. When a long answer
reaches the end of that window, the reply stops mid-sentence, often in the
middle of a code block, even though the model was still going. FOpenCode tells
you when this happens. The fix is to give Ollama a bigger window:

```sh
sudo systemctl edit ollama
```

```ini
[Service]
Environment="OLLAMA_CONTEXT_LENGTH=32768"
```

```sh
sudo systemctl restart ollama
```

The footer shows the context size Ollama actually loaded the model with. A
bigger context uses more memory, so lower it if the model no longer fits.

## Keyboard

| Key | Action |
| --- | --- |
| Enter | Send |
| Shift+Enter | New line |
| Esc | Stop the reply |
| Ctrl+N | New chat |
| Ctrl+S | Save the chat |
| Ctrl+O | Saved chats |
| Ctrl+T | Thinking on or off |
| F1 or Ctrl+/ | Show shortcuts |
| Ctrl+Q | Quit |

## Saved chats

Chats are kept only when you save them. Saved chats live in
`~/.local/share/fopencode/chats/` as one JSON file each, and are listed under
**Chats** (Ctrl+O). Hover over one and click ✕ twice to delete it.

## Long chats

Once the context passes 80%, a banner offers **Transfer to new chat**. The
**Transfer** link next to the context counter does the same thing at any time.
The model writes a short summary with thinking off, so it's quick. A new chat
then starts from that summary, shown folded as "Carried over from the previous
chat".

## Omarchy bar button

On [Omarchy](https://omarchy.org), you can add the FOpenCode logo to the top
bar. Clicking it opens the app:

```sh
bin/install-widget
```

To always open a particular model, add it to the widget's entry in
`~/.config/omarchy/shell.json`:

```json
{ "id": "fopencode.launcher", "model": "qwen3:8b" }
```

The button is drawn in the bar's own colour, so it matches every theme.

## Development

```sh
bin/build      # build/fopencode
bin/test       # backend, theme, and translator tests, offscreen
bin/install    # build and install the Arch package
```

It is written in C++ and Qt Quick, in the style of Omarchy's own apps. The chat
logic lives in `src/chat.cpp` and the window in `src/Main.qml`.

## Credits

**FOpenCode is Faisal's project** ([@F-J3fr](https://github.com/F-J3fr)). The idea,
the features, and every call on how it should look and behave came from them.

It was **vibecoded** with [Claude](https://claude.ai) (Anthropic) in
[Claude Code]. Faisal steered and tested, and Claude wrote most of the code,
tests, logo, and docs along the way.

The theme following and the app's layout are adapted from
[Omacut](https://github.com/omacom-io/omacut) and
[Monologue](https://github.com/omacom/monologue) (MIT). Thanks to the
[Ollama](https://ollama.com) project for making local models easy to run.

## License

[MIT](LICENSE)

[Claude Code]: https://claude.com/claude-code
