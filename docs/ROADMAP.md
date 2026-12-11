# Roadmap / future work

Ideas that are agreed-on direction but not yet scheduled. Each entry notes
why it isn't built yet, so future-us doesn't rediscover the blocker.

## Live notifications (push when a followed channel goes live)

The most-requested feature class for any Twitch companion app. Not a
settings toggle away — it's an architecture decision:

- **Real push** requires EventSub **webhook** subscriptions (the app uses
  websocket EventSub, which only works while the app runs) delivered to a
  server we'd have to run, which then fans out APNs pushes. Costs: server
  hosting, APNs key management, per-user subscription bookkeeping against
  Twitch's webhook quota.
- **Poor-man's version**: BGAppRefresh polling `/streams/followed` and
  firing local notifications. Unreliable timing (iOS decides when), but
  zero server. Could ship first as "best effort" with clear expectations.
- UI landing spot exists: a **Notifications** section on the You tab
  (sibling of Highlights' sound toggle; per-channel opt-in like Twitch's
  bell icon would live on a channel page once one exists).

## Home tab extras

- "All follows" could absorb the Following sheet entirely (the switcher's
  "Browse Follows" still opens it as a sheet today).
