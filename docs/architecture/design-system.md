# Screen patterns

Start with the existing Mintomo screen that has the same interaction. Keep platform navigation, accessibility, keyboard behavior and localized labels intact.

| Interaction               | Shared building blocks                                                                                          |
| ------------------------- | --------------------------------------------------------------------------------------------------------------- |
| Browsing and searching    | TCGCollectionList, TCGCollectionRows, TCGCollectionSearch and TCGCollectionSearchHelp                           |
| Filters and sort          | TCGSortFilterControls with registered keys. Card-specific options and TCGCollectionFilters live in TCGFeatureUI |
| Initial load              | TCGLoadingView or the list's loading row with a localized title                                                 |
| Empty or filtered         | TCGCollectionEmptyContent for first use and TCGCollectionNoMatches for a filtered query                         |
| Pagination                | TCGCollectionListData and TCGCollectionPagination. Let the list own scroll triggers and retry                   |
| Card details              | PricedCardDetailView, shared artwork, variants and CardHeadlinePrice                                            |
| Editors                   | Grouped Form or existing card fields, tcgSheet, TCGSheetSubmitButton and TCGInlineError                         |
| Confirmation and feedback | Native confirmationDialog with destructive role, shared toast and wishlistFeedback                              |
| Settings                  | SettingsLayout sections and injected destinations                                                               |

Keep committed rows visible while refreshing. A continuation failure retries the failed page. A changed filter or account starts a new session. Keep form values after recoverable failure, disable repeated submission and block dismissal while saving. A submit action keeps its accessible name while the spinner is visible.

Swift lint forbids `AnyView` in app code and tests. Use `some View` for return values, generic view parameters for injected content and `@ViewBuilder` for conditional composition.

Generic controls receive Text, bindings, actions or view builders. Put client-aware adapters in TCGFeatureUI. Keep localized strings with the target that renders them. Reuse component metrics before adding constants.

See [specialized interactions](exceptions.md) for cases where a different control is deliberate.
