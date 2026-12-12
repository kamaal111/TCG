---
name: tcg-shared-ui
description: Design or extend a Mintomo SwiftUI screen, list, editor, control, or shared interaction.
---

Choose a pattern from [the design system](../../../docs/architecture/design-system.md). Read the closest production screen and its tests. Reuse the same controls for loading, retry, submission, confirmation and feedback. Keep domain adapters in TCGFeatureUI and generic SwiftUI in TCGDesignSystem. Document specialized interactions in [exceptions](../../../docs/architecture/exceptions.md). Follow the sibling swift-snapshot-testing skill on both platforms and synchronize catalogs in the owning target.
