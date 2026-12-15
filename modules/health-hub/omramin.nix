# omramin (github.com/bugficks/omramin): copies OMRON connect blood pressure and
# weight readings into Garmin Connect. Not in nixpkgs: tier 3 of
# docs/wiki/adding-software.md, built from the `omramin` flake input. Upstream
# publishes no release tags, so the input is pinned to a commit; move it by hand
# (flake.nix) after reading upstream's CHANGELOG.md.
{
  python3Packages,
  src,
}:
python3Packages.buildPythonApplication {
  pname = "omramin";
  version = "0.3.0";
  pyproject = true;
  inherit src;

  build-system = [ python3Packages.setuptools ];

  dependencies = with python3Packages; [
    click
    garminconnect
    httpx
    h2
    brotli
    inquirer
    json5
    keyring
    keyrings-alt
    python-dateutil
    pytz
    selectolax
  ];

  # Upstream pins exact versions in requirements.txt; pyproject only sets minimums,
  # which nixpkgs satisfies (garminconnect >= 0.3.0 is what the Garmin login needs)
  pythonRelaxDeps = true;
  # httpx is still a dependency (above); this only drops it from the metadata
  # check, which would also want its [cli] extra (the `httpx` command, unused)
  pythonRemoveDeps = [ "httpx" ];

  doCheck = false;
  pythonImportsCheck = [ "omramin" ];

  meta.mainProgram = "omramin";
}
