# Site submissions: operating notes

The site takes signed submissions at `POST /api/submit` and, while its live switch is on, queues them for the batch
job (`tools/site_batch.sh`), which talks to `POST /api/queue`. The code (lib/submitcore.ts) limits each GitHub handle:
60 submissions an hour, 5,000 files a day, 8 MB per submission. It does not limit an IP address: a per-IP counter in the
Worker would cost a KV or D1 write per request, which is what it is meant to prevent. That limit is a Cloudflare rule.

## Per-IP rate limiting (a Cloudflare rule)

In the Cloudflare dashboard: the lefttosolve.com zone, Security, WAF, Rate limiting rules, Create rule.

- **Name:** site submissions per IP
- **If incoming requests match** (expression editor):
  `(http.request.uri.path eq "/api/submit" and http.request.method eq "POST") or (http.request.uri.path eq "/api/queue")`
- **With the same characteristics:** IP
- **When rate exceeds:** 20 requests per 10 seconds
- **Then take action:** Block, for 10 seconds (longer where the plan allows: 10 minutes is a good value)

Why these numbers: a contributor's client sends one submission per batch, minutes apart; the batch job makes a few calls
per claim (claim, renew per phase, report, credit) from one GitHub Actions runner. Twenty requests in ten seconds is far
above both and far below what it takes to make the site hash and store gigabytes. The Free plan allows one rate limiting
rule, with a 10-second period and a 10-second block; paid plans allow longer periods, longer blocks and more rules (then
split it: `/api/submit` at 10 per minute, `/api/queue` at 60 per minute).

What the code does without the rule, so a burst stays cheap: the signature is checked before any file is hashed (a
request not signed by a key on the handle's GitHub account hashes nothing); an unknown handle costs one GitHub read per
isolate a day (or ten minutes, for a key added since) and never a KV write; `POST /api/queue` reads at most 512 KB before
it checks the batch job's token; the public counts on `GET /api/queue` are computed at most once a minute per isolate,
one scan at a time (a burst of requests on a cold isolate waits for one scan).

## Receipt numbers after a database restore

Receipt numbers are assigned by the Worker (the last number plus one, each receipt naming the hash of the one before),
not by SQLite: `AUTOINCREMENT` would not apply, and a D1 Time Travel restore rolls back its counter too. So a restore
to an earlier state would hand the numbers issued since out again, to other files or to another author of the same
file, while the old receipts are already public (`/api/receipts`, `/r/<seq>`, mirrors) and some may be on main under
`Receipt:` lines.

Guards, all outside the database:

- `SUBMIT_CLOSED` (a Worker variable, `1`): no receipt at all, shadow or live, and the batch job claims nothing. The
  door refuses before it looks up a key, reads a file or stores anything (`503 receipts_closed`).
- `SUBMIT_CHECKPOINT` (a Worker variable, `<seq>:<entryHash>`): no receipt unless the log holds that very receipt, its
  number and its hash (`503 receipt_log_behind` while the log ends before it, `503 receipt_log_diverged` when another
  receipt has its number), and the batch job claims nothing. A checkpoint that holds means the next number is past every
  one issued before the restore, on the same chain. It can stay installed afterwards: should the log ever fall behind
  it again, the door closes by itself.
  Either variable with anything else in it (a typo) closes the door. `GET /api/submit` shows how the deployed Worker
  reads both (`receipts`: `open`, `closed`, `checkpoint` with `state`: `holds`, `behind` or `diverged`).
- The batch job (`tools/site_batch.sh`) believes a landing on main only for the very receipt it claims: each landing
  commit's `Receipt:` line carries the receipt's entry hash, which binds its number, time, author, file and chain. A
  claimed receipt whose number landed on main under another entry hash (or, on a line without one, for another path,
  bytes or author) stops the job (exit 5, nothing landed, nothing reported, nothing credited).

A precondition, before the site goes live: an independent backup of the files' contents. The receipt log and its
mirrors, and the published submissions (`/api/submissions/<id>`: manifest and signature), name each file by its hashes
but do not hold it, so a file received and not yet on main cannot be rebuilt from them. Keep the contents outside D1 and
outside its Time Travel window: for instance a daily `wrangler d1 export oma-submissions --remote --table sub_blobs`
(and `sub_submissions`, `sub_nonces`) kept off Cloudflare. A blob is checked against its receipt's `sha256` and
`gitBlob` before it is put back.

The restore, in this order (nothing is restored while receipts are being issued):

1. **Close issuance.** Deploy with `SUBMIT_CLOSED=1`. Check `GET /api/submit`: `receipts.open` is false and `closed`
   true; a submission (shadow or live) answers `503 receipts_closed`. Wait until the batch job holds no claim (its
   current run ends, or its lease lapses: an hour at most), so nothing lands while the log is rewritten.
2. **Record the checkpoint**: the last receipt issued, now frozen. If the database can still be read, its head
   (`GET /api/receipts`, the last line); in any case the highest of that, of a mirror of `/api/receipts` and of the
   `Receipt:` lines on main, and its entry hash (the SHA-256 of its receipt line). If it can still be read, export the
   database as it is now (`wrangler d1 export`): it holds the contents received since the last backup.
3. **Install and verify the checkpoint, before restoring.** Deploy with `SUBMIT_CHECKPOINT=<seq>:<entryHash>` and
   `SUBMIT_CLOSED=1` still set. Check `GET /api/submit`: `checkpoint` shows that number and that hash, and (while the old
   database is still in place) `state: holds`, which proves the hash was copied right.
4. **Restore** (D1 Time Travel). `GET /api/submit` now shows `state: behind`.
5. **Rebuild what the restore rolled back**, for every receipt after the restored head up to the checkpoint, in order:
   - `sub_receipts`, from the mirror: each line is canonical, its hash is its entry hash, and the chain must check from
     the restored head to the checkpoint's hash (`verifyChain` in lib/submitcore.ts);
   - `sub_submissions`, from the published submissions (manifest, signature, handle, time; the receipt lines name each
     submission and its signature's digest);
   - `sub_nonces`, the `(handle, nonce)` of each of those manifests, else a replayed manifest would be receipted again;
   - `sub_blobs`, from the payload backup or the export of step 2, each content checked against its receipt's hashes;
   - `sub_queue`, for live receipts: landed (with the commit) when a landing on main carries the receipt's entry hash,
     rejected (with the reason) when its published state says so, else queued; and their credit state (`owed` for
     landed ones: the batch job's sweep sends the credit again);
   - `sub_taken`, the active claims: one row `(sha256, path, seq, handle)` per live receipt queued, claimed or landed,
     the earliest receipt of those bytes at that path (rejected ones claim nothing).
   A live receipt whose content is in no backup cannot be checked or landed: mark it rejected ("its content was lost
   in a database restore: send it again") with no claim; its author's client still has the file and sends it again,
   under a new number.
6. **Verify, then reopen.** `GET /api/submit` shows `state: holds` (the log holds the checkpoint receipt again, number
   and hash). Then remove `SUBMIT_CLOSED` and deploy; keep `SUBMIT_CHECKPOINT`.
