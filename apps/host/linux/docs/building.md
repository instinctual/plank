# Building PLANK Linux Host

Build this component through the [parent PLANK repository](https://github.com/instinctual/plank).
It supplies the exact source pins, prepared dependencies, transport library,
Rocky Linux 9.7 container, test gates and explicit RPM manifest.

- [Build from source](https://github.com/instinctual/plank/blob/main/docs/development/build/from-source.md)
- [Release build runbook](https://github.com/instinctual/plank/blob/main/docs/development/build/release-build-runbook.md)
- [GitHub-hosted builders](https://github.com/instinctual/plank/blob/main/docs/development/build/github-builds.md)
- [Hardware acceptance](https://github.com/instinctual/plank/blob/main/docs/development/acceptance-criteria.md)

The Linux Host requires CUDA and encodes desktop video with NVIDIA NVENC.
The bookmark selects H.264 8-bit 4:4:4 or HEVC 8/10-bit 4:4:4 with NvFBC.
Native X11 uses HEVC 10-bit 4:4:4. The installer and build gates verify that
the Host ships without libx264.

The inherited CPack, AppImage, Flatpak, Homebrew and generic distribution build
scripts are retired. Do not install broad capabilities or start the media
worker as root to bypass the parent package's supervisor/PAM/input separation.

The macOS Host is a separate native implementation under `apps/host/macos` in
the parent repository. The old macOS backend in this component is removed.
Other inherited platform source is not a qualified PLANK package.
