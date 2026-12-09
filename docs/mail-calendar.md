# Mail, calendar and contacts

| | |
|---|---|
| **What it does** | Reads your mailboxes (IMAP), calendars (CalDAV) and contacts' birthdays (CardDAV), and tells you about an email that matters as soon as it arrives. When you allow it: email drafts, flags, filing, and new calendar events. It never sends or deletes an email. |
| **What you need** | A provider that offers these standards with an app password: iCloud, Gmail (mail), Fastmail, Nextcloud, most hosts. Not Outlook.com, Microsoft 365 or Google Calendar, which need OAuth. |
| **Settings** | `MAIL_ACCOUNTS`, `MAIL_REALTIME`, `CALDAV_URL` / `CALDAV_USERNAME` / `CALDAV_PASSWORD`, `CALDAV_WRITE`, `CARDDAV_URL`; the wizard's `mail` and `calendar` items. All of them: [settings.md](settings.md#mail-and-calendar). |
| **Check it works** | `get_recent_emails` and `get_calendar_events` are in the startup log's tools; ask "what's on today?", "any email from my bank this week?". With `MAIL_REALTIME`, the log says `Mail watch: <account> is now idle` for each inbox watched. |
| **Verified** | Run against the real service: iCloud (mail, calendar, contacts) and Gmail (mail). Not run: Fastmail, Nextcloud and other servers ([below](#what-was-tried)). The mail watch (IDLE) was only run against a fake IMAP server in the tests. |

The agent reads your mailboxes over IMAP, your calendars over CalDAV and your contacts'
birthdays over CardDAV. These are open standards: any provider that offers them with a
password works. Reading is the default. Writing (drafts, flags, filing, new events) is a
choice you make per mail account and for the calendar.

`python3 scripts/setup.py` asks for all of this (the `mail` and `calendar` items of its
menu); the settings are described below for
doing it by hand.

## What the agent does

| | Read-only (default) | With writing turned on |
|---|---|---|
| Mail | Lists recent emails from every folder (inbox, your folders, the trash), searches by sender, recipient, subject or text, sent mail included, and reads one email whole. Its attached documents are kept for the conversation. | Saves a draft in your drafts folder, with files attached; changes or removes a draft; flags an email; files an email into one of your own folders, in the same account or another one; creates a folder. |
| Calendar | Events of a day or a range, from all calendars or the ones you name. | Adds an event to one calendar. |
| Contacts | Birthdays, shown as all-day events in the agenda. | Nothing: contacts are never written. |

What it never does, whatever the settings:

- **It never sends an email.** A draft waits in your mail app; you read it and press Send.
- **It never deletes an email** and never puts one in the trash, the junk, the sent or
  the drafts folder. Filing only goes to folders of your own.
- A draft it replaces or removes goes to the account's trash, where you can get it back.
  When the server can't move a single message there, the draft is left where it is.
- Reading never marks an email as read (folders are opened read-only, bodies are fetched
  with `BODY.PEEK`).
- It never changes or deletes a calendar event, and never invites anyone.

### When it asks first

Emails, drafts and calendar events are written by other people, so a request that read
them is *tainted*: the writes below then wait for your go, listed under the reply with
their exact content, and run only when your next message agrees
([Security model](../README.md#security-model)).

| Action | Runs at once | Waits for your go |
|---|---|---|
| Save a new draft | always (nothing leaves: it is a draft) | |
| Flag an email | in a request that read nothing | after any read |
| Add a calendar event | in a request that read nothing | after any read (an invitation, an email) |
| File an email into a folder | in a request that read nothing, when you asked | after any read; never by itself in a scheduled task |
| Create a mail folder | | always |
| Change or remove a draft | | always |

Every saved draft is noted under the reply by the code, with its recipients and files.
When a draft carries files and the request had read content written by others, the
note also asks you to check the recipients before sending.

### What you already did

Before a write runs or waits for your go, the agent looks at what you already did, and
does nothing when it is there:

- a draft to the same person with the same subject (its Re:/Fwd: marks left out), or the
  same email sent in the last 14 days: the draft is not saved;
- an event that day in any of your calendars (not only the ones it reads) starting
  within 30 minutes, or with a title naming the same thing or the same place: the event
  is not added.

`check_email_answered` tells it whether you already wrote back to someone (what you sent
them since their email came, and your drafts to them), before it tells you to answer.
When you still want a second one, say so: the agent then passes `even_if_done`.

## Mail

```bash
MAIL_ACCOUNTS=[{"name":"Personal","host":"imap.example.com","username":"me@example.com","password":"app-password","write":true}]
```

One JSON list on one line, one object per account:

| Field | Default | Meaning |
|---|---|---|
| `name` | required | Short name the agent uses for the account ("Personal", "Work"). |
| `host`, `port` | required, `993` | IMAP server, over TLS. |
| `username`, `password` | required | The login. Use a password made for one app, see below. |
| `write` | `false` | `true` lets the agent save drafts, flag and file in this account. |
| `address` | the username | The From address of drafts, when you log in with a user name that is not your address. |
| `mailbox` | `INBOX` | The inbox. |
| `drafts`, `sent`, `trash` | found by itself | The exact folder names, only when the agent picks the wrong ones (see "Special folders"). |
| `realtime` | `true` | `false` leaves this account out of [new mail as it arrives](#new-mail-as-it-arrives): its mail is then only read by your tasks and when you ask. |
| `auth_servers` | known providers | The exact names (authserv-ids) your provider writes its `Authentication-Results` headers under (e.g. `["mx.google.com"]`), the only ones trusted to say who sent an email, so that a [rule for a sender](standing-approvals.md) can apply. Empty: Gmail's (`imap.gmail.com`) and iCloud's (`imap.mail.me.com`) are known; with any other provider no sender's rule applies until you name them here, as seen on top of an email you received. |

### Providers

Use an *app password*: a separate password for one program, that you can revoke
without changing your own. Most providers require it as soon as two-step login is on,
and refuse your normal password over IMAP.

| Provider | Host | How to get the password | Notes |
|---|---|---|---|
| iCloud Mail | `imap.mail.me.com` | [account.apple.com](https://account.apple.com) > Sign-In and Security > App-Specific Passwords. Two-factor authentication must be on. | The username is your iCloud Mail address, or only the part before the `@` when the full address is refused; in that case set `address` so drafts carry the right From. The same password works for the calendar and the contacts. |
| Gmail | `imap.gmail.com` | [myaccount.google.com/apppasswords](https://myaccount.google.com/apppasswords). 2-Step Verification must be on. | Not available on accounts in the Advanced Protection Program, and a Google Workspace administrator can turn app passwords off. |
| Fastmail | `imap.fastmail.com` | Settings > Privacy & Security > App passwords > New app password, with access to mail (and to calendars and contacts to use them too). | |
| Another provider or your own server | its IMAP host | An app password where the provider has them, else the account's password. | Port 993 with TLS only: STARTTLS on port 143 is not supported. |
| Outlook.com, Microsoft 365 | | | Not supported: they only accept OAuth sign-in for IMAP. |

### What differs between providers, and how it is handled

The agent looks at what the server says rather than at who the provider is, so an
unlisted server follows the same rules.

- **Special folders** (drafts, sent, trash, junk). Found by the marks the server puts on
  them (SPECIAL-USE, RFC 6154: Gmail, Fastmail, iCloud and most current servers), then
  by their usual names in English, French, German, Spanish, Italian and Dutch
  ("Sent Messages" and "Deleted Messages" on iCloud, "Brouillons", "Papierkorb"...).
  When yours are named otherwise, name them in the account: `"drafts":"To finish"`,
  `"sent":"Outgoing"`, `"trash":"Bin"`. A folder named there is never a place emails are
  filed into. Without a drafts folder found or named, drafts go to `Drafts`.
- **Folder separator.** Sub-folders are `Parent/Child` on some servers and
  `Parent.Child` on others; the agent reads the separator from the server. On servers
  that keep every folder under the inbox (`INBOX.Invoices`), new folders go there too.
- **Gmail labels.** In Gmail a folder is a label and "All Mail" holds every email. The
  agent recognises Gmail by a capability the server announces (`X-GM-EXT-1`), not by its
  host name. It then reads the inbox, All Mail (minus what is in the inbox, sent,
  drafts, chats, trash and spam) and the trash, so an email shows once. Filing an
  archived email adds the label and leaves it in All Mail. Gmail's own folders
  (`[Gmail]/...`) may have names in your language; they are found by their marks.
- **Filing across accounts.** The email is copied into the other account's folder with
  its date and read state, the copy is checked, and only then the original is archived
  when its server has an archive that keeps everything (Gmail's All Mail). On other
  servers the original stays where it was: nothing is deleted to complete a move.
- **Moving.** With the server's `MOVE` command where it exists; else copy, then remove
  only that email (`UID EXPUNGE`); on a server with neither, the email is copied and the
  original stays.
- **Searching.** One search term with accents at a time (a limit of IMAP's search
  command), and the recipient must be written without accents. A search reads every
  folder and can take a minute on a large mailbox.
- **Connection limits.** Providers cap the simultaneous connections per account (15 on
  Gmail, your phone's included). The agent opens at most four per account and waits a
  little when the server says it is full.

### Follow-ups

With an account that has `"write":true` and a chat channel (WhatsApp or Telegram), the
agent can follow up an email that expects an answer (a quote, a landlord, an
administration). After saving such a draft, it proposes `follow_up_email`, which waits
for your go like any write; you can also ask for one on an email you already sent.

From then on the code watches, every half hour between 08:00 and 21:00:

- until you send it: the Sent folder of every account, for an email to that address with
  the same subject (its `Re:` and `Fwd:` left out). Not sent within 14 days, the
  follow-up is dropped silently;
- once sent and `FOLLOW_UP_DAYS` (5) have passed: the inboxes, for any email from that
  address since. One found closes it silently. None: one choice in the chat, "Draft a
  follow-up", "Wait 3 days", "Drop it".

"Draft a follow-up" starts a request the code writes from what it stored (never from an
email): the agent reads your email and saves a short follow-up to that address alone,
in its thread; a draft to anyone else waits for your go. Nothing is sent: it waits in
your drafts. "Drop the follow-up for Sam" or "what are you following up?" work at any
time. The follow-ups are kept in `DATA_DIR/followups.json`; `FOLLOW_UPS=false` turns
them off.

Without a chat there are no follow-ups: the question needs an answer you tap.

### New mail as it arrives

**In plain words.** Your mail server tells the agent the moment an email lands in your
inbox, so an email that matters (someone waiting for an answer, money, a deadline, an
appointment, a parcel) reaches you within a minute instead of at the next briefing.
Newsletters and notifications are never told, and when nothing matters you hear
nothing. Anything the email suggests doing (a draft, filing it, an event) is only
proposed: it waits for your go, as after any email. Your own tasks (the briefing, a
task that files invoices) keep running as before, and never tell you again about an
email you already heard of.

It is on by default with a mailbox and a way to reach you (a chat or ntfy), between
07:00 and 22:00 (`MAIL_REALTIME_FROM_HOUR`, `MAIL_REALTIME_TO_HOUR`); what arrives at
night is left to your tasks, the morning briefing first. `MAIL_REALTIME=false` turns it
off, `"realtime":false` in an account leaves that one out. With the hub, the Lineup app
lists it among the features (`mail_realtime`) and can turn it off for the next start.

**How it works.** For each account, the agent keeps one IMAP connection open on the
inbox, read-only (`EXAMINE`), in `IDLE` (RFC 2177): the server pushes `EXISTS` when a
message arrives. The agent then asks for the new UIDs and their `Message-ID` only, waits
20 seconds so a burst arrives as one, and hands the account and id of each (never their
text) to the same run a repeating task gets: it starts *tainted*, reads them with
`read_email`, and answers `NOTHING_NEW` when none matters, which sends nothing.

- **One connection per account**, on top of the four the agent may open to read (Gmail
  allows 15). It sleeps in the socket: no polling. `IDLE` is renewed every 24 minutes,
  under the 29 the RFC lets a server drop an idle client after.
- **Drops and restarts.** A lost connection is opened again after 5 seconds, then twice
  as long each time up to 30 minutes; a refused login is tried again an hour later. The
  last message seen is kept in `DATA_DIR/mail-watch.json`: after a restart, what
  arrived in the meantime is told, when the agent was away less than 12 hours (older
  mail is left to your tasks). At most 20 emails per run.
- **Fallback.** A server without `IDLE`, or that refuses it, is left to your tasks alone
  (the log says so) and tried again a day later. Nothing changes for the tasks.
- **Never twice.** `DATA_DIR/mail-told.json` keeps, for two weeks, each email by
  `Message-ID` (its inbox id when it has none): the ones the watch handled, and the ones
  a task's `get_recent_emails` listed first. In a task's run, an email the watch already
  handled comes marked `told_in_real_time`, so the task does not report it again, and
  still files it when that is the task's job; an email a task saw first is not told
  again by the watch.
- **Credentials** go to the server in the `LOGIN` command only; no log line carries the
  login, the password or the server's answer to a refused login.

| Provider | Push over IMAP (`IDLE`) | Notes |
|---|---|---|
| iCloud Mail | yes | App-specific password, as for reading. |
| Gmail | yes | App password; IMAP must be on in Gmail's settings. Gmail's own push (Pub/Sub) needs a Google Cloud project and OAuth: not used, IDLE gives the same minute. |
| Fastmail, Yahoo, most hosts (Dovecot, Cyrus) | yes | App password. |
| Outlook.com, Hotmail, Microsoft 365 | yes, but | The server has IDLE, but only takes an OAuth login (XOAUTH2), which the agent does not have yet: not readable at all for now. Microsoft Graph's change notifications would need an app registration, OAuth and a public HTTPS webhook. |
| A server without `IDLE` | no | Left to your tasks, as before. |

### Folder suggestions

**In plain words.** When you read an email of your inbox, the agent proposes one of your
own folders for it: "File in « Sam Lee »?", or "Create « Tenants/Jo Park » and file it
there?" when it clearly belongs to a new person next to folders you already keep for
others like them. One tap files it (making the folder first), one tap dismisses it;
nothing moves without your tap, and a dismissed sender gets no suggestion for 30 days.
Newsletters, notifications and no-reply senders never get one.

**Where you see it.** In the chat, when the agent shows you one email (it read it with
`read_email` at your request), the suggestion waits under its reply like any action after
an email: the app's card (Approve all files it, the folder made first), a choice in
WhatsApp or Telegram, or "yes" in a new message. Turned down there, its sender is
dismissed. The Lineup app can also ask for an email's suggestion and show it under the
email's header with Accept and a cross ([hub API §23](hub-api.md#23-mail-folder-suggestions)).
None of the apps has a screen that shows an email yet: the route is there for one.

**How the folder is picked**, the cheapest way first, and nothing when no step is sure:

1. **The thread**: an earlier email of the same conversation is in a folder.
2. **The sender**: most (60 %) of the emails from that address you filed are in one folder.
3. **The domain**, unless it is a public provider's (Gmail, iCloud, Outlook...): at least
   two of its emails, 70 % of them in one folder.
4. **A name**: one folder named after the sender ("Sam Lee" for Sam Lee) or their domain
   ("Acme" for acme.example).
5. **The model, once**, for the rest: given your folder list and the email's sender,
   subject and first 300 characters, it answers one of the folders, a new sub-folder of a
   folder that already holds sub-folders, or none (most emails). `MAIL_FOLDER_MODEL` sets
   the model, `LLM_MODEL` otherwise; on a Claude subscription the call goes to the plan.

What was filed where is read from your folders themselves, once a day: the `From` and
`Message-ID` headers of the newest 200 emails of each folder of every account that has
`"write":true`, kept in `DATA_DIR/mail-folder-index.json`. A Gmail email may be suggested
an iCloud folder: it is then filed as `move_email` does between accounts (copied, checked,
archived in Gmail). Only an inbox's emails get a suggestion, never one already filed,
nor your own.

**What the agent may and may not do.** The suggestion is computed by the code and, for the
last step only, from what the model answers about the email, which is someone else's
words: the answer can only name one of your folders or a new sub-folder next to existing
ones, and it runs only on your tap, exactly as shown. In the chat it is parked like any
write after a read (`create_email_folder`, then `move_email`): never in a scheduled task,
at most one per request, and filed at once only under a rule you gave for that sender (see
below), when the folder comes from your own filing history, the sender was authenticated by
your provider and the email holds no words aimed at an assistant. Every rule of filing stays: never the trash, the junk, the sent or the drafts,
nothing deleted.

**From suggestions to rules.** Accept the same folder for a sender's emails twice (in the
chat or the app) and the code offers, once: "Always file the emails from sam@example.com
in “Tenants/Sam”?". Yes makes a [standing approval](standing-approvals.md) for that sender
only, through the same mechanism and checks as the others; no means it is never offered
again. The Lineup app's Mails screen lists these rules, what they did in the last 30 days,
and undoes a filing ([standing-approvals.md](standing-approvals.md#the-mails-screen)).

`MAIL_FOLDER_SUGGESTIONS=false` turns it off; with the hub, the Lineup app lists it among
the features (`mail_folders`) and turns it on or off at once. Dismissals are kept in
`DATA_DIR/mail-folder-suggestions.json`.

## Calendar

```bash
CALDAV_URL=https://caldav.example.com/dav/
CALDAV_USERNAME=me@example.com
CALDAV_PASSWORD=app-password
CALDAV_CALENDARS=              # only these, by name; empty: all
CALDAV_WRITE=false             # true: the agent may add events
CALDAV_DEFAULT_CALENDAR=       # where new events go, by name
```

| Provider | `CALDAV_URL` | Password |
|---|---|---|
| iCloud | `https://caldav.icloud.com` | An app-specific password, as for iCloud Mail. Username: your Apple Account email. |
| Fastmail | `https://caldav.fastmail.com/dav/` | An app password with access to calendars. |
| Nextcloud | `https://<your host>/remote.php/dav` | Settings > Security > Devices & sessions > Create new app password. |
| Another CalDAV server (Radicale, Baikal, a hosting provider...) | its DAV address | The account's password, or an app password. |
| Google Calendar, Microsoft 365 | | Not supported: their calendars need OAuth sign-in. A [connector](connectors.md) can reach them when the provider has an MCP server. |

New events go to the calendar named in `CALDAV_DEFAULT_CALENDAR`. Without it, to the
one the server gives as your default (iCloud and Fastmail do; the setting of your phone
or the provider's website), and when the server gives none, to the first calendar that
takes events, among those in `CALDAV_CALENDARS` when you listed some. The agent says
which calendar the event went to.

An event has a title, a start, an end (one hour, or one day for an all-day event, when
none is given), a place and notes. Times are in `TIMEZONE`.

## Contacts' birthdays

```bash
CARDDAV_URL=https://contacts.example.com
CARDDAV_USERNAME=              # empty: the CalDAV login
CARDDAV_PASSWORD=
```

Providers show a "Birthdays" calendar built from your contacts, but usually don't
serve it over CalDAV (iCloud doesn't). So the agent reads the birthdays from the
contacts themselves and shows them as all-day events in the agenda, with the age when
the contact has a birth year. It works without a calendar too.

| Provider | `CARDDAV_URL` |
|---|---|
| iCloud | `https://contacts.icloud.com` |
| Fastmail | `https://carddav.fastmail.com/dav/` |
| Nextcloud | `https://<your host>/remote.php/dav` |
| Another CardDAV server | its DAV address |
| Google Contacts | Not supported (OAuth sign-in). |

The contacts are read at most every six hours and only names and birthdays are kept:
nothing else of a contact reaches the model, and no contact is ever written.

## What was tried

The code was first written against iCloud (mail, calendar, contacts) and Gmail (mail).
The test suite runs it against simulated servers, including one with dotted folder
names under the inbox and no special-folder marks. Fastmail, Nextcloud and other servers
are handled through the standards above but were not tried against the live services:
if something is off with yours, the per-account folder settings are the first thing to
try, and an issue with the provider's name is welcome.
