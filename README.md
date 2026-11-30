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
| Ctrl+S | Save the chat |
| Ctrl+O | Saved chats |
| Ctrl+T | Thinking on or off |
| F1 | Show shortcuts |
| Ctrl+Q | Quit |

## Saving

Chats are kept only when you save them (Ctrl+S). A saved chat keeps saving
itself after every reply. Leaving an unsaved chat, by starting a new one,
opening another, or quitting, asks whether to save or delete it. Saved chats
live in `~/.local/share/fopencode/chats/`, one JSON file each, and are listed
under Chats (Ctrl+O), where a second click on ✕ deletes one.

## Long chats

Past 80% of the context a banner offers to transfer to a new chat, and the
Transfer link by the context counter does it at any time. The model writes a
short handover summary (with thinking off, so it's quick), and a new chat
starts from it, shown folded as "Carried over from the previous chat". The
context drops back to the size of the summary.

## Keeping the model loaded

While the window is open the model stays loaded (`keep_alive: -1`), so a
reply never waits for it to load from disk. Closing the window hands it back
to Ollama's normal five-minute idle timeout.

The model's reasoning is folded into one "Thought · N tokens" line; click it
to read it. Code blocks scroll sideways and have a Copy button.

## Build

```sh
bin/build      # build/fopencode
bin/test       # backend, theme, and translator tests, offscreen
bin/install    # build and install the Arch package
```
