{
  lib,
  stdenvNoCC,
  fetchurl,
  config ? { },
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "sable";
  version = "26.12.3";

  # Prebuilt web dist; building it needs a Rust -> wasm toolchain plus pnpm.
  src = fetchurl {
    url = "https://git.sable.moe/SableClient/sable-next/releases/download/v${finalAttrs.version}/sable-${finalAttrs.version}-web.tar.gz";
    hash = "sha256-mQsnSxdtpSsI//aO9Dp5EqxBJvNeZbkx+PASRLb8jIk=";
  };

  # The archive has no top-level directory, so unpack it ourselves.
  dontUnpack = true;
  dontBuild = true;
  dontFixup = true;

  installPhase = ''
    runHook preInstall

    mkdir -p $out
    tar -xzf $src -C $out
    # The shipped file lists upstream's homeservers.
    rm $out/config.json
    cp ${builtins.toFile "sable-config.json" (builtins.toJSON config)} $out/config.json

    runHook postInstall
  '';

  passthru = { inherit config; };

  meta = {
    description = "Sable, a Matrix client";
    homepage = "https://git.sable.moe/SableClient/sable-next";
    license = lib.licenses.agpl3Plus;
    platforms = lib.platforms.all;
  };
})
