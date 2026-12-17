# Work tooling: cloud, Kubernetes, Terraform, GitLab, Slack. Imported by the work Macs only.
_: {
  imports = [
    ../../modules/argocd
    ../../modules/auth0-cli
    ../../modules/fleetctl
    ../../modules/git/work.nix
    ../../modules/glab
    ../../modules/google-cloud-sdk
    ../../modules/k9s
    ../../modules/kubecolor
    ../../modules/kubectl
    ../../modules/kubernetes-helm
    ../../modules/kustomize
    ../../modules/slack
    ../../modules/tenv
    ../../modules/terraform-docs
    ../../modules/tfupdate
    ../../modules/tflint
  ];
}
