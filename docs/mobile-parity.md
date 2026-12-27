# Web and app parity

What the web app can do, and whether the API and the Flutter app in `mobile/` can do it too. Taken from `config/routes.rb`, the controllers and views, `app/controllers/api/v1` and `mobile/lib`.

**Keeping it current**

- Whoever merges a feature package updates its rows right after the merge, checked against the code: *API*, *App*, *Source*, and *Upstream candidate* where it applies. Feature branches leave this file alone, because neighbouring rows would conflict; their authors name the changed rows in their report.
- Only the user changes *Reviewed by user*, after reading the code. Agents leave it at "no".
- After a rebase onto a new upstream release, compare `config/routes.rb` and `app/controllers/api/v1` with the previous release and add or correct rows.

**Columns**

- *API*: yes, partly or no, for what the web feature needs.
- *App*: native, web view, left out, or open (not there yet).
- *Package*: the package that will build or extend it. Empty means done or not planned; see the last section.
- *Source*: where the app's implementation comes from. "–" under *Reviewed by user* means the fork built nothing there.
- *Upstream candidate*: "maybe" when the fork's version is generic enough to offer.

## Sign-in and account

| Feature | API | App | Package | Source | Reviewed by user | Upstream candidate |
|---|---|---|---|---|---|---|
| Sign in with password and one-time code | yes | native | | upstream | – | |
| Sign in with SSO, link or create an account | yes | native, sign-in page in the browser | | upstream | – | |
| Sign in with a passkey | no | left out, SSO opens the browser | | | – | |
| Sign up | yes | open, the link leads to the demo server's web page | | | – | |
| Reset password, confirm email address | no | open | | | – | |
| Introduction for new users (onboarding) | no | open | | | – | |
| Reset account data | yes | native, also with sample data | P56 | upstream, fork | no | maybe |
| Delete own user | yes | native | | upstream | – | |

## Dashboard

| Feature | API | App | Package | Source | Reviewed by user | Upstream candidate |
|---|---|---|---|---|---|---|
| Net worth and accounts by type (balance sheet) | yes | native | | upstream | – | |
| Net worth over time | partly, balances per account only | open | P19, P20 | | – | |
| Cash flow by category | yes | native, as its own screen | | upstream | – | |
| Money flow (Sankey) and spending trend | partly, cash flow totals | open | | | – | |
| Investment summary | partly, holdings only | open | P21 | | – | |
| Insights on the dashboard | yes | native, the top three | P12 | fork | no | maybe |
| What can still be spent per day | partly, amounts and dates only | native, as Android home screen widgets | | fork | no | maybe |
| Choose the period, hide and reorder sections | no | open | | | – | |

## Accounts

| Feature | API | App | Package | Source | Reviewed by user | Upstream candidate |
|---|---|---|---|---|---|---|
| List with balances | yes | native | | upstream | – | |
| Detail with recent balances and top holdings | yes | native | | upstream | – | |
| Transactions of one account | yes | native | | fork | no | maybe |
| Create, edit, delete, reorder | yes | native, linking to a bank in the browser | P60 | fork | no | maybe |
| Share with household members | yes | native | P60 | fork | no | maybe |
| Property value and address, vehicle, loan and card details | yes | native, without automatic property valuation and Sharesight | P60 | fork | no | maybe |
| Disable, exclude from reports, set as default | yes | native | P60 | fork | no | maybe |
| Confirm all transactions up to a balance (reconcile all) | yes | native | P60 | fork | no | maybe |
| Unlink from its provider | yes | native | P60 | fork | no | maybe |
| Update the balance (valuations) | yes | native | P10 | fork | no | maybe |
| Sync bank data | yes | native, on opening the app and pulling down | | fork | no | maybe |
| Statement vault: list and upload | yes | native | P13 | fork | no | maybe |
| Statement vault: link, unlink, reject, delete | yes | native | P13 | fork | no | maybe |
| Statement vault: edit details, download, check the balance | yes | native, opening and saving the file on Android only | P59 | fork | no | maybe |

## Transactions

