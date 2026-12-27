# ``PropertyExpectations``

Report a failed check to Swift Testing, and let the test go on.

## Overview

`check` from `PropertyTesting` throws, which ends the test. `expect` takes the same arguments, but records an issue at its
line. This is the only module that imports Testing, so add it to test targets only.

```swift
@Test func reversing() {
    expect(∀(.array(of: .int), { xs in Array(xs.reversed().reversed()) ≡ xs }))
    expect(∀(.array(of: .int), { xs in xs.reversed().count ≡ xs.count }))
}
```
