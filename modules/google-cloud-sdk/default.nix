{ pkgs, ... }:
{
  home.packages = with pkgs; [
    (google-cloud-sdk.withExtraComponents [
      google-cloud-sdk.components.gke-gcloud-auth-plugin
    ])
    # Docker credential helper for Artifact Registry / GCR. The SDK component of the same
    # name ships no Apple Silicon binary, so use the nixpkgs build.
    docker-credential-gcr
  ];
}
