# A book follows from the permanent ID of its podcast

The same podcast has the same book on every shelf, so its look must not depend on a device, an account or the order of subscriptions. All measures and patterns are computed from the permanent ID (`podcast:guid`, otherwise the UUIDv5 the Podcasting 2.0 namespace derives from the feed address). Only the number of the binding, 1 to 42, can come from the directory, where a language model picked it once by subject. Without such a number the ID decides. The ID also decides whether the cover is printed over the whole front, and in which way. The colors follow from the cover and the ID: a light cover gives a light book, and one book in seven is light whatever its cover looks like.

## Consequences

- Number, order and values of the bindings are frozen with the first release. A change would give every podcast a new book.
- An assigned number never changes. A podcast that is not in the directory yet can change its book once, when it gets its number.
- A live podcast without a feed address uses its registration on the server as ID.
