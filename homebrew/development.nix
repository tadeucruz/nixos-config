# darwin only. Xcode activation lives in modules/darwin/xcode.nix.
{ ... }:
{
  homebrew = {
    brews = [ "cocoapods" ];
    casks = [
      "android-studio"
      "flutter"
      "godot"
    ];
    masApps = {
      Xcode = 497799835;
    };
  };
}
