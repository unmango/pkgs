{
  lib,
  jdk21,
  mkSfPlugin,
  nix-update-script,
  python3,
}:
mkSfPlugin {
  pname = "sf-plugin-code-analyzer";
  version = "5.17.0";
  npmName = "@salesforce/plugin-code-analyzer";

  hash = "sha256-48b/DbbniNNqY8cywY2HTUEnCh1blryIHkeveUtMU7U=";
  npmDepsHash = "sha256-mDc6OCsqTxuuYoeNG63vu5QZ/Xu5BaYPs6VkPOyeCTY=";

  # The PMD, SFGE and ApexGuru engines run bundled jars, and the Flow engine
  # runs a bundled Python module. Both are looked up on PATH.
  runtimeInputs = [
    jdk21
    python3
  ];

  passthru.updateScript = nix-update-script { };

  meta = with lib; {
    description = "Salesforce Code Analyzer, a Salesforce CLI plugin for static analysis";
    homepage = "https://developer.salesforce.com/docs/platform/salesforce-code-analyzer/overview";
    license = licenses.bsd3;
    maintainers = with maintainers; [ UnstoppableMango ];
  };
}
