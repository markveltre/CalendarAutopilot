# Calendar Autopilot

A Mac menu bar app that turns a text, email, or screenshot into a calendar event.
Highlight text anywhere and press **Control + Option + C**, or press **Control + Option + S** and
drag a box around an event on screen. A small card fills in the event. Check it, click **Add**.
Nothing goes on your calendar until you click Add. Works with Apple Calendar or Google Calendar.

Needs macOS 13 or later and a Claude Pro or Max plan.

## Download

Get **Calendar-Autopilot.dmg** from the
[latest release](https://github.com/markveltre/CalendarAutopilot/releases/latest), then follow the
steps below (also inside the .dmg). From version 1.1 on, Calendar Autopilot keeps itself up to date:
new versions download quietly, install while you're away from your Mac, and then show what's new.
Switch this off in the menu with **Install Updates Automatically**.

## Build it yourself

```bash
./build.sh
```

This builds `dist/Calendar Autopilot.app` and `dist/Calendar Autopilot.dmg` from the Swift package.
`./build.sh --install` also copies the app into /Applications and starts it. Builds made this way
never update themselves; public releases come from `~/Projects/_shared/release-app.sh VERSION`.

---



INSTALL (about 3 minutes)

1. Drag Calendar Autopilot onto the Applications folder in this window.

2. Open Applications and double-click Calendar Autopilot.
   macOS will say it cannot check the app for malicious software, because it is not sold
   through Apple. Click Done (or Cancel), then:
   System Settings > Privacy & Security > scroll down > "Calendar Autopilot was blocked" >
   click Open Anyway, and confirm with your password or Touch ID.
   (On older macOS: right-click Calendar Autopilot > Open > Open.)

3. The setup window walks you through the rest:
   - installs Claude Code if you don't have it (free with your Claude plan)
   - signs you in to Claude in your browser
   - asks Apple Calendar or Google Calendar
     (Apple: click Allow Full Access when your Mac asks about your Calendar)
   - shows your calendars: tick the ones to use and say in a few words what goes on each

4. Click "Try it with a sample" at the end.

A small calendar icon in the menu bar shows Calendar Autopilot is on. Its menu has
Add from Screenshot, Add from Clipboard, Set Up Calendars, Edit Calendar Rules, Open at Login,
How to Use, and Quit.

If Control + Option + C does nothing the first time, log out and back in once.
The first screenshot may ask for Screen Recording permission: allow it.


REMOVE

Quit Calendar Autopilot from its menu bar icon and drag it from Applications to the Trash.
Its settings are in ~/Library/Application Support/Calendar Autopilot.
