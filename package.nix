{
  lib,
  stdenv,
  source,
  fetchurl,
  dpkg,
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

  qemu,
  # Cowork runs agents inside a small VM. The app shells out to `qemu-system-*`
  # from PATH; without it that feature is simply unavailable (the rest of the
  # app works fine). Set to false to keep qemu out of the closure.
  withCowork ? true,
}:

let
  # That VM is headless — it talks over a virtio console and vsock — so qemu's
  # default SDL/GTK/spice/audio backends would drag GTK4, SDL and gstreamer in
  # for nothing (~2 GB of closure). hostCpuOnly drops the foreign-architecture
  # emulators, leaving just the qemu-system-* the helper actually looks for.
  coworkQemu = qemu.override {
    minimal = true;
    hostCpuOnly = true;
  };
in
stdenv.mkDerivation (finalAttrs: {
  pname = "claude-desktop";
  inherit (source) version;

  src = fetchurl { inherit (source) url hash; };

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
      --prefix PATH : "${lib.makeBinPath ([ xdg-utils ] ++ lib.optional withCowork coworkQemu)}"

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
})
