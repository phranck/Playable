# A book follows from the permanent ID of its podcast

The same podcast has the same book on every shelf, so its look must not depend on a device, an account or the order of subscriptions. All measures and patterns are computed from the permanent ID (`podcast:guid`, otherwise the UUIDv5 the Podcasting 2.0 namespace derives from the feed address). Only the number of the binding, 1 to 42, can come from the directory, where a language model picked it once by subject. Without such a number the ID decides.

## Consequences

- Number, order and values of the bindings are frozen with the first release. A change would give every podcast a new book.
- An assigned number never changes. A podcast that is not in the directory yet can change its book once, when it gets its number.
- A live podcast without a feed address uses its registration on the server as ID.
