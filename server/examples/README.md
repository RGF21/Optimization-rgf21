# Example content packs

The real **Premium pack** (`premium/`) and **free pack** (`free/`) are private: they are the product and
are served only by the API (`/api/premium/pack`, `/api/free/pack`), encrypted per request and
watermarked with the buyer's Discord id. They are **not** in this repository.

These two folders are small, valid stand-ins with the same file layout, so that:

- the validators (`src/pack.js` → `validatePack`, `src/free-pack.js` → `validateFreePack`) can be read
  against a concrete example, and
- the test suite runs on a fresh clone (`npm test`). Tests that check the size or exact content of the
  real packs are skipped automatically when the private packs are not present.

To run the server with them locally: `PREMIUM_PACK_DIR=./examples/premium FREE_PACK_DIR=./examples/free`.
