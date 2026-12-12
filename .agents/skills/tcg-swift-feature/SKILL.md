---
name: tcg-swift-feature
description: Add or change a Mintomo Swift feature, observable state, operation, or cross-feature destination.
---

Read [the feature playbook](../../../docs/architecture/feature-playbook.md) and [Swift ownership](../../../docs/architecture/swift.md). Choose the owning target and name the closest existing interaction. Reuse its lifecycle and navigation. For a new endpoint follow the sibling tcg-client-endpoint skill. For screens follow tcg-shared-ui. Verify cancellation, account changes, cache identity and the affected platform tests.
