# Jarvis — Voice Assistant

A voice-first AI assistant for Android, inspired by Iron Man's JARVIS.
Speaks **Urdu and English** in a human-like voice, and controls the phone
by voice.

## Features

- **Voice in / voice out** — tap, speak, hear the reply (Urdu + English,
  natural human-like voice at 1x speed, with an on-device voice fallback)
- **AI brain** — answers questions and chats, always replying in the
  language you used (Urdu, Roman Urdu, or English), addressing you as "Sir"
- **Phone control** — call a contact by name, send a WhatsApp message,
  set an alarm, open an app, toggle the flashlight, navigate, ask the time
- **Arc-reactor UI** — animated orb with listening / thinking / speaking
  states and a live waveform

## Tech

Flutter · speech-to-text · neural TTS (Edge voices) with device-voice
fallback · Pollinations AI · Android intents + a Kotlin platform channel.

No API keys or secrets are stored in this repository.
