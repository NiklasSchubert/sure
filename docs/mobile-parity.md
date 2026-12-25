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
| Reset account data | yes, without the sample data variant | native | | upstream | – | |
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
| Create, edit, delete, reorder | no | open | P22 | | – | |
| Share with household members | no | open | P22 | | – | |
| Property value and address, vehicle, loan and card details | no | open | P22 | | – | |
| Disable, exclude from reports, set as default | no, status and exclusion can be read | open | | | – | |
| Confirm all transactions up to a balance (reconcile all) | no | open | | | – | |
| Unlink from its provider | no | open | | | – | |
| Update the balance (valuations) | yes | native | P10 | fork | no | maybe |
| Sync bank data | yes | native, on opening the app and pulling down | | fork | no | maybe |
| Statement vault: list and upload | yes | native | P13 | fork | no | maybe |
| Statement vault: link, unlink, reject, delete | yes | native | P13 | fork | no | maybe |
| Statement vault: edit details, download, check the balance | no | open | | | – | |

## Transactions

| Feature | API | App | Package | Source | Reviewed by user | Upstream candidate |
|---|---|---|---|---|---|---|
| List by month | yes | native | | fork | no | maybe |
| Search and filters | yes | native, on the device | | fork | no | maybe |
| Create income or expense | yes | native, as a form or step by step | P27 | upstream, fork | no | maybe |
| Edit name, notes, category, merchant, tags | yes | native | | upstream | – | |
| Edit date, amount and type | yes | native | P27 | fork | no | maybe |
| Edit date, amount and type | yes | open | | | – | |
| Clear category or merchant | yes | native | | fork | no | maybe |
| Delete | yes | native | | fork | no | maybe |
| Bulk delete, set category, set tags | partly, one request per transaction | native | | fork | no | maybe |
| Bulk edit of date, merchant, notes and more | partly, one request per transaction | open | | | – | |
| Split | yes | native | | upstream | – | |
| Pending badge | yes | native | | fork | no | maybe |
| Quick categorise | yes | native | P8 | fork | no | maybe |
| Merge or dismiss pending duplicates | yes | native | P9 | fork | no | maybe |
| Attachments | no | open | P23 | | – | |
| Convert to a trade | no, the web counts the cash twice in manual accounts | open | | | – | |
| Mark as recurring | yes | native | | fork | no | maybe |
| Exclude, mark as one-time | yes | native | P29 | fork | no | maybe |
| Set the investment activity | no | open | | | – | |
| Reconcile status | no | open | | | – | |
| Lift the protection from sync (unlock) | no | open | | | – | |
| Duplicate | yes, by creating a copy | open | | | – | |
| Name suggestions while typing | no | open | | | – | |

## Transfers

| Feature | API | App | Package | Source | Reviewed by user | Upstream candidate |
|---|---|---|---|---|---|---|
| Match a transaction, dismiss the "Transfer?" hint | yes | native | | fork | no | maybe |
| Confirm or reject one automatic match | yes | native | | fork | no | maybe |
| Review automatic matches as a list, switch matching off | partly, one at a time, no setting | open | | | – | |
| Create | yes | native | P11 | fork | no | maybe |
| Edit notes, category and tags, or remove a transfer | yes | native | P11 | fork | no | maybe |
| Mark a transfer as recurring | no | open | | | – | |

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
| Detect patterns, clean up, switch the feature off | no | open | | | – | |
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
| Budget sharing, personal and household budgets | no, shared budgets can be read | open | | | – | |
| Goals: list, detail, create, edit, pause, complete, archive | no | open | P15 | | – | |
| Goals: pledges, spending from a goal | no | open | P16 | | – | |

## Categories, tags, merchants, rules

