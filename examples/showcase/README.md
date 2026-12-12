# Example showcase

Generated images and tree dumps used by the repository README.

| File | Source |
| --- | --- |
| `gallery.png` | `examples/gallery.cr` with `examples/gallery-flow.json` |
| `gallery-tree.json` | Tree dump from the gallery flow |
| `counter.png` | `examples/hello.cr` with `examples/hello-flow.json` |
| `counter-tree.json` | Tree dump from the counter flow |
| `calculator.png` | `examples/calculator.cr`, headless |
| `calculator-desktop.png` | Manual desktop capture of the calculator |
| `fonts.png` | `examples/fonts.cr`, headless |
| `features.png` | `examples/features.cr`, headless |
| `features-tree.json` | Tree dump from the features example |

This directory is documentation output only. It is safe to delete: the library
and examples do not depend on it.

## Regenerate

Run these commands from the repository root:

```sh
crystal run examples/gallery.cr -- \
  --headless --script examples/gallery-flow.json \
  --screenshot examples/showcase/gallery.png \
  --dump-tree examples/showcase/gallery-tree.json

crystal run examples/hello.cr -- \
  --headless --script examples/hello-flow.json \
  --screenshot examples/showcase/counter.png \
  --dump-tree examples/showcase/counter-tree.json

crystal run examples/calculator.cr -- \
  --headless --screenshot examples/showcase/calculator.png

crystal run examples/fonts.cr -- \
  --headless --screenshot examples/showcase/fonts.png

crystal run examples/features.cr -- \
  --headless --screenshot examples/showcase/features.png \
  --dump-tree examples/showcase/features-tree.json
```

Add `--renderer software` if the host has no usable Vulkan device. The desktop
capture (`calculator-desktop.png`) is taken manually from a running window and
is not produced by these commands.
