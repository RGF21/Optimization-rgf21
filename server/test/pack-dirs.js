// Where the tests find the content packs. The real packs (./premium, ./free) are private and not in the
// public repository; without them the tests use the small examples in ./examples and skip the checks
// that only make sense for the real content (tweak counts, specific tweak ids).
import fs from 'node:fs';
import path from 'node:path';

export const PRIVATE_PACKS = fs.existsSync(path.resolve('premium', 'tweaks.json')) && fs.existsSync(path.resolve('free', 'engine.ps1'));
export const PREMIUM_DIR = path.resolve(process.env.PREMIUM_PACK_DIR || (PRIVATE_PACKS ? 'premium' : 'examples/premium'));
export const FREE_DIR = path.resolve(process.env.FREE_PACK_DIR || (PRIVATE_PACKS ? 'free' : 'examples/free'));
export const PRIVATE_ONLY = PRIVATE_PACKS ? false : 'needs the private content packs (not in the public repo)';
