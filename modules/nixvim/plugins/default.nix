{ inputs, pkgs, ... }:
let
  luaDisableBackground = ''
    vim.api.nvim_set_hl(0, "Normal", { bg = "none" })
    vim.api.nvim_set_hl(0, "NormalFloat", { bg = "none" }) -- Optional: for floating windows
  '';
in
{
  imports = [
    ./tree-sitter.nix
    ./git.nix
    ./lsp.nix
    ./lualine.nix
    ./harpoon.nix
    ./telescope.nix
    ./mini.nix
    ./nix.nix
    ./markdown.nix
    ./claudecode.nix
    ./herdr-nav.nix
  ];

  programs = {
    nixvim = {
      extraPlugins = [
        (pkgs.vimUtils.buildVimPlugin {
          name = "modus-nvim";
          src = inputs.modus-nvim;
        })
      ];

      # Modus (WCAG AAA): vivendi-tinted by default; :Modus <variant> or :Modus toggle to switch
      extraConfigLuaPre = ''
        require("modus").setup({ transparent = true })
      '';
      colorscheme = "modus-vivendi-tinted";

      extraConfigLua = luaDisableBackground;

      colorschemes = {
        cyberdream = {
          enable = false;
        };
        rose-pine = {
          enable = false;
        };
        gruvbox = {
          enable = false;
          settings = {
            transparent_mode = true;
          };
        };
        modus = {
          enable = false;
        };
      };
    };
  };
}
