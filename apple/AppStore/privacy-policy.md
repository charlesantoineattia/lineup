# Lineup privacy policy

*Last updated: {{DATE}}. Publisher: {{PUBLISHER}}. Contact: {{CONTACT_EMAIL}}.*

<!-- A template: whoever publishes Lineup on the App Store fills the placeholders, checks each
section against their own push relay, and publishes the page at {{PRIVACY_POLICY_URL}}.
`python3 apple/AppStore/check_metadata.py --release` fails while a placeholder is left. -->

Lineup is the companion app of a server you host yourself, called your hub. This policy says
what the app does with your data, what the publisher receives, and what it keeps.

## In short

- Lineup has no account, no analytics, no advertising and no tracking.
- What you see and write in Lineup is sent only to the hub you paired the app with. The
  publisher has no access to your hub or to anything on it.
- If your hub has no Apple push key of its own, it can send its notifications through the
  publisher's push relay. The relay gets only a generic alert, a badge count and an opaque
  reference, forwards them to Apple, keeps nothing of them, and keeps only a fingerprint
  (hash) of your device's push token.

## What stays between the app and your hub

Lineup reads and writes your data on your hub: reminders, notes, pull requests and their
checks, sessions, workouts, recipes, meals and their photos, the places you choose and, only
if you turn it on, your position near those places. The app keeps an offline copy on your
device. You control your hub: what it stores and for how long is up to you and to the
software you run on it.

The pairing gives the app a token, kept in your device's Keychain. Unpairing deletes the
token, the offline copy and what was waiting to be sent.

## Permissions the app may ask for

All are optional and can be changed in your device's settings.

- **Notifications and alarms**: to show what your hub sends and to ring your timers.
- **Camera**: to photograph a meal and to scan a pairing code.
- **Photos**: to attach a photo to a meal.
- **Face ID or Touch ID**: to lock parts of the app. The check happens on your device.
- **Location**: off by default. When you turn it on, the app tells your hub when you arrive
  at or leave the places you chose, and roughly where you are. It is sent to your hub only.
  If your hub is set to name places, it sends a position outside your places to the map
  service it is set to.

## What the publisher receives: the push relay

Apple delivers notifications to Lineup only when they are signed with the publisher's key.
A hub that has none sends its notifications to the publisher's push relay, which signs them
and hands them to Apple. The app itself never contacts the relay: your hub does.

For each notification the relay receives your device's push token, a generic alert, a badge
number, a category and an opaque reference. The real title and text stay on your hub: the
app fetches them from there. The relay passes the notification to Apple and stores none of
it.

The relay keeps:

- for each hub that registers: an identifier, the name the hub gave itself, a hash of its
  secret, the date it registered and the day of its last notification. {{RELAY_HUB_RETENTION}};
- for each device: a hash (SHA-256) of its push token, the hub it belongs to and the date.
  {{RELAY_DEVICE_RETENTION}}.

The relay's logs hold the hub's identifier, the first characters of the token's hash and,
when a hub registers, the address of the hub's server. They never hold your device's address
or the content of a notification.

This data is used only to deliver your notifications. It is not sold, shared or used for
anything else.

## Demo mode

"Try without a hub" runs the app on sample data built into the app. Nothing is sent
anywhere. Leaving the demo erases it.

## Children

Lineup is not directed at children under 13.

## Your rights

You can stop the relay from holding anything about your device by unpairing the app, by
turning off notifications, or by asking your hub to remove the device. To ask the publisher
about the relay's data, or to have it deleted, write to {{CONTACT_EMAIL}}. If you live in the
European Union you can also complain to your data protection authority.

## Changes

If this policy changes, the new version is published at this address with its date.
