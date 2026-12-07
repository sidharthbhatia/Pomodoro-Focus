# Pomodoro Focus

Menu bar Pomodoro timer that pauses when the active window is off task.

- Run: `~/Applications/Pomodoro Focus.app` (Spotlight: "Pomodoro Focus")
- Build and install: `./build.sh`; tests: `./test.sh`
- Icon: edit `Icon/make_icon.swift`, run `Icon/build_icns.sh`, then `./build.sh` (the menu bar clock is `Sources/MenuIcon.swift`)
- Judge one screen: `"…/Contents/MacOS/PomodoroFocus" --classify "<task>" Safari "<title>" "<url>"`
- Rules: `~/Library/Application Support/PomodoroFocus/config.json` (menu: Edit rules…; applies from the next session)
- Log: `~/Library/Application Support/PomodoroFocus/sessions.jsonl`, one session per line.
  To keep it elsewhere: `defaults write local.pomodorofocus logPath "~/Documents/Focus-Log/sessions.jsonl"`, then reopen the app.

Presence: after `awayAfterSeconds` (default 120, 0 = off) with no keyboard, mouse or trackpad input, the built-in
camera looks for a face for up to 5 s. Frames are neither saved nor sent. No face: the timer pauses, the idle time
is given back, and input resumes it. It cannot tell who is there or whether you are paying attention. Lock and screen
sleep pause as before, without giving time back. A session that ends before the check runs counts the idle time.

The menu shows the Claude call count for the live or last session.

Needs Camera, Accessibility (window titles) and Automation of Safari (tab title and URL).
The build is ad-hoc signed, so macOS may ask for these again after a rebuild.

How a screen is judged: private list, block and allow lists, then `claude -p` with no tools.
Only app name, window title and URL without query are sent. If Claude fails, unlisted screens count as on task.

Not covered: other displays or split-view neighbours, and there is no break timer.
