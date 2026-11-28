{
  lib,
  stdenv,
  source,
  fetchurl,
  dpkg,
  glibc,
  openssl,
  zlib,
  autoPatchelfHook,
  makeWrapper,
  wrapGAppsHook3,

  alsa-lib,
  at-spi2-atk,
  at-spi2-core,
  atk,
  cairo,
  cups,
  dbus,
  expat,
  glib,
  gtk3,
  libGL,
  libdrm,
  libcap_ng,
  libgbm,
  libglvnd,
  libnotify,
  libpulseaudio,
  libsecret,
  libseccomp,
  libuuid,
  libxkbcommon,
  nspr,
  nss,
  pango,
  pipewire,
  systemdLibs,
  vulkan-loader,
  xdg-utils,
  libx11,
  libxcb,
  libxcomposite,
  libxcursor,
  libxdamage,
  libxext,
  libxfixes,
  libxrandr,

  # Cowork runs agents inside a small VM. The app shells out to `qemu-system-*`
  # from PATH; without it that feature is simply unavailable (the rest of the
  # app works fine). Set withCowork to false to keep qemu out of the closure.
  #
  # qemu_kvm is qemu with hostCpuOnly, which drops the foreign-architecture
  # emulators and leaves the qemu-system-* the helper actually looks for. Going
  # further with `minimal = true` is tempting for closure size, but it both
  # fails to build (its test suite still expects the gnutls bits it disables)
  # and drops enableBlobs, i.e. the firmware ROMs the VM needs to boot a kernel
  # directly. qemu_kvm is also prebuilt in the binary cache.
  qemu_kvm,
  withCowork ? true,
}:

let
  # Claude Code is not part of the .deb: the app downloads the CLI at runtime
  # into ~/.config/Claude/claude-code/<version>/<hash>/claude. That binary is
  # built for generic Linux â ELF interpreter /lib64/ld-linux-x86-64.so.2,
  # nothing but glibc in DT_NEEDED â and the app hashes it after download, so
  # this derivation can neither patchelf it nor point the app at a store copy.
  # It therefore needs the system to provide that interpreter, which on NixOS
  # means programs.nix-ld.enable = true (nixosModules.default in this flake
  # turns it on). Without it the CLI dies with "Could not start dynamically
  # linked executable" from stub-ld and the app reports exit code 127.
  #
  # nix-ld reads these two variables, so setting them here means the CLI works
  # off nix-ld.enable alone, with no programs.nix-ld.libraries to maintain.
  # They are inert when nix-ld is not installed.
  nixLdLibraryPath = lib.makeLibraryPath [
    glibc
    (lib.getLib stdenv.cc.cc) # libstdc++, for the node/bun-based helpers
    openssl
    zlib
  ];
in
stdenv.mkDerivation {
  pname = "claude-desktop";
  inherit (source) version;

  src = fetchurl { inherit (source) url sha256; };

  nativeBuildInputs = [
    dpkg
    autoPatchelfHook
    makeWrapper
    wrapGAppsHook3
  ];

  # Libraries the bundled ELFs list in DT_NEEDED.
  buildInputs = [
    alsa-lib
    at-spi2-atk
    at-spi2-core
    atk
    cairo
    cups
    dbus
    expat
    glib
    gtk3
    libcap_ng
    libdrm
    libgbm
    libseccomp
    libuuid
    libxkbcommon
    nspr
    nss
    pango
    pipewire # libpipewire-0.3, linked by claude-native-binding.node
    systemdLibs # libudev
    libx11
    libxcomposite
    libxdamage
    libxext
    libxfixes
    libxrandr
    libxcb
  ];

  # Libraries Chromium/Electron dlopen()s at runtime rather than linking, so
  # autoPatchelfHook has to be told about them explicitly.
  runtimeDependencies = [
    libGL
    libglvnd
    libnotify
    libpulseaudio
    libsecret
    vulkan-loader
    libxcursor
  ];

  dontConfigure = true;
  dontBuild = true;

  # wrapGAppsHook3 would wrap the raw Electron binary; we want its arguments
  # folded into our own makeWrapper call instead.
  dontWrapGApps = true;

  unpackPhase = ''
    runHook preUnpack
    dpkg-deb --fsys-tarfile "$src" | tar -x --no-same-owner --no-same-permissions
    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/lib" "$out/bin"
    cp -r usr/lib/claude-desktop "$out/lib/claude-desktop"
    cp -r usr/share "$out/share"
    rm -rf "$out/share/doc" "$out/share/lintian"

    # The .deb ships a bare `claude-desktop` in Exec=, which only resolves once
    # the package is on PATH. Point the entry (and both of its actions) at the
    # wrapper so the launcher works regardless.
    substituteInPlace "$out/share/applications/com.anthropic.Claude.desktop" \
      --replace-fail "Exec=claude-desktop" "Exec=$out/bin/claude-desktop"

    makeWrapper "$out/lib/claude-desktop/claude-desktop" "$out/bin/claude-desktop" \
      "''${gappsWrapperArgs[@]}" \
      --prefix PATH : "${lib.makeBinPath ([ xdg-utils ] ++ lib.optional withCowork qemu_kvm)}" \
      --set-default NIX_LD "${stdenv.cc.bintools.dynamicLinker}" \
      --prefix NIX_LD_LIBRARY_PATH : "${nixLdLibraryPath}"

    runHook postInstall
  '';

  passthru.updateScript = ./update.sh;

  meta = {
    description = "Desktop application for Claude.ai, repackaged from Anthropic's official .deb";
    homepage = "https://claude.com/download";
    downloadPage = "https://code.claude.com/docs/en/desktop-linux";
    license = lib.licenses.unfree;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "claude-desktop";
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
  };
}
