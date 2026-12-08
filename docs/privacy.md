# Privacy policy of the Lineup app

*This policy covers the Lineup app for iPhone and Mac as published on the App Store, and
this site. Its publisher is the seller named on the app's App Store page. Last change:
December 2026.*

## In short

- Lineup has no account with us, no analytics, no advertising, no tracking and no
  third-party code that collects anything.
- Lineup talks to one server: your hub, the server you host yourself and pair the app
  with. We, the publisher, have no access to your hub or to anything on it.
- Your hub may pass what you ask it on to the services you set up there, such as the AI
  model provider you chose. That happens on your server, under your accounts.
- The demo ("Try the demo" on the first screen) runs on sample data built into the app and
  sends nothing anywhere.

## What the app sends, and where

Everything Lineup shows and everything you write in it goes between the app and your hub
only: reminders, notes, pull requests and their checks, coding sessions, workouts, recipes,
meals and their photos, voice messages, chats with your assistant, the places you choose
and, only if you turn it on, your position near those places.

- **Pairing**: your hub gives the app a token, kept in your device's Keychain. Unpairing
  (Settings › About › Unpair this device) deletes the token, the app's offline copy and anything waiting
  to be sent.
- **Offline copy**: the app keeps the last data it received on your device, so it can show
  it without a connection.
- **Nothing else**: the app has no other server to call. Its only library outside Apple's
  own frameworks is Apple's open-source Markdown parser, which runs on the device. Crash
  reports reach the publisher only if you chose to share them with app developers in your
  device's settings, and come through Apple.

## What your hub does with it

Your hub is software you run, configured by you. What it stores, for how long, and which
services it calls is up to you:

- **The AI model**: your hub sends your questions, and the content they need, to the model
  provider you set it up with (for example Anthropic, OpenAI or Mistral), or to a model
  running on your own machine. Lineup itself never talks to a model provider.
- **Services you connect**: GitHub, your mail and calendar, your home devices and others
  receive what is needed to do what you ask.
- **Place names**: if your hub is set to name places, it sends a position outside your
  saved places to the map service it is set to.

The project's documentation says what each feature sends where
([settings.md](settings.md) lists every setting).

## Notifications

Apple only delivers notifications to the App Store app when they are signed with the
publisher's Apple push key, which your hub does not have. Today no push relay is run for
the published app, so it receives no push notifications from your hub: it refreshes when
you open it, and in the background when the system allows it.

If a push relay is offered later, this section will say exactly what it receives and
keeps before it is turned on. As designed, it would get only a generic alert, a badge
count and an opaque reference, never a title or a text, and keep only a fingerprint (hash)
of your device's push token ([hub.md](hub.md#push-notifications)).

## Permissions the app may ask for

All are optional, asked only when you use the feature, and can be changed at any time in
your device's settings.

- **Notifications and alarms**: to show what your hub sends and to ring your timers.
- **Camera**: to photograph a meal and to scan a pairing QR code.
- **Photos**: to attach a photo to a meal.
- **Microphone**: to record a voice message for your assistant. The recording goes to your
  hub only.
- **Face ID or Touch ID**: to lock parts of the app. The check happens on your device.
- **Location**: off by default. Once you turn it on, the app tells your hub when you arrive
  at or leave the places you chose, and roughly where you are. It never follows your route.
- **Local network**: to reach your hub when it runs at home, on your network.

## The demo

"Try the demo" on the first screen opens the app on sample data built into it: fictional
names, places and items. Nothing you do in the demo is sent anywhere. Leaving the demo
erases it.

## This site

This site sets no cookie and loads nothing from anywhere else. Its web server keeps an
ordinary access log (address, time, page asked for, answer) to keep the site running; the
pages that carry a hub's address in their path are not logged.

## Children

Lineup is not directed at children under 13.

## Your rights and contact

We hold no data about you as a user of the app. Your data is on your devices and on your
hub, where you can read, export and delete it.

For any question about this policy, open an issue on the project's repository:
[github.com/robinalexandre/lineup/issues](https://github.com/robinalexandre/lineup/issues).
For something you would rather not write in public, use the private form of
[SECURITY.md](../SECURITY.md); only the maintainer reads it. If you live in the European
Union, you can also complain to your data protection authority.

## Changes

When this policy changes, the new version is published at this address with its date, and
the repository's history keeps every earlier one.
