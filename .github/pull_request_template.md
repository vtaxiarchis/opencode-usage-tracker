## Summary

<!-- What changed and why? Link any related issue. -->
-

## Testing

- [ ] `swift build -c release`
- [ ] `swift test` (needs a full Xcode install; CI runs it too)
- [ ] `cd adapters/opencode/opencode-usage-tracker && npm ci && npm run typecheck`
- [ ] Regenerated panel screenshots if the UI changed: `./scripts/build.sh >/dev/null && .build/release/OpenCodeUsage --snapshot docs/panel --demo`
- [ ] Checked light and dark panel rendering if appearance or palette changed

## Notes

<!-- Anything reviewers should know: breaking changes, version bumps, homebrew cask, etc. -->
-
