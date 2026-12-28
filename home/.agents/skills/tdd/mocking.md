# Dependencies and Test Doubles

Dependency injection is for isolation and substitutability, not for turning internal collaborators into mocks. A test should exercise the real module under test; replace only what crosses the system boundary.

## Isolated tests (unit and component)

Inject external dependencies through an explicit interface so the test can supply a controllable boundary implementation and run the real module in isolation.

- Do not mock, spy on, or stub modules, classes, or functions you own.
- If an isolated test needs an internal collaborator replaced, fix the seam in production code instead: pass the dependency in, split the module, or move the boundary to the edge.
- Keep injected interfaces specific to the operations used, so each double has a simple, typed contract instead of one generic fetcher with conditional branches.

```typescript
// Real module under test; the external payment boundary is injected.
function processPayment(order: Order, paymentClient: PaymentClient) {
  return paymentClient.charge(order.total);
}
```

## Integration and end-to-end tests

These tests exercise real components together and use real dependencies wherever the environment can run them:

- a temporary or dedicated database, not an in-memory fake of your own data layer;
- the real filesystem in a temporary directory;
- a locally started server or service, and a real browser for user flows.

Use a double only when a dependency cannot run locally, such as a third-party API without a sandbox or a production-only service. Keep it at the boundary, make it behave like the real contract, and list the behaviors it leaves unverified.

## Boundaries that may be replaced

- External APIs and third-party services
- Time and randomness
- Network or process boundaries when the real dependency is unavailable locally

Prefer a real test database and real temporary files over doubles. Assert on observable behavior and returned results, not on calls to internal collaborators.
