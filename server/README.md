# The syncing server

[PocketBase](https://pocketbase.io) 0.40 with our own rules on top (ADR-0015). It keeps accounts and
locked records, and can't read a logbook. It isn't running anywhere yet.

- `pb_migrations/`: the collections, the emails and the limits on requests.
- `pb_hooks/sync.pb.js`: what the app can ask for. The work is in `logbooks.js`.

## What each step takes

| To | the app sends |
| --- | --- |
| sign up, or get in after a forgotten password | the code from an email |
| sign in | a secret made from the password, never the password |
| read or change the online logbook, set a new password or recovery code | a sign-in, and proof that the device has the key |
| replace the online logbook, or leave, without the key | a sign-in. The old copy stays locked for 30 days, and the pilot gets an email |

A new password signs out every device. Their logbooks stay on them.

## Testing it

`test/server/` runs the app's merging and encryption against the real program. It needs
[Go](https://go.dev) once, to build PocketBase; CI does the same.

```sh
CGO_ENABLED=0 GOBIN=$PWD/build/pocketbase go install github.com/pocketbase/pocketbase/examples/base@v0.40.6
POCKETBASE=$PWD/build/pocketbase/base flutter test test/server
```

## When it goes online

1. Copy `pb_hooks` and `pb_migrations` to the server, restart it, and make the superuser account. Whoever
   has that one can delete everything, so give it a long password of its own.
2. In the dashboard's settings, enter the address of the server, the sender of the emails and the mail
   service (SMTP).
3. Set the trusted proxy header that the host uses, usually `X-Forwarded-For`. Without it all pilots look
   like one visitor and share one limit on requests.
4. Set up nightly backups to separate storage.

5. Before a release with syncing: `PRIVACY.md`, the app's privacy page and the disclaimer still say that
   nothing leaves the device, and the release build has no internet permission
   (`android/app/src/main/AndroidManifest.xml`).

The app offers syncing only when it is built with the server's address, which has to be `https`, or
`localhost` for a try-out:

```sh
flutter run --dart-define=SYNC_SERVER=https://sync.example.com
```

**After restoring a backup,** open the `server` collection in the dashboard and change `epoch` to
anything else before letting devices back in. It tells them to compare everything again and upload what
the backup didn't have. Without it, changes made since the backup can go missing online without notice.