| Feature | API | App | Package | Source | Reviewed by user | Upstream candidate |
|---|---|---|---|---|---|---|
| List by month | yes | native | | fork | no | maybe |
| Search and filters | yes | native, on the device | | fork | no | maybe |
| Create income or expense | yes | native, as a form or step by step | P27 | upstream, fork | no | maybe |
| Edit name, notes, category, merchant, tags | yes | native | | upstream | – | |
| Edit date, amount and type | yes | native | P27 | fork | no | maybe |
| Clear category or merchant | yes | native | | fork | no | maybe |
| Delete | yes | native | | fork | no | maybe |
| Bulk delete, set category, set tags | partly, one request per transaction | native | | fork | no | maybe |
| Bulk edit of date, merchant, notes and more | partly, date, merchant and notes | native for date, merchant and notes | P58 | fork | no | maybe |
| Split | yes | native | | upstream | – | |
| Pending badge | yes | native | | fork | no | maybe |
| Quick categorise | yes | native | P8 | fork | no | maybe |
| Merge or dismiss pending duplicates | yes | native | P9 | fork | no | maybe |
| Attachments | no | open | P23 | | – | |
| Convert to a trade | no, the web counts the cash twice in manual accounts | open | | | – | |
| Mark as recurring | yes | native | | fork | no | maybe |
| Exclude, mark as one-time | yes | native | P29 | fork | no | maybe |
| Set the investment activity | yes | native | P58 | fork | no | maybe |
| Reconcile status | no | open | | | – | |
| Lift the protection from sync (unlock) | yes | native | P58 | fork | no | maybe |
| Duplicate | yes, by creating a copy | native | P58 | fork | no | maybe |
| Name suggestions while typing | no | open | | | – | |

## Transfers

| Feature | API | App | Package | Source | Reviewed by user | Upstream candidate |
|---|---|---|---|---|---|---|
| Match a transaction, dismiss the "Transfer?" hint | yes | native | | fork | no | maybe |
| Confirm or reject one automatic match | yes | native | | fork | no | maybe |
| Review automatic matches as a list, switch matching off | yes | native | P58 | fork | no | maybe |
| Create | yes | native | P11 | fork | no | maybe |
| Edit notes, category and tags, or remove a transfer | yes | native | P11 | fork | no | maybe |
| Mark a transfer as recurring | yes | native | P58 | fork | no | maybe |

## Bills and recurring transactions

| Feature | API | App | Package | Source | Reviewed by user | Upstream candidate |
|---|---|---|---|---|---|---|
| List of recurring transactions with what is due | yes | native | | fork | no | maybe |
| Pause, resume, delete | yes | native | | fork | no | maybe |
| Upcoming occurrences; mark paid, skip, snooze, reopen, change amount | yes | native | P1 | fork | no | maybe |
| Create and edit with a schedule | yes | native | P2 | fork | no | maybe |
| Confirm or dismiss suggestions | yes | native | P3 | fork | no | maybe |
| Match payments, confirm or reject a match | yes | native | P3 | fork | no | maybe |
| Calendar, paycheck plan and history | no | open | | | – | |
| Detect patterns, clean up, switch the feature off | yes | native | P58 | fork | no | maybe |
| AI review and smart fill | no | open | | | – | |
| Calendar feed link | no | open | | | – | |

## Budgets and goals

| Feature | API | App | Package | Source | Reviewed by user | Upstream candidate |
|---|---|---|---|---|---|---|
| Monthly budget with its categories and their transactions | yes | native | | upstream | – | |
| Edit totals and category amounts | yes | native | | fork | no | maybe |
| Move money between categories, copy last month | yes | native | P7 | fork | no | maybe |
| Create a budget for a month | partly, by copying an earlier month | partly, by copying an earlier month | | fork | no | |
| Carry over what is left, per category (rollover) | yes | native | P28 | fork | no | maybe |
| Budget sharing, personal and household budgets | yes | native | P55 | fork | no | maybe |
| Goals: list, detail, create, edit, pause, complete, archive | no | open | P15 | | – | |
| Goals: pledges, spending from a goal | no | open | P16 | | – | |

## Categories, tags, merchants, rules

| Feature | API | App | Package | Source | Reviewed by user | Upstream candidate |
|---|---|---|---|---|---|---|
| Categories: create | yes | native | P4 | fork | no | maybe |
| Categories: edit, delete with replacement, merge | yes | native | P4 | fork | no | maybe |
| Categories: add defaults, lock, delete all | yes | native | P58 | fork | no | maybe |
| Tags: create, edit, delete, delete all | yes | native | P6, P58 | fork | no | maybe |
| Merchants: edit, delete, merge, logos | yes | native, logos also offline, upload on Android only | P5, P54 | fork | no | maybe |
| Merchants: create one by hand | yes | native | P5 | fork | no | maybe |
| Merchants: keep merged ones merged, own rules, undo | yes | native | P52 | fork | no | maybe |
| Merchants: recognize known brands, ask which are the same | yes | native | P53 | fork | no | maybe |
| Merchants: improve with AI | yes | native | P58 | fork | no | maybe |
| Rules: list, switch on and off, reorder, run with preview | yes | native, with a search instead of the other filters | P57 | fork | no | maybe |
| Rules: create and edit | yes | native, without creating a category on the way | P57 | fork | no | maybe |
| Rules: delete, groups, reset the AI cache | yes | native | P57 | fork | no | maybe |

## Investments

| Feature | API | App | Package | Source | Reviewed by user | Upstream candidate |
|---|---|---|---|---|---|---|
| Portfolio | partly, holdings and prices | open | P21 | | – | |
| Holdings: cost basis and lots | partly, read only | open | P21 | | – | |
| Holdings: change the security, fetch prices, delete | no | open | | | – | |
| Trades: create, edit, delete | yes | native, without choosing the lot of a sale (P21) | P10 | fork | no | maybe |

