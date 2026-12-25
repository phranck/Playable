# One window whose state and layout are computed without views

Everything happens in one window: nothing opens a second one, there is no sidebar and no back button. What is open, how Escape leads back and how wide every spine is are decided by two plain objects, `LWShelfState` and `LWShelfLayout`, that know neither views nor windows. Views only show their result.

## Consequences

- The rules for width, order, limit and Escape are tested without a window.
- Colors, bindings, layout and state live in `App/Shared`, so that iPad and iPhone can use them.
- The old grid, the navigation controller, the settings window and the About window are removed only once their replacement works.
