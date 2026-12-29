# nomo

[Nomo](https://nomo-md.github.io) packed for [onelf](https://github.com/QaidVoid/onelf)
packages: the native Markdown editor as one file, instead of a DEB or
RPM to install. The application is upstream's and its
[README](https://github.com/nomo-md/nomo/blob/master/README.en.md)
describes it; this repository only repacks it.

| | |
|---|---|
| Description | A fast native Markdown editor with WYSIWYG, source and split views |
| Upstream | <https://github.com/nomo-md/nomo> |
| License | AGPL-3.0-or-later |

Upstream publishes Linux builds only for x86_64, so this package has no
aarch64 build.

## What the host provides

Nomo opens its file, export and print dialogs through the desktop
portal, as upstream's packages do. GNOME and KDE set one up; other
desktops may need `xdg-desktop-portal` and a backend such as
`xdg-desktop-portal-gtk`.

## What is different from upstream's packages

- **The binary is upstream's**, taken from the DEB and checked against
  the SHA-256 in `package.toml`. PDF, PNG, HTML and Word export are
  built into it.
- **It runs on older and musl hosts.** The bundle carries glibc and the
  XCB, XKB and Wayland client libraries.
- **GL and Vulkan drivers come from the [mesa](https://github.com/onelf-pkgs/mesa)
  gl-vulkan build** on hosts without a usable stack, fetched at launch
  and verified against the pinned BLAKE3.
- **A software Vulkan fallback is bundled.** Mesa's lavapipe is listed
  after the host's drivers, so a real GPU still wins.
- **DejaVu fonts are bundled**, because Nomo exits at startup on a host
  without fonts. Chinese, Japanese and Korean text needs a font from
  the host, such as Noto Sans CJK.
- **It updates itself.** The bundle fetches the latest release's asset,
  downloading only what changed, and accepts only updates signed with
  the key in `update.pub`. Nomo's own updater installs only DEB and
  RPM packages; here it just links to upstream's release page.

## Building

```sh
podman run --rm -v "$PWD:/src" -v "$(command -v onelf):/usr/local/bin/onelf:ro" -w /src \
  ghcr.io/void-linux/void-glibc:latest sh build.sh
```

`test.sh` verifies the packed file and its contents, and opens a
document, in the same container.
