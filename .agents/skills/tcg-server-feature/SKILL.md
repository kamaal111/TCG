---
name: tcg-server-feature
description: Add or change a TCG API operation, route, domain policy or repository implementation.
---

Use [the server guide](../../../docs/architecture/server.md) and [production examples](../../../docs/architecture/feature-playbook.md). Start with a validated endpoint contract and ownership test. Put multi-step work in the domain's application layer, inject narrow contracts through request composition, and keep provider imports in adapters. Verify the OpenAPI contract and the relevant integration and architecture tests.
