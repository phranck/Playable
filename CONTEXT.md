# Playable

Playable is a podcast app for live broadcasts and episodes. This glossary fixes the words used in code, issues and documentation. The decisions behind them are in `Documents/adr`, the design in `Documents/Mac-Oberflaeche.html`.

## Shelf

**Shelf**: The row of books between the two rails. It holds at most 20 podcasts that count right now.
_Avoid_: grid, library, list

**Book**: The visible form of one podcast, consisting of a spine and a front.
_Avoid_: tile, card, item

**Binding**: One of 42 basic designs of a book.
_Avoid_: theme, template, skin

**Spine**: The narrow side facing the room whilst a book stands in the shelf. The fixed areas on the left (Today, All Podcasts, Browse) are spines too.

**Front**: The side with cover, title and buttons that faces the room once a book was pulled out.
_Avoid_: detail view, cover (which is the artwork of the podcast)

**Fold**: The strip of 34 points on the left of a front, where the cover board bends.

**Pinned**: Kept in the shelf by the listener, whatever the podcast is doing.
_Avoid_: favorite (which means subscribed)

**Guest**: A book that stands in the shelf only whilst it is open.

## Podcasts

**Podcast**: What a listener subscribes to. It can have several registrations.

**Registration**: One entry of a podcast on the Podlive server, called `Channel` there.

**On air**: Live, in the preshow, in a break or in the postshow.

**Permanent ID**: The `podcast:guid`, or the UUID derived from the feed address. A book is computed from it.
