# Selling Premium - seller guide

Premium ($0.99, one-time) is unlocked by an **activation code**. The app checks the code with a built-in **public key** - no internet,
no account, no server of yours is needed. You create codes with a **private key** that only you hold.

## What you must do once

1. **Keep the private key safe.** It is the file `.secrets/license-key.json` created on the machine that built this version
   (it is git-ignored and is **never** in the repository). Copy it into a password manager. Anyone who has it can make unlimited codes;
   if you lose it you can still sell, but only by changing the key in the apps (new public key) and re-releasing - old codes then stop working.
   Back it up *before* you do anything else.
2. **Set up payment.** The apps do not process money. Pick any provider that can email a customer something after payment
   (for example a Gumroad / Lemon Squeezy / Ko-fi / Stripe Payment Link / PayPal button with a delivery message). Make a product
   "YouTube Downloader Premium", $0.99 (or your price), and put its public **https** link in
   [`mobile/server/web/store.json`](../mobile/server/web/store.json) (`"url"`), plus the `"price"` text. The apps then show a **Buy Premium** button.
   The apps re-read that file from GitHub (main branch) about once an hour while they are running, so you can change price/link later without a new release.
   Until `url` is set, the apps still show the activation box but no Buy button.
3. **Deliver codes.** After each sale give the buyer one code (email text, or the provider's "license key" feature - most let you upload a list).

## Making codes

```
python3 tools/license/make_code.py --key-file .secrets/license-key.json issue --count 100 --note "Gumroad batch 1" --out codes.txt
```

* One code per line, e.g. `YTDP-AEAVLN-4SYRT8-...`. Upload the list to your payment provider as license keys / stock, or paste one per sale.
* Every code is unique and logged in `issued-codes.csv` next to the key file (id, date, note).
* Check a code any time: `python3 tools/license/make_code.py --key-file .secrets/license-key.json verify "<code>"`.
* A code works on every edition (Windows, Mac, Android/iPhone web app) and on as many devices as the buyer likes - there is no device limit.

## First time: create your own key instead (optional)

`python3 tools/license/make_code.py --key-file .secrets/license-key.json init` makes a new key pair and prints the public key.
Put the public key in `licensing/public_key.txt`, `mobile/server/ytdl_server.py`, `mobile/server-go/license.go` and `YouTubeMP3.ps1`
(search for the old 64-hex-character key; `python3 tests/license_test.py` fails if they disagree) and rebuild with `sh build-release.sh`.
The key that ships in this version was generated when the feature was built; use it unless you want to be the only one who has ever seen the private half.

## Honest limits

* **Honor system.** The program is open source and runs on the buyer's computer, so a technical person can remove the check. That is true
  of every offline paywall; the price is low so that paying is easier than cracking.
* **No revoking.** A code cannot be switched off remotely (no server). A refunded or leaked code keeps working. If a code spreads widely, ship
  a new release that adds it to a block-list, or change the key.
* **Legal.** Selling a tool that downloads from YouTube can conflict with YouTube's Terms of Service and with copyright and consumer-protection
  rules where you or your buyers live; payment providers may refuse such products. The bundled ffmpeg is GPL software: keep
  [THIRD-PARTY-NOTICES.md](../THIRD-PARTY-NOTICES.md) with every download (the installer and Mac app already do). Consider asking a lawyer before selling.
* **Taxes / refunds / support** are yours to handle through your payment provider.
