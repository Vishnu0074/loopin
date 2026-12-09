# Loopin recommendation architecture

## Active engine

Loopin V2 (YouTube Music) is the only recommendation engine used by the app.

The app routes all active recommendation surfaces through `YouTubeMusicService`:

- **Radio / next-song queue:** `GlobalAudioService` requests candidate batches through `recommendationsFor`. Later refills use the last queued YouTube track as the next seed.
- **Discover:** `RecommendationService.loadDiscoverFeed` searches YouTube Music for popular songs.
- **Loopin Mix:** `RecommendationService.loadPersonalMix` uses a liked track as a seed for YouTube Music radio.
- **Repeat:** `RecommendationService.loadRepeatPlaylist` uses a liked track as a seed for YouTube Music radio.

The player no longer exposes an engine switch. The V2 indicator is informational only.

## Legacy engine preservation

The previous Django-backed recommendation implementation is retained in
`lib/services/recommendation_service.dart` as
`buildLegacyRecommendations`. Its endpoint contract and parsing logic are
preserved for future integration or migration work, but active app flows must
not call it.

The old backend endpoints (for example `/recommendations/next/`,
`/recommendations/discover/`, `/recommendations/mix/` and
`/recommendations/repeat/`) are not used by the active recommendation
surfaces in this client.

Do not delete the legacy implementation or its backend models/data collection
as part of this client-side switch. If it is ever reactivated, it should be
implemented behind a separately reviewed feature boundary and should not
become a second active recommendation engine by accident.

## Re-enabling or changing the engine later

1. Keep `YouTubeMusicService` independent from the legacy backend service.
2. If a future engine is added, define an explicit provider interface and
   route all recommendation surfaces through that interface.
3. Add contract tests for queue refill, Discover, Mix and Repeat before
   exposing any engine selector.
4. Keep recommendation candidate telemetry separate from listening events.
5. Document the data collected, retention, and backend endpoints before
   enabling recommendation-specific collection.

## YouTube Music integration caveat

The current `YouTubeMusicService` uses the undocumented YouTube Music
`WEB_REMIX` internal API and a third-party stream resolver. These are not the
official YouTube Data API recommendation endpoints and are not a stable,
officially supported integration. YouTube may change or restrict them without
notice. Keep requests bounded, handle empty/error responses, and retain
playback fallback behavior. Review applicable YouTube terms and playback
requirements before production distribution.

## Verification checklist

- [ ] Queue refill uses YouTube V2 only.
- [ ] Discover uses YouTube Music search.
- [ ] Mix and Repeat use YouTube V2 radio seeded from liked songs.
- [ ] No active UI allows switching to the legacy engine.
- [ ] No active client recommendation flow calls the legacy Django endpoints.
- [ ] Legacy implementation remains available for future reference.
