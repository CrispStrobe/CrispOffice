These are synthetic one-page copies of `source.pdf`, generated locally with
qpdf 12.3.2 and verified by `qpdf --check` with their test passwords. For
example, use this command to reproduce the passwordless Revision 6 fixture.

```sh
qpdf --encrypt '' 'owner password' 256 --print=low --modify=none \
  --extract=n --cleartext-metadata -- source.pdf r6-empty.pdf
```

All credentials are fixture values.

| File | User | Owner | Additional qpdf options |
| --- | --- | --- | --- |
| r2.pdf | legacy | legacy owner | 40-bit, allow weak crypto, printing allowed |
| r3.pdf | legacy | legacy owner | 128-bit RC4, allow weak crypto, low-resolution printing |
| r4.pdf | legacy | legacy owner | 128-bit AES, low-resolution printing |
| r5.pdf | user password | legacy owner | 256-bit, force R5 |
| r6-empty.pdf | empty | owner password | low-resolution printing, no edits or copying, clear XMP |
| r6-unicode.pdf | Rätsel-北 | ägare-京都 | printing and editing disabled |
| r6-normalized.pdf | pass café IX | second owner | full-resolution printing |
| r6-literal.pdf | e + U+0301 followed by 124 lowercase x characters | literal owner | used to verify literal UTF‑8 and the 127-byte boundary |
