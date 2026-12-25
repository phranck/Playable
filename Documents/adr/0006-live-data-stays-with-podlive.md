# Live data stays with the Podlive server, everything new needs no server of ours

Who is on air, the account and the subscriptions of live podcasts come from the Podlive server, which is operated by somebody else and cannot be changed by us. Everything Playable adds, such as the directory, shared shelves and hearts, uses the public CloudKit database of Playable, and what belongs to one person uses their private one. There is no server of our own.

## Consequences

- We cannot depend on new fields or functions of the Podlive server.
- Without iCloud everything works, only without synchronization.
- A web page can read the public database without an account. Giving a heart in the browser needs the sign-in Apple offers.
