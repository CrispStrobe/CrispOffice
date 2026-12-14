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

On Windows, accounts are shared with the desktop app. They are encrypted for the
current Windows user, so run both as the same user. If CrispOffice is set to its
encrypted vault, the CLI stops instead of writing to a store the app ignores.

On macOS and Linux the CLI cannot save accounts. Pass `--env-file` to calendar
commands there. Google and Microsoft accounts still need the app's browser
sign-in.

## Calendar

```bash
crispoffice calendar calendars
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
events and meetings can be listed but not deleted, and files with repeating
events cannot be imported.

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
