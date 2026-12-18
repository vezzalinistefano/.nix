_:
# Rectangle (https://rectangleapp.com): window halves, thirds, maximise and "next display"
# with the keyboard, what Raycast's window management did. User half, imported by home/darwin:
# settings and launch at login. The app is the Homebrew cask (./darwin.nix).
# First run: grant Rectangle Accessibility access in System Settings > Privacy & Security.
{
  targets.darwin.defaults."com.knollsoft.Rectangle" = {
    # Rectangle's recommended keys (Ctrl+Alt+arrows, Ctrl+Alt+Return to maximise, ...);
    # also answers the question it asks at first launch
    alternateDefaultShortcuts = true;
    # Started by the agent below, updated by Homebrew
    launchOnLogin = false;
    SUEnableAutomaticChecks = false;
  };

  # Launch at login
  launchd.agents.rectangle = {
    enable = true;
    config = {
      ProgramArguments = [
        "/usr/bin/open"
        "-a"
        "/Applications/Rectangle.app"
      ];
      RunAtLoad = true;
      ProcessType = "Interactive";
    };
  };
}
