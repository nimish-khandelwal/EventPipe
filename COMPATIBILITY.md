# Compatibility policy

## Support window

| | Supported |
| --- | --- |
| iOS deployment target | 15.0 and newer |
| Build SDK | Always the current released Xcode SDK |
| Swift | 5.9+ (Xcode 15+) |
| macOS (for host tooling/tests) | 12.0 and newer |

The deployment target moves forward at most once per **major** version, and
never to an iOS version less than three years old at the time of release.

## API stability

- Versioning follows [Semantic Versioning 2.0](https://semver.org). Public API
  removals or source-breaking changes happen only in major releases.
- Everything `public` in this package is a commitment: we keep it working for
  at least one year or one major version, whichever is longer.
- Newer OS APIs are adopted behind `@available` guards with a real fallback on
  the floor OS version — never as a hard requirement.

## Deprecation policy

1. A symbol is first marked `@available(*, deprecated, message:)` pointing at
   its replacement, in a **minor** release.
2. It keeps working, warnings only, for at least one full minor release cycle
   and at least 6 months.
3. It is removed in the next **major** release, and the removal is listed in
   the CHANGELOG migration notes.

## Wire format

The upload payload is `{"events": [...]}` — an envelope object, not a bare
array, precisely so fields can be added without breaking existing collectors.
New payload fields will only ever be additive within a major version.

## What we test against

CI builds and tests every push on the two most recent major iOS versions (see
`.github/workflows/ci.yml`). The Thread Sanitizer runs in CI on every push.
