# Build: nix-build -E 'with import <nixpkgs> {}; callPackage ./openviking-opencode.nix {}'
{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
  fetchurl,
  nodejs-slim,
}:

let
  node = "${nodejs-slim}/bin/node";
  cliVersion = "0.5.4";
  cliPlatforms = {
    x86_64-linux = {
      name = "cli-linux-x64";
      hash = "sha512-LHacqGCPfDABYr6ouO6tAOLdnxNrFTCubq4c0KbSzfy7EB7RxlvyfKb2N3O2h3bHCcCQi7W6JIukT/FjIDgxGw==";
    };
    aarch64-linux = {
      name = "cli-linux-arm64";
      hash = "sha512-GizVGr/nmonZVOp31GtFQnd+fX3LK5FHC6lUU0Yota8u1GJ5g6uwaHwIvyEE9OWSD4X/8yVX2jdQT/KIjFKPsg==";
    };
  };
  platform = cliPlatforms.${stdenvNoCC.hostPlatform.system};
  fetchNpm =
    name: hash:
    fetchurl {
      url = "https://registry.npmjs.org/@openviking/${name}/-/${name}-${cliVersion}.tgz";
      inherit hash;
    };
  cli = fetchNpm "cli" "sha512-lrFtSh0Lg4NlkrmU+InHhqK+y9gcw+KVZaaXMb9VwBbVbdSl1rZXg6hi2obqCqqnj7V4Oyr1Ukzo4wDRgzjFrA==";
  cliBinary = fetchNpm platform.name platform.hash;
in
stdenvNoCC.mkDerivation {
  pname = "openviking-opencode";
  version = "0.5.34";

  # Source of the bundle served by installer build 20261130-71d11906c9.
  src = fetchFromGitHub {
    owner = "volcengine";
    repo = "OpenViking";
    rev = "71d11906c94106700406d4c8369e5eda7251d841";
    hash = "sha256-9lywpWLk/LcdNj8dbmeTo2oGdI20n0By8jGGPg737zY=";
  };

  nativeBuildInputs = [ nodejs-slim ];
  strictDeps = true;
  dontConfigure = true;
  dontBuild = true;
  # Keep the marketplace byte-for-byte intact. The CLI is already static,
  # and we set the interpreters of the installed OpenCode/CLI scripts below.
  dontFixup = true;

  installPhase = ''
    runHook preInstall

    share="$out/share/openviking"
    bundle="$share/memory-plugin-marketplace"
    plugins="$out/share/opencode/plugins"
    plugin="$plugins/openviking"
    modules="$out/lib/node_modules/@openviking"

    # This is the upstream release assembly step, not the interactive installer.
    # It generates lib/shared before staging and validates the marketplace tree.
    bash .github/scripts/stage-memory-plugin-marketplace.sh "$bundle"
    touch "$bundle/.openviking-archive-source"
    mkdir -p "$plugins"
    cp -R "$bundle/opencode-plugin" "$plugin"
    install -m644 "$plugin/wrappers/openviking.js" "$plugins/openviking.js"
    substituteInPlace "$plugin/lib/mcp-config.mjs" --replace-fail '"node"' '"${node}"'

    mkdir -p "$modules/cli" "$modules/${platform.name}" "$out/bin"
    tar -xzf ${cli} --strip-components=1 -C "$modules/cli"
    tar -xzf ${cliBinary} --strip-components=1 -C "$modules/${platform.name}"
    for script in "$modules/cli/bin/ov.mjs" "$plugin/servers/mcp-proxy.mjs" \
        "$plugin/scripts/setup.mjs" "$plugin/scripts/ov-memory-doctor.mjs"; do
      substituteInPlace "$script" --replace-fail '#!/usr/bin/env node' '#!${node}'
      chmod +x "$script"
    done
    chmod +x "$modules/${platform.name}/bin/ov"
    ln -s ../lib/node_modules/@openviking/cli/bin/ov.mjs "$out/bin/ov"

    # Examples only. No user config is read, merged or installed at build time.
    mkdir -p "$share/examples"
    node --input-type=module - "$plugin" > "$share/examples/opencode.json" <<'JS'
    const root = process.argv[2];
    const { createOpenVikingMcpConfig } = await import(root + "/lib/mcp-config.mjs");
    console.log(JSON.stringify({ mcp: { openviking: createOpenVikingMcpConfig(root) } }, null, 2));
    JS
    printf '%s\n' '{"url":"http://127.0.0.1:1933","api_key":""}' > "$share/examples/ovcli.conf"
    printf '%s\n' '{"language":"en"}' > "$share/examples/ovcli.settings.conf"
    install -Dm644 LICENSE "$out/share/licenses/openviking-opencode/LICENSE"
    runHook postInstall
  '';

  doInstallCheck = stdenvNoCC.buildPlatform.canExecute stdenvNoCC.hostPlatform;
  installCheckPhase = ''
    runHook preInstallCheck
    export HOME="$TMPDIR/test-home"
    mkdir -p "$HOME/.openviking"
    cp "$out/share/openviking/examples/ovcli.settings.conf" "$HOME/.openviking/"
    "$out/bin/ov" --version | grep -Fx 'openviking ${cliVersion}'
    node --input-type=module - "$out/share/opencode/plugins" <<'JS'
    const dir = process.argv[2];
    const { default: plugin, OpenVikingPlugin } = await import(dir + "/openviking.js");
    if (typeof plugin.setup !== "function" || typeof OpenVikingPlugin !== "function")
      throw new Error("OpenCode wrapper did not expose both plugin entry points");
    await import(dir + "/openviking/servers/mcp-proxy.mjs");
    JS
    runHook postInstallCheck
  '';

  meta = {
    description = "OpenViking memory plugin for OpenCode, marketplace bundle and ov CLI";
    homepage = "https://docs.openviking.ai/en/agent-integrations/10-opencode";
    license = with lib.licenses; [
      agpl3Only
      asl20
    ];
    platforms = builtins.attrNames cliPlatforms;
    mainProgram = "ov";
  };
}
