_:

# Gemini CLI was replaced by Antigravity CLI: nixpkgs deprecated the gemini-cli package
# and home-manager renamed `programs.gemini-cli` to `programs.antigravity-cli`. The
# package is antigravity-cli; its settings live in ~/.gemini/antigravity-cli/settings.json.
{
  programs = {
    antigravity-cli = {
      enable = true;
      settings = {
        privacy = {
          usageStatisticsEnabled = false;
        };
        security = {
          auth = {
            selectedType = "oauth-personal";
          };
        };
        general = {
          preferredEditor = "nvim";
          previewFeatures = true;
          vimMode = true;
        };
      };
    };
  };
}
