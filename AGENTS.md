# OneCloud firmware development

## Scope

- Maintain one ImmortalWrt image for the OneCloud WS1608 (Amlogic S805).
  It runs as a single-port bypass router with OpenClash and the ARMv7 mihomo core.
- Keep setup simple. A first successful subscription update should start
  OpenClash in Redir-Host and Rule mode without manual tuning.
- Preserve the default LAN address `192.168.1.250`, gateway `192.168.1.1`,
  and initial `root` / `password` login unless the task changes them.
  Preserve an existing password. Keep private credentials, subscription URLs,
  and device-specific backups out of the repository.

## Where to make changes

- `config/onecloud.config` selects packages. `config/versions.env` pins upstream
  sources and binary checksums. The pinned ImmortalWrt feed selects LuCI.
- `files/` mirrors the firmware root. Use UCI defaults for first boot,
  sysctl files for kernel parameters, and the platform hook for packet steering.
- `target/linux/amlogic/` contains the board definition, kernel configuration,
  kernel patches and image layout. Keep schedutil as the default governor.
- Preserve upstream LuCI pages, themes, layouts and interactions. Leave
  dashboard selection to OpenClash and the user.
- Prefer upstream configuration options. Keep necessary patches small,
  document their purpose, and update `scripts/check-patches.sh` alongside them.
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
