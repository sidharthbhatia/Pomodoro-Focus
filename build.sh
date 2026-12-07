#!/bin/sh
# Builds "Pomodoro Focus.app" and installs it in ~/Applications.
set -e
cd "$(dirname "$0")"
APP="build/Pomodoro Focus.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Icon/AppIcon.icns "$APP/Contents/Resources/"
cp Info.plist "$APP/Contents/Info.plist"
swiftc -swift-version 5 -O Sources/*.swift -o "$APP/Contents/MacOS/PomodoroFocus"
codesign --force --sign - "$APP"
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/Pomodoro Focus.app"
cp -R "$APP" "$HOME/Applications/"
rm -rf "$APP" # a second copy would show up in Spotlight
echo "Installed: $HOME/Applications/Pomodoro Focus.app"