## Reports, insights, assistant

| Feature | API | App | Package | Source | Reviewed by user | Upstream candidate |
|---|---|---|---|---|---|---|
| Reports: net worth, trends, investments, breakdown, biggest expenses | partly, balance sheet and cash flow | open | P19, P20 | | – | |
| Spending compared with normal | yes | native, without all time and custom ranges | P12 | fork | no | maybe |
| Reports: print, CSV export, Google Sheets | no | open | | | – | |
| Insights: list and acknowledge | yes, preview users only | native | P12 | fork | no | maybe |
| Insights: refresh, undo acknowledge | yes, preview users only | native | P12 | fork | no | maybe |
| Assistant: chats, rename, delete | yes | native | | upstream | – | |
| Assistant: retry a failed answer | yes | open | | | – | |

## Import and export

| Feature | API | App | Package | Source | Reviewed by user | Upstream candidate |
|---|---|---|---|---|---|---|
| Family export: create, list, download | yes | native, Android only | P13 | fork | no | maybe |
| Family export: cancel, delete | yes | native | P13 | fork | no | maybe |
| CSV import, naming the columns and formats | yes, except Monarch | native, Monarch in the browser | P13, P59 | fork | no | maybe |
| Import steps after the upload: map values, clean up rows, use a template, revert | yes | native | P59 | fork | no | maybe |
| Import Quicken (QIF), a full Sure export or a PDF | no | open, a link opens the browser | | | – | |

## Settings

| Feature | API | App | Package | Source | Reviewed by user | Upstream candidate |
|---|---|---|---|---|---|---|
| Theme | no, the app keeps its own | native, with a choice of accent color | | upstream, fork | no | maybe |
| Hide amounts | no, the app keeps its own | native | | upstream | – | |
| Switch AI on | yes | native | | upstream | – | |
| Language, currencies, time zone, date format, month start | yes, the base currency read only | native | P55 | fork | no | maybe |
| Preview features, dashboard and transaction display | yes, except the account groups the web always expands | native, most of it changes the web only | P55 | fork | no | maybe |
| Profile, household name, picture | yes | native, picture upload on Android only | P55 | fork | no | maybe |
| Members, invitations and invite codes | yes | native | P56, P61 | fork | no | maybe |
| Password, two-factor sign-in, SSO identities | yes | native, needs the app's own sign-in | P56 | fork | no | maybe |
| Passkeys | no | left out, a link opens the browser | P56 | fork | no | |
| Push notifications on Android | no, the API registers iOS devices only | left out | P26 | | – | |
| Browser push notifications | no | left out, browsers only | | | – | |
| Subscription and payment (hosted version) | no | left out, a link opens the browser | P61 | fork | no | |
| Guides, what's new, feedback | no | left out, links open the browser | P61 | fork | no | |

## Connections and administration

| Feature | API | App | Package | Source | Reviewed by user | Upstream candidate |
|---|---|---|---|---|---|---|
| Connect a bank, broker, exchange or wallet; map its accounts | partly, connection status only | open, a link opens the browser | P24 | fork | no | |
| Renew bank consent (Enable Banking) | no | open, a link opens the browser | P25 | fork | no | |
| Sync one connection now, its schedule, cancel a sync | yes | native | P61 | fork | no | maybe |
| API keys and MCP access | no | left out, links open the browser | P61 | fork | no | |
| AI prompts, classifier, AI usage | yes, except the tuning of the classifier | native, the tuning in the browser | P61 | fork | no | maybe |
| Self-hosting settings | yes | native, needs the app's own sign-in | P61 | fork | no | maybe |
| Users, SSO providers, system health | no | left out, links open the browser | P61 | fork | no | |
| Background jobs and debug log | no | left out, links open the browser | P61 | fork | no | |
| Impersonation for support | no | open | | | – | |

## Not planned yet

No package covers these. Some fit an existing package, named in brackets.

- **Sign-in:** sign-up screen, password reset, email confirmation, onboarding
- **Dashboard:** money flow, spending trend, period choice, hiding and reordering sections
- **Accounts:** automatic property valuation, Sharesight settings
- **Transactions:** bulk edit of the name; reconcile status; name suggestions
- **Bills:** calendar, paycheck plan, history; AI review and smart fill; calendar feed
- **Budgets:** create an empty budget for a month
- **Rules:** filters of the list, create a category inside a rule
- **Investments:** change a holding's security, fetch prices, delete a holding (P21)
- **Reports and insights:** print, CSV export, Google Sheets
- **Import:** Monarch, Quicken (QIF), a full Sure export or a PDF
- **Assistant:** retry a failed answer
- **Settings:** the account groups the web always expands
- **Other:** impersonation
