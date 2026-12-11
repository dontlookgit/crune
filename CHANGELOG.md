# Changelog

## [0.3.0] - 2026-12-11

Initial public release of Crune.

### Added

- Declarative `Box`, `Text`, and `Button` widget/accessibility tree with
  `JSON::Serializable` tree snapshots and computed rectangles.
- Pluggable layout engines:
  - Meta Yoga via a small Crystal C FFI (`YogaLayoutEngine`, default)
  - Pure-Crystal `FlexLayout` compatibility backend
- Pluggable renderers:
  - Headless wgpu-native renderer with an offscreen `RGBA8Unorm` target,
    256-byte-aligned readback, and PNG export
  - `stumpy_png` software rasterizer fallback
  - Shared WGSL batched-quad pipeline for offscreen and live surfaces
- GLFW desktop mode:
  - `GLFW_NO_API` initialization with WebGPU-owned presentation
  - Native Wayland, X11, Cocoa, and Win32 surface integration
  - Mouse hover/click and keyboard event bridging
  - Live resize handling for the surface and Yoga viewport
- Deterministic event queue, scripted click/hover/key helpers, and fast-forward
  spring animations.
- Headless CLI screenshots and accessibility-tree dumps.
- Example counter app with desktop and headless modes.
- Installation helpers for Yoga and GLFW.

### Notes

- The `wgpu` dependency is pinned to a tested `raj/wgpu-cr` commit because its
  current stable tag predates the required surface/render object layer.
