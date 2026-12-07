# Mutter RGB10 capture experiment

This branch tests whether Rocky 9.7 Mutter can hand a complete ten-bit desktop frame to a separate CUDA process. The probe runs its own compositor with a private session bus, synthetic scene and anonymous socket pair. It does not install a GNOME Shell extension or enter a user's desktop.

Mutter calls the probe at the end of `paint-view`, before its display-buffer swap. The probe renders the entire view into its own RGB10_A2 texture. An OpenGL pixel-pack buffer carries packed ten-bit RGB to CUDA. CUDA copies the pixels into a dedicated device allocation and exports that allocation and a completion event to the consumer. The compositor skips frames while the consumer holds the slot. The verifier checks all three channels and every scanline, with periodic whole-image comparisons. Only the verifier downloads pixels to check them. The software fixture uses an anonymous memory file to run the same pixel and ownership checks on CI.

Run the hosted `linux-native10-tests` workflow on this branch with `native10_compositor=true`. The `compositor/` directory of its artifact contains both builds and `SHA256SUMS`. Extract them together and check the hashes. On the qualification GPU, the account running headless Mutter needs access to the NVIDIA DRM devices.

```bash
sha256sum -c SHA256SUMS
python3 run.py --backend headless --mode cuda --width 3840 --height 2160 --scene full --frames 600
python3 run.py --backend headless --mode cuda --width 5120 --height 2160 --scene overlap --frames 600
```

`full` and `overlap` exercise one full-screen Clutter actor and two overlapping actors. `--hold-ms` delays the first consumer read to check that subsequent paints cannot overwrite it. `paint_to_submit` measures producer CPU time. `paint_to_consumer_ready` includes the repaint, GPU transfer, completion wait and process scheduling. Neither includes NVENC. The frame count and delivery rate include the verification work and intentional hold.

Installed Xorg/Flame behavior, real application windows and matched XShm-to-NVENC comparisons require separate qualification. The shipping Host, bookmark choices and NVIDIA Xorg driver are unchanged.
