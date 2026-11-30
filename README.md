# FOpenCode

A lightweight window for chatting with a local [Ollama](https://ollama.com) model,
with live counters for the reply's tokens, its speed, and how full the context
window is.

It is built to stay out of the model's way: it draws with the CPU's software
renderer, so it never touches the graphics card, repaints at most ten times a
second while a reply streams, and uses no CPU at all when idle (about 90 MB of
RAM).

## Use

```sh
fopencode              # the model you used last, or the first one Ollama has
fopencode <model>      # a specific model
```

It talks to `127.0.0.1:11434`, or to `OLLAMA_HOST` when that is set. The
context size shown is the one Ollama loaded the model with (`ollama ps`).

| Key | Action |
| --- | --- |
| Enter | Send |
| Shift+Enter | New line |
| Esc | Stop the reply |
| Ctrl+N | New chat |
| Ctrl+T | Thinking on or off |
| F1 | Show shortcuts |
| Ctrl+Q | Quit |

The model's reasoning is folded into one "Thought · N tokens" line; click it
to read it. Code blocks scroll sideways and have a Copy button.

## Build

```sh
bin/build      # build/fopencode
bin/test       # backend, theme, and translator tests, offscreen
bin/install    # build and install the Arch package
```
