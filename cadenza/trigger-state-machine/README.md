# Trigger state machine

A small Swift package with no dependencies that decides what a press of the shortcut means: when a hold or a tap starts a
recording, when it is committed, and when it is discarded. It has no user interface and no system events, audio, network
or timers. The clock is injected, and every event returns the new state together with an ordered list of actions, so the
whole behavior can be tested deterministically with a fake clock.

The app can run its recordings through this state machine behind the `triggerCoordinatorEnabled` setting, which is off by
default; the app's normal path does not depend on it.

## Tests

```sh
./cadenza/trigger-state-machine/run-tests.sh
```

A change to trigger behavior needs a test that fails without it. Passing tests with a fake clock do not prove real shortcut behavior on a Mac; say what you tried on a real keyboard.
`diagnostics/loopback_probe.py` is a local-only fixture for provider network checks: synthetic audio, dummy credentials,
nothing stored.
