# Our two fixes for BlueBubbles' Messages helper

Stock BlueBubbles works without this. These are the two things it adds, for a Mac where an agent texts through BlueBubbles:

- **Replies don't get lost behind typing dots.** The helper read whatever had arrived on its socket as one command, so when a typing command and a reply arrived together, it dropped the reply. Now it acts on every command once, in order.
- **Bold, italic, underline and strikethrough.** BlueBubbles merged this for the helper in May 2026, but no release has it yet. The server has to pass the styles on too, so the installer makes that small change in BlueBubbles' `app.asar`. This needs macOS 15 or later.

## Install

BlueBubbles has to be set up first, with its [Private API](https://docs.bluebubbles.app/private-api) working, and Apple's command line tools have to be there (`xcode-select --install`). As the user who runs it:

```sh
curl -fsSL https://github.com/ourostack/bluebubbles-helper/releases/latest/download/bluebubbles-fixes.tar.gz | tar -xz -C /tmp
/tmp/bluebubbles-fixes/install.sh
```

The first time, BlueBubbles and Messages both restart. Texts wait meanwhile: usually under a minute, but about two minutes on a very busy Mac. If the helper doesn't connect within 3 minutes, the script puts the old files back and doesn't try that helper again by itself in that version of BlueBubbles, so let it finish.

To put back what BlueBubbles came with: `"$HOME/Library/Application Support/ouro-bluebubbles/install.sh" --undo`

## What has been tried

| BlueBubbles | |
|---|---|
| 1.9.9 | Running on a real Mac with macOS 27.3.1 |
| 1.9.12 | Installed into a copy of the app, and undone. Not run yet |

## When BlueBubbles updates

An update replaces the app, and both fixes with it. The installer leaves a small job (`bot.ouro.bluebubbles-fixes`) that notices, waits until the update has finished copying, and puts them back. On a very busy Mac that took 8 minutes from start to finish. Until then, BlueBubbles runs without the fixes. Sometimes it leaves things as the update made them, and says so in `~/Library/Application Support/ouro-bluebubbles/install.log`:

- The update has a helper it doesn't know. That may be a release with the fixes in it, so nothing is changed.
- The server's code has changed too much to patch, or BlueBubbles doesn't start with the change. Replies then arrive without text styles.
- The helper didn't connect in that version before.
- macOS doesn't let the job change the app. The job has put the helper back on one Mac, with an app that had been changed before. That hasn't been tried on an app straight from an update.

On a Mac where an Ouro agent texts through BlueBubbles, `ouro-v2 doctor` has a `bluebubbles fixes` line. It turns red while BlueBubbles' helper isn't ours, quotes the last line of that log and says what to do. It doesn't check the server change, so send a text with bold in it after an update.

## When to drop this fork

When a BlueBubbles release has both fixes. To check a release: send a text with bold in it, and after `ouro/build.sh out`, run `python3 ouro/test/run.py out/harness <its BlueBubblesHelper.dylib>`. Then run `install.sh --undo`, update BlueBubbles and archive this repository.

- Text styles, helper: merged in [bluebubbles-helper#50](https://github.com/BlueBubblesApp/bluebubbles-helper/pull/50), not released.
- Text styles, server: [bluebubbles-server#766](https://github.com/BlueBubblesApp/bluebubbles-server/pull/766) is merged, not released. [#907](https://github.com/BlueBubblesApp/bluebubbles-server/pull/907) is open.
- Whole commands: [bluebubbles-helper#86](https://github.com/BlueBubblesApp/bluebubbles-helper/pull/86) is open. It changes the unreleased rewrite. The same fix for 0.0.21 is here.

## Why it starts from 0.0.21

BlueBubbles' `master` and `development` hold a rewrite of the helper that hasn't been released. 0.0.21 is what every BlueBubbles release since November 2024 ships. The branch `ouro` is that tag with one commit for each fix, then this folder. The other branches are BlueBubbles' own.

## Build

`ouro/build.sh out` builds the helper with Xcode and runs the socket test: a made-up server sends commands together, split, and split inside a character, and checks that each one is acted on and answered once. It sends no messages. Pushing a tag named `ouro-…` builds it on GitHub and releases it.
