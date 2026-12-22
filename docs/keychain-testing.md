# Testing anything that touches the keychain

Rule (2026-12-21): keychain tests never use a login keychain, on any Mac.

- Make a throwaway keychain file for the test (`security create-keychain -p <throwaway password> /tmp/eevn-test.keychain-db`), pass it explicitly to every `security` command (`... -s svc /tmp/eevn-test.keychain-db`) or to `SecItem` calls, and delete it afterward (`security delete-keychain`).
- Never raise keychain dialogs on the test Mac (Servarr) and never kill SecurityAgent or securityd there. Doing both on 2026-12-21 restarted securityd, which locked Servarr's login keychain and broke every Servarr job that reads a secret until someone typed the password on its screen.
- Never put test items in, or read from, a real login keychain.

What is known without re-testing (from that run): Eevn has no Apple team, so macOS ties an item Eevn saves to the exact build, and the app's "never ask" query flags did not stop the dialog for a different build. Items saved through `/usr/bin/security` are readable by every build through the same tool without a dialog (`ToolFeedSecrets`). The move logic is covered by `KeychainMoveTests`, which use no keychain at all.
