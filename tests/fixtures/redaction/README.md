# Redaction corpus

The cases both redaction layers are tested on (`tests/test_redaction.py`): the server's
`intelligent_home_agent.redaction` and the copy the session uploader carries.

- `must_mask.json`: text that holds a secret. `leaks` are the parts that must never come
  out; `expected`, when given, is the exact redacted text (with `[secret]`).
- `must_pass.json`: text with no secret, left exactly as it is.

Every text of both files is also put in a PR record (title, description, comment) and in a
config repo note: the refresh and the writer must take them (`tests/test_hub_github.py`,
`tests/test_redaction.py`); and two or three of them joined, some cut short, must come
out holding nothing and unchanged by a second pass. Whatever the config sync refuses to
push (its `SECRET_RE`, copied in the test), the writes refuse and the masking hides.
- `known_gaps.json`: text that still leaks (see Known gaps below); `leaks` must still come
  out, in both layers.
- `must_drop.json`: user lines of a transcript (the uploader only). What Claude Code wraps
  in its own elements (a `!` command's output, a wrapper it may add later) is never sent:
  `leaks` must not appear in the message, `text` is the message's text when one is left
  (`null`: no message).

No fixture holds a real-looking token as is, so no secret scanner flags the repo: `⟦ab*4⟧`
is `ab` four times (`abababab`), expanded when the corpus is read.

## Known gaps

Shapes the rules still let through whole, in both layers. They are known, not missed:
`known_gaps.json` holds one case of each, and `tests/test_redaction.py` fails as soon as
one of them is masked, so this list cannot go stale: a case moves to `must_mask.json` when
a rule covers it.

- A value given before its name: `{"value": "…", "name": "DB_PASSWORD"}` (Swift's
  `set("…", forKey: "password")` is masked).
- A secret inside a tuple or a call's arguments with no secret name beside it:
  `auth=('jane', '…')`, `sql.Open("mysql", "jane:…@tcp(h:3306)/db")` (Go's DSN; `dsn := "…"`
  is masked). A call that names it is masked: `define('DB_PASSWORD', '…')`,
  `os.Setenv("API_TOKEN", "…")`, `setPassword("…")`, `[["password", "…"]]`.
- `doppler secrets set "API_TOKEN" …` (the quoted name is masked, the value kept), and a
  value on a continuation line after `doppler secrets set NAME \`.
- What counts as a reference although it holds a literal: `TOKEN=$(curl -d 'p=…' …)`,
  `{{ x | default("…") }}`.
- `http -a jane:…` (HTTPie's auth flag).
- A literal more than 1 000 characters into its statement, after a fallback
  (`x or … "…"`): the statement is read up to that bound.
- A password written as prose: "the password is …", "le mot de passe est …".
- A label of several words whose hint is not the last word (`Clé API : …`,
  `Token GitHub: …`, `API key for prod: …`) holding a value a person wrote (`hunter`):
  only a generated-looking value is masked there, so prose (`token refresh: done`) stays.
  A label with more than three words after its hint is not read as one.
- A here-string to a command that reads its password on stdin
  (`docker login --password-stdin <<< …`); `echo … | docker login --password-stdin` is
  masked.

Bounds the rules read with, which are not gaps: a run of blanks is read as 32 blanks at
most (the text comes back with its runs as written), and a strong name's bracket still
open 2 000 characters on, or its statement running past that, masks the rest of the
statement.

Bounds past which a value is read no further, so a value past them leaks:

- the lines below a YAML key or a TOML table named like a secret, or below a Kubernetes
  Secret's `data:`: the first 40;
- JSON written inside a string: up to 8 backslashes before its quotes (nested five times
  is past it);
- a here-document assigned to a strong name: its first 200 lines;
- a private key's body with no END line: 400 lines;
- an AWS secret key: within 400 characters of its key id, on its line or the next;
- fields between a setting's name and its value (`"slotSetting": false,`): three.

A table's column whose header cell names a secret (`| user | password |`, a CSV's or a
TSV's first line, psql's output, an HTML `<th>`) is masked in the rows below, up to a blank
line or a row with another number of cells; a CSV header is one only when every cell is a
field name, so a sentence with commas is none.
