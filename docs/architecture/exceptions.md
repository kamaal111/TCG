# Specialized interactions

Keep an exception as narrow as its interaction. Include the exact declaration, the convention it varies from, and the behavior that requires it. A documented difference does not disable a lint rule.

| Declaration                   | Shared pattern            | Reason                                                                       |
| ----------------------------- | ------------------------- | ---------------------------------------------------------------------------- |
| BinderPageView                | Collection list scrolling | Horizontal binder navigation tracks page edges and drag gestures             |
| BinderSlotView.slotButton     | Sheet submission progress | The indicator represents artwork loading inside a selectable slot            |
| TCGWishlistScreen.wishlistRow | Sheet submission progress | A price can be stale during currency changes while the row stays selectable  |
| SetProgressView               | Indeterminate loading     | Ownership progress has a known numerator and denominator                     |
| TCGSearchScreen               | Collection empty content  | An unsubmitted search offers history and suggestions                         |
| TCGAppSettingsSheet           | Feature sheet             | Scene-level settings owns platform navigation and the signed-out entry point |
