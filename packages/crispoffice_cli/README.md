# CrispOffice CLI

Manages CrispOffice accounts and calendars from a terminal. It is pure Dart and
uses the same Exchange (EWS) and CalDAV code as the desktop app.

```bash
dart compile exe bin/crispoffice.dart -o crispoffice.exe
```

## Accounts

```bash
crispoffice accounts add --provider ews --url mail.example.com \
  --domain EXAMPLE --login ada --mailbox ada@example.com
crispoffice accounts add --env-file account.env
crispoffice accounts list
crispoffice accounts test ada
crispoffice accounts services ada --use calendar,tasks
crispoffice accounts remove ada --yes
```

`add` asks for the password, or reads it with `--password-stdin` or from
`--env-file` (`EWS_SERVER`, `EWS_LOGIN`, `EWS_PW`, `EWS_DOMAIN`, `EWS_MAIL`, or
`CALDAV_URL`, `CALDAV_LOGIN`, `CALDAV_PW`). A password is never accepted as an
argument. `add` signs in before it saves. Adding the same account again updates
its password.

Google and Microsoft accounts give access to tasks. They sign in with the
browser and need the OAuth client ID of a desktop app:

```bash
crispoffice accounts add --provider microsoft --client-id ID --write-tasks
crispoffice accounts add --provider google --client-id ID \
  --client-secret-file secret.txt
```

### Tags for one account

An account can add its own tags to new events. With this rule, every event that
gets the tag `Feiertag` is also tagged `Frei`:

```bash
crispoffice accounts tags ada --add Feiertag=Frei
crispoffice accounts tags ada --remove Feiertag
```

The rules apply to `add`, `import`, and `holidays`. They are stored with the
account on this computer. The desktop app does not use them, and neither do
commands with `--env-file`.

## Where passwords are kept

The CLI uses the store that is selected in CrispOffice, and can change it:

```bash
crispoffice credentials show
crispoffice credentials use vault --copy
crispoffice --keychain ~/work.keychain-db credentials use keychain
```

| Store | Contents | Shared with the app |
| --- | --- | --- |
| `system` | Windows user encryption, Linux Secret Service, or macOS login keychain | Windows and Linux |
| `keychain` | An existing macOS keychain file | Yes |
| `vault` | A file encrypted with a master password | Yes |
| `session` | Nothing is saved | – |

`--copy` copies the saved accounts and leaves the old store unchanged. Restart
the app after changing the store. `--store` uses another store for one command.
The vault asks for its master password, or reads it with
`--vault-password-file`.

On macOS, the app's system store is private to the app. Choose the vault or a
keychain file to share accounts with it. macOS can ask whether the program may
use an item that the app created, or read the app's data. On Windows, run the
CLI as the same user as the app.

## Calendar

```bash
crispoffice calendar calendars
crispoffice calendar tags
crispoffice calendar list --from 2027-01-01 --to 2027-03-31 --tag Lehre
crispoffice calendar add --title Klausur --date 2027-02-08 --tag Lehre,Prüfung
crispoffice calendar add --title Beratung \
  --start 2027-02-09T14:00 --end 2027-02-09T15:00
crispoffice --json calendar list --title Klausur
crispoffice calendar edit --id ID --on 2027-02-08 --title Nachklausur
crispoffice calendar delete --tag Lehre --to 2027-12-31 --yes
crispoffice calendar export termine.ics --tag Lehre
crispoffice calendar import termine.ics --tag Import --dry-run
```

Commands use the primary calendar unless `--calendar` names another one. Adding
or importing skips events with the same title and dates. `delete` only lists its
matches until `--yes` is given; Exchange moves them to Deleted Items. Repeating
events and meetings can be listed but not deleted.

`import` adds repeating events as single entries, from today for two years
unless `--from` and `--until` say otherwise. It keeps exceptions and the time
zones that the file defines. Hourly rules and rules by week number are refused.

## Holidays in Baden-Württemberg

```bash
crispoffice calendar holidays --dry-run
crispoffice calendar holidays --set public,school --to 2030-12-31
crispoffice calendar delete --tag Schulferien --to 2031-01-01 --yes
```

| Set | Tag | Source |
| --- | --- | --- |
| `public` | `Feiertag` | Calculated for any year |
| `school` | `Schulferien` | [Kultusministerium](https://km.baden-wuerttemberg.de/de/service/ferien), until 7 September 2030 |
| `university` | `Semesterferien` | [University of Tübingen](https://uni-tuebingen.de/studium/studienorganisation/semester-und-studienplanung/semestertermine/), until 30 September 2027 |

The published dates are part of the program, so later ones need an update of
`lib/src/holidays.dart`. Days that each school chooses itself are not included.