| Feature | API | App | Package | Source | Reviewed by user | Upstream candidate |
|---|---|---|---|---|---|---|
| Categories: create | yes | native | P4 | fork | no | maybe |
| Categories: edit, delete with replacement, merge | yes | native | P4 | fork | no | maybe |
| Categories: add defaults, lock, delete all | no | open | | | – | |
| Tags: create, edit, delete | yes | native | P6 | fork | no | maybe |
| Merchants: edit, delete, merge, logos | yes | native | P5 | fork | no | maybe |
| Merchants: create one by hand | yes | native | P5 | fork | no | maybe |
| Merchants: improve with AI | no | open | | | – | |
| Rules: list, switch on and off, reorder, run with preview | partly, read only | open | P17 | | – | |
| Rules: create and edit | no | open | P18 | | – | |
| Rules: delete, groups, reset the AI cache | no | open | | | – | |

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
| CSV import, naming the columns and formats | yes, except Monarch | native for files that need no choices, otherwise open | P13 | fork | no | maybe |
| Import steps after the upload: map values, clean up rows, use a template, revert | no | open | P24 | | – | |

## Settings

| Feature | API | App | Package | Source | Reviewed by user | Upstream candidate |
|---|---|---|---|---|---|---|
| Theme | no, the app keeps its own | native, with a choice of accent color | | upstream, fork | no | maybe |
| Hide amounts | no, the app keeps its own | native | | upstream | – | |
| Switch AI on | yes | native | | upstream | – | |
| Language, currencies, time zone, date format, month start | partly, read only | open, the month start is used | | | – | |
| Preview features, dashboard and transaction display | no | open | | | – | |
| Profile, household name, picture | no | open | | | – | |
| Members, invitations and invite codes | no | open | P24 | | – | |
| Password, two-factor sign-in, SSO identities | no | open | | | – | |
| Passkeys | no | left out, set up in the browser | | | – | |
| Push notifications on Android | no, the API registers iOS devices only | left out | P26 | | – | |
| Browser push notifications | no | left out, browsers only | | | – | |
| Subscription and payment (hosted version) | no | open | | | – | |
| Guides, what's new, feedback | no | open | | | – | |

## Connections and administration

| Feature | API | App | Package | Source | Reviewed by user | Upstream candidate |
|---|---|---|---|---|---|---|
| Connect a bank, broker, exchange or wallet; map its accounts | partly, connection status only | open | P24 | | – | |
| Renew bank consent (Enable Banking) | no | open | P25 | | – | |
| Sync schedule per connection, cancel a sync | no, syncs can be read | open | P24 | | – | |
| API keys and MCP access | no | open | P24 | | – | |
| AI prompts, classifier, AI usage | no | open | P24 | | – | |
| Self-hosting settings | no | open | P24 | | – | |
| Users, SSO providers, system health | no | open | P24 | | – | |
| Background jobs and debug log | no | open | P24 | | – | |
| Impersonation for support | no | open | | | – | |

## Not planned yet

No package covers these. Some fit an existing package, named in brackets.

- **Sign-in:** sign-up screen, password reset, email confirmation, onboarding
- **Dashboard:** money flow, spending trend, period choice, hiding and reordering sections
- **Accounts:** disable, exclude from reports, set as default (P22), reconcile all, unlink from the provider (P24)
- **Transactions:** bulk edit of the other fields; investment activity; reconcile status; unlock; duplicate; name suggestions
- **Transfers:** list and setting for automatic matches; mark a transfer as recurring
- **Bills:** calendar, paycheck plan, history; detection, clean-up and the setting; AI review and smart fill; calendar feed
- **Budgets:** create an empty budget for a month, sharing, personal and household budgets
- **Categories:** add defaults, lock, delete all
- **Merchants:** improve with AI
- **Rules:** delete (P17), groups, reset the AI cache
- **Investments:** change a holding's security, fetch prices, delete a holding (P21)
- **Reports and insights:** print, CSV export, Google Sheets
- **Assistant:** retry a failed answer
- **Settings:** language, currencies and formats, preview features, display options, profile, password, two-factor sign-in, SSO identities (all could open through P24)
- **Other:** subscription and payment, guides, what's new, feedback, impersonation
