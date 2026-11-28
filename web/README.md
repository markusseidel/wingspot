# Website: wingspotted.app

Plain HTML and CSS, served by GitHub Pages. No build step, no scripts, no cookies, no external requests.
The plan is in [docs/WEBSITE-PLAN.md](../docs/WEBSITE-PLAN.md).

| Page | English | German |
|---|---|---|
| Home | `index.html` (`/`) | `de/index.html` (`/de/`) |
| Privacy policy | `privacy.html` (`/privacy`) | `de/privacy.html` |
| Terms of use | `terms.html` (`/terms`) | `de/terms.html` |
| Imprint | `imprint.html` (`/imprint`) | `de/imprint.html` |
| Support | `support.html` (`/support`) | `de/support.html` |
| Delete account | `delete-account.html` (`/delete-account`) | `de/delete-account.html` |
| Not found | `404.html` (both languages) | |

GitHub Pages serves `/privacy` straight from `privacy.html`, without a redirect.

## Editing

- Every page has the same header and footer. A change there goes into all twelve pages.
- Change the English and the German page together.
- Gaps only the owner can fill are marked `[[OWNER: …]]` and shown highlighted. The site is never published while one is left.
- Never name or describe hidden badges on the site.
- Check before a pull request:
  ```bash
  python3 .github/scripts/check_site.py web
  ```
- Look at it locally:
  ```bash
  python3 -m http.server 8000 --directory web
  ```

## Going live (owner, once)

1. Fill in every `[[OWNER: …]]` (name, address, dates, the data processing agreements, liability), and have the legal pages read once.
2. GitHub, repository Settings → Pages: **Source: GitHub Actions**.
3. GitHub, your account Settings → Pages: **Add a domain** `wingspotted.app`, and set the TXT record GitHub shows
   (`_github-pages-challenge-…`) at STRATO. This stops anyone else from using the domain on GitHub Pages.
4. Repository Settings → Pages: **Custom domain** `wingspotted.app`.
5. STRATO, DNS of `wingspotted.app` (take the values from GitHub's page "Managing a custom domain for your GitHub Pages site"):
   - A records: `185.199.108.153`, `185.199.109.153`, `185.199.110.153`, `185.199.111.153`
   - AAAA records: `2606:50c0:8000::153`, `2606:50c0:8001::153`, `2606:50c0:8002::153`, `2606:50c0:8003::153`
   - `www`: CNAME `markusseidel.github.io`
   - Leave MX, the SPF TXT record, `send`, `resend._domainkey`, `_dmarc` and the STRATO DKIM records as they are.
6. Repository Settings → Secrets and variables → Actions → Variables: **`SITE_LIVE` = `true`**.
7. Actions → Website → **Run workflow** (or merge any change under `web/`).
8. Once GitHub shows the certificate: Settings → Pages → **Enforce HTTPS**.

`.app` works only over HTTPS. Between switching the A records and GitHub issuing the certificate (minutes, sometimes
an hour) the site can't be opened. That's harmless while the apps don't link to it yet.

Check afterwards:
```bash
curl -sI https://wingspotted.app/privacy
```
It should answer `200`, and so should `/terms`, `/imprint`, `/support` and `/delete-account`.

## Later

- `/.well-known/apple-app-site-association` and `assetlinks.json` for Universal Links and App Links
  (docs/WEBSITE-PLAN.md section 5). Check then that the Pages upload includes the dot folder.
- The page behind shared links (`/invite/…` and the other patterns).
- The apps switch their links to `wingspotted.app` and turn on `LegalLinks.pagesAreLive` (iOS and Android together).
