# Quickies Flutter

The native reference is commit `4ea153f97920d7cae33e14fb9329ac329b54ff54`. Android supplies the target visuals and its most recent behavior. Swift supplies the iOS lifecycle and platform reference. Keep both reference implementations in the repository and add migration code under `flutter_app/`. Do not move or replace the native apps, their release workflows, package identity, or signing configuration.

Read [INDEX.md](INDEX.md) before editing. Update it in the same change whenever files or folders are added, moved, renamed, or updated. Record source references, what works, what needs device verification, and which migration conditions are still open. Around every 1,000 lines of Dart, format, analyze, run relevant tests and builds, compare the slice with the native implementation, and record the result before marking the slice complete.

Use `lib/app` for composition and navigation, `lib/core` for stable cross-feature concerns, and `lib/features/<feature>/{data,domain,presentation}` for feature code. Keep Android and iOS bridges out of feature widgets. Factor by cohesive behavior. Preserve the reference's error states, permissions timing, caching rules, gestures, and theme. Reuse original assets and catalogue contracts. App state comes from controllers and repositories through explicit interfaces. Do not add keys, replace user data, silently switch providers, deploy backend changes, or publish the migration as the production app.

Use separate test app identifiers until an upgrade build passes package/signature and real data migration checks. Never read or write production data from an automated test. Maintain a read-only, retryable upgrade path for legacy storage and keep native preferences and databases intact until import is verified. Distinguish runnable slices from parity; existing services, scopes, data and native OS behavior must be demonstrated before changing the default application.

Run `flutter analyze` and `flutter test` from this project with Flutter 3.50.3. The migration-only workflow runs Android Debug and unsigned iPhone device builds after analysis and tests pass. Use the workflow artifacts and link the exact verified commit when describing a build. Keep open parity work in INDEX.md.

Use the existing public RSS documents for international news. Record technical checks and publisher permissions independently in [RSS_COVERAGE.md](RSS_COVERAGE.md). Keep the full bundled audio database intact and off the reader startup path. Package publisher artwork only after redistribution rights are recorded.
