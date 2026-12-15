# Show the thumbnail first, fetch the neighbours ahead, and poll by ETag

Accepted 2026-12-15. Claude, for Felix: the request left the poll's form open, a cursor or an ETag.

Read through a port forward, each step in the studio waited for a whole original (263 KB on average), and an open project sent its whole library (132 KB for one) every 1.2 s with nothing changed.

## The opened picture

A version opened shows its thumbnail, laid out at its original's size, until its original arrives. The next and the previous are fetched ahead only once it is here. So nothing competes with the picture the owner asked for, and a fetch no longer needed is given up. Originals are asked for at high priority: behind the rail's thumbnails of a 159-shot project, the neighbours came 5 s after opening over 1 MB/s, ahead of them 1 s. An original that cannot be read still shows as broken, never as its thumbnail: 0011 refuses it, and the owner must see that.

## The poll

`/library`, `/owner` and `/flows` carry an ETag, the SHA-256 of the answer, and `no-cache`, so the browser asks each time with the tag it holds. An answer the browser already holds is a 304 with no body. The store's cursor was not used: a delivery's progress and a project's flows, read from its repository, change the page and move no cursor. The server still works out each answer, 6 to 9 ms for the largest.
