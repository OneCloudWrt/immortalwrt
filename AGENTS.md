# OneCloud firmware development

## Scope

- Maintain one ImmortalWrt image for the OneCloud WS1608 (Amlogic S805).
  It runs as a single-port bypass router with Momo and sing-box.
  Use the pinned Momo release and package the official ARMv7 musl sing-box binary.
- Preserve the default LAN address `192.168.1.250`, gateway `192.168.1.1`,
  and initial `root` / `password` login unless the task changes them.
  Preserve an existing password. Keep private credentials, subscription URLs,
  and device-specific backups out of the repository.

## Where to make changes

- `config/onecloud.config` selects packages. `config/versions.env` pins upstream
  sources and binary checksums. Use the pinned OneCloud ImageBuilder for every firmware build.
- `files/` mirrors the firmware root. Use UCI defaults for first boot,
  sysctl files for kernel parameters, and the platform hook for packet steering.
- Board sources, kernel patches, patch checks and image layout live in the
  separate OneCloudWrt/imagebuilder project. Keep schedutil as the
  default governor. Do not fall back to a source build in this repository.
- Edit the source tree. Treat `openwrt/`, `out/` and `work/` as local build
  or scratch directories.
- Keep user documentation in Chinese and workflow labels and commits in English.

## Verification and release

- See [CONTRIBUTING.md](CONTRIBUTING.md) for checks and
  [docs/building.md](docs/building.md) for the full build.
- Exercise disk operations with mocks or disposable images. Preserve eMMC
  identity, layout and mount checks. Keep installation and expansion manual.
- Record hardware observations separately from build results in
  [docs/compatibility.md](docs/compatibility.md).
- Pushes and pull requests run CI. Dispatching the firmware workflow on
  `main` publishes a public release after checks pass. Keep concurrent builds
  independent and dispatch only when a firmware build is requested.
