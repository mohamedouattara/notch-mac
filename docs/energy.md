# Energy

[← Back to the README](../README.md)

Notch stays in the notch all day, so it must cost nothing when nothing happens. This guide explains how, and how to measure it yourself.

## Contents

1. [How does Notch stay energy efficient?](#1-how-does-notch-stay-energy-efficient)
2. [Quiz](#quiz)

---

## 1. How does Notch stay energy efficient?

- **Activities and pointer tracking are event-driven.** An activity publishes its list and visibility together. A single timer handles activity expiry. Hover closure uses a one-shot delay after the pointer exits.
- **The folded island uses static indicators.** With **Reduce Motion**, springs and symbol effects become short fades.
- **The activity panel has a fixed size.** The chat resizes on drag or menu events, and a lightweight sensor handles pointer entry and exit.
- **Opening the chat sends no model request.** Automatic routing learns from real replies, and streamed text is redrawn at most 10 times per second.
- **Codex usage refreshes reuse unchanged log snapshots.** Filesystem events keep limits current between refreshes.
- **Pending permission requests use no processor** while waiting.

- **Media is the polling exception.** An `osascript` helper checks the system player once per second during playback and every three seconds otherwise. It only reports changes and stops when Notch is hidden, locked or quit.
- **Audio spectrum only while the expanded player is visible and playing.** A 1,024-point FFT runs at most 20 times per second. Collapsing the island, pausing, enabling Reduce Motion or switching on Low Power Mode stops audio capture.
- **App notifications are event-driven:** a file-system watch on the Notification Center database wakes Notch only when macOS writes a notification.
- **Asleep while the Mac is locked:** no tap, no media watcher, no animation.

Previous baseline on a MacBook Pro M4 Pro (November 2026): **0% CPU** for Notch at rest, **about 0.3%** for the media watcher and **about 1.8% CPU** in total during playback with the live spectrum.

For a before-and-after CPU check, use `top -l 3 -s 5 -pid <Notch PID> -stats pid,cpu` and compare the last two samples. Use the same power mode and window state. During playback, include the media helper PID and measure with the island folded and with the spectrum visible.

Use `notch media` to check whether the spectrum is active. `notch media spectrum-on` and `notch media spectrum-off` change the spectrum preference without restarting Notch.

**In summary:** Notch waits for events and draws only when you look.


### Newer features

- **Clipboard offers** read the clipboard once per second only while the option is on, and never while the screen is locked.
- **Codex usage** is read from FSEvents on its logs, with a 10-second latency, instead of polling.
- **Artifacts** render live in the last answer only; older ones wait for a click. The generation animation is one Core Animation layer that stops with the block.
- **Screenshots** are detected with FSEvents on the screenshot folder.

---

## Quiz

Check what you remember. Click a question to see the answer.

**1. What is the only feature that polls?**

<details>
<summary>Answer</summary>

The media watcher: once per second during playback, every three seconds otherwise, and only while Notch is visible and the Mac unlocked.

</details>

**2. How do you measure Notch's CPU use?**

<details>
<summary>Answer</summary>

`top -l 3 -s 5 -pid <Notch PID> -stats pid,cpu`, comparing the last two samples in the same power mode and window state.

</details>
