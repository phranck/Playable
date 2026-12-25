# Speech recognition and AI run on the device

Transcripts, voices, summaries, chapters and answers are computed on the device with Apple's `SpeechTranscriber`, FluidAudio and either Apple's language model or, on Macs with 16 GB, Gemma 4 E4B through llama.cpp. No sound, no voice and no transcript leaves the device, and no third-party subscription is involved. A function a device cannot offer does not appear there.

## Considered options

- Cloud models: rejected for privacy and because they bring running costs.
- Private Cloud Compute: rejected, because its availability is outside of our control.

## Consequences

- A voice signature is shared only with the consent of the person speaking. Names can be shared with everybody.
- The only language model that runs elsewhere picks book bindings from texts the podcasts publish themselves. It learns nothing about listeners.
