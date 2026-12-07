# Mutter RGB10 capture experiment

This branch tests whether Rocky 9.7 Mutter can hand a complete ten-bit desktop frame to a separate CUDA process. The probe runs its own compositor with a private session bus, synthetic scene and anonymous socket pair. It does not install a GNOME Shell extension or enter a user's desktop.

Mutter calls the probe at the end of `paint-view`, before its display-buffer swap. The probe renders the entire view into its own RGB10_A2 texture. An OpenGL pixel-pack buffer carries packed ten-bit RGB to CUDA. CUDA copies the pixels into a dedicated device allocation and exports that allocation and a completion event to the consumer. The compositor skips frames while the consumer holds the slot. The verifier checks all three channels and every scanline, with periodic whole-image comparisons. Only the verifier downloads pixels to check them. The software fixture uses an anonymous memory file to run the same pixel and ownership checks on CI.

Run the hosted `linux-native10-tests` workflow on this branch with `native10_compositor=true`. The `compositor/` directory of its artifact contains both builds and `SHA256SUMS`. Extract them together and check the hashes. On the qualification GPU, the account running headless Mutter needs access to the NVIDIA DRM devices.

```bash
sha256sum -c SHA256SUMS
chmod u+x verify-fixture verify-cuda x11-scene
python3 run.py --backend headless --mode cuda --width 3840 --height 2160 --scene full --frames 600
python3 run.py --backend headless --mode cuda --width 5120 --height 2160 --scene overlap --frames 600
```

`full` and `overlap` exercise one full-screen Clutter actor and two overlapping actors. On a depth-30 X server, `x11-full` and `x11-overlap` use a separate X11 application with one or two real windows. Each window alternates two verified RGB10 pixmaps. The consumer checks the frame markers for each visible window independently. The fixture disables its window shadows before measuring the source pixels. The qualification Host's headless Xwayland offers no depth-30 visual.

`--hold-ms` delays the first consumer read and verifies that the actor scene kept painting during the lease. `paint_to_submit` measures producer CPU time. `paint_to_consumer_ready` includes the repaint, GPU transfer, completion wait and process scheduling. The frame count and delivery rate include the verification work and intentional hold.

## Exact Host kernel and HEVC encoding

The optional NVENC consumer accepts the Ada CUDA module from the official 1.4.27 Host RPM. Extract it into an empty scratch directory on the builder. Set `PLANK_HOST_RPM` to the absolute RPM path and put the CUDA toolkit's `cuobjdump` on `PATH`.

```bash
printf '%s  %s\n' 88136ff67b98e93e1ccb6c4c8e54b13f3458e9e731fbf61c910ae262d0a031fb "$PLANK_HOST_RPM" | sha256sum -c -
rpm2cpio "$PLANK_HOST_RPM" | cpio -idm --quiet ./usr/libexec/plank/plank-host
cuobjdump -xelf sm_89.cubin ./usr/libexec/plank/plank-host
echo 'c97e31018620ae800856fe3527d6aceb7ace07b404268f059b0b107505507ace  plank-host.5.sm_89.cubin' | sha256sum -c -
```

Transfer the checked module with the probe. Pass `--nvenc-cubin /absolute/path/to/plank-host.5.sm_89.cubin` to pack each captured image with the shipping 1:1 identity kernel and submit HEVC Rext 10-bit 4:4:4 at 150 Mbps. `--sample FILE` saves the first synthetic access unit. `--timing-only` validates the first and last images and removes intermediate diagnostic pixel downloads from the measurements. `paint_to_nvenc_submit` ends when the encode submission returns.

For a matched transfer control, repeat the same run with `--mode roundtrip`. It paints the same monitor with the same compositor and encoder, reads it back into shared RAM, and uploads the pinned pixels. This isolates the cost of crossing system memory. A production XShm comparison must also exercise Xorg's overlay and X server request.

For a scheduled hardware test on a dedicated, unmanaged NVIDIA Xorg display, supply `--backend xorg --xorg-display "$PLANK_TEST_DISPLAY" --xorg-authority "$PLANK_TEST_XAUTHORITY"`. The runner checks the X screen depth, both window-manager selections and visible windows before starting a compositor. It never passes Mutter's replacement flag. The test display must already have the requested resolution. Use `x11-full` and `x11-overlap` to qualify real X11 window imports before testing footage on the ordinary desktop.

Real application windows on the proprietary NVIDIA Xorg desktop, installed Flame behavior and matched XShm-to-NVENC comparisons require separate qualification. [Isolated measurements](../../../docs/hardware/nvidia-595-desktop-capture.md#isolated-compositor-experiment-december-7-2026)

## Candidate session handoff

The component artifact includes `session-fixture.so`, `session-check` and
the native `libplank-capture.so` used by the packaged extension. The fixture
provides a synthetic scene to the production Shell entry points. On the
qualified GPU, start it in a **private** Mutter instance using the headless,
no-X11, virtual-monitor setup above, its own session bus and a temporary HOME
and XDG runtime directory. Set `PLANK_TEST_WIDTH`, `PLANK_TEST_HEIGHT` and
`PLANK_TEST_SOCKET_DISPLAY` on that process. Use an unused test display label
such as `:31700`. It names only the private Unix socket in this test.

Run `session-check DESKTOP_UID :31700 WIDTH HEIGHT` with the Host worker's
UID-0 identity. The compositor runs under the ordinary test user. A second
invocation against the same compositor checks a fresh connection and GPU
allocation after disconnect. To exercise HEVC encoding, append the Ada CUDA
module extracted from the candidate RPM and a new output path for the first
synthetic HEVC picture. The checker verifies the packed pixels before
encoding and submits all 120 images. Use FFmpeg to decode the saved picture
and inspect its dimensions, bit depth, chroma, range and matrix metadata.
