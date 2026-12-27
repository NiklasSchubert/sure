# Adding a feature to the app

For work in `mobile/lib/fork/`. Several features are built at the same time, so each keeps to its own files. The only shared lists are More and the settings.

## Files

| What | Where | Example |
|---|---|---|
| Screens, sheets, services, caches | `mobile/lib/fork/` | `recurring_screen.dart` |
| Texts | `mobile/lib/fork/strings/<feature>_strings.dart` | `recurring_strings.dart` |
| Tests | `mobile/test/fork/`, same file name plus `_test` | `recurring_screen_test.dart` |

Change files outside `fork/` only for a one-line hook into your own code. Screens own their state: no new providers in `main.dart`, no new columns in the local database. Leave [mobile-parity.md](mobile-parity.md) alone and name the rows you changed in your report; they are updated after the merge.

## Texts

Extend `FeatureStrings` in a file of your own. Every text needs English and German; leaving one out does not compile.

```dart
class TagStrings extends FeatureStrings {
  const TagStrings(super.locale);
  TagStrings.of(super.context) : super.of();

  String get title => text(en: 'Tags', de: 'Tags');
  String deleted(int count) => text(
        en: count == 1 ? '1 tag deleted' : '$count tags deleted',
        de: count == 1 ? '1 Tag gelöscht' : '$count Tags gelöscht',
      );
}
```

- In widgets: `TagStrings.of(context).title`. After an `await`, use an instance you got before it. In tests: `const TagStrings(Locale('de'))`.
- Services don't pick texts. They return an outcome or throw, and the widget words it, as `transaction_recurring_section.dart` does.
- Cancel, Save, Delete, Close and Try Again are in `AppLocalizations`. A few more shared words are in `FeatureStrings`.
- Take German terms from the web's `config/locales/**/de.yml`, and address the user with "du".
- Upstream's own texts are in `mobile/lib/l10n/app_de.arb`. `german_coverage_test.dart` lists what is missing there after an update from upstream; add it and run `flutter pub get`.
- Texts upstream wrote into its code are in `upstream_texts.dart`. Show them with `translated(context, text)`.

## More

Add one `_MoreEntry` to the list in `more_entries.dart`. When two features add one, the merge conflict is keeping both.

## Settings

Add one `_SettingsEntry` to the list in `settings_entries.dart` for a page with settings the server keeps. What only this phone knows stays in upstream's settings screen.

- `AccountSettingsStore.instance` has the signed-in user, the household and the choices of the web's forms. `canChange(field)` tells what this user may change: leave out the rest.
- A page mixes in `ServerScreen` and `AccountSettingsPage` and passes its sections to `buildPage`, as `display_settings_screen.dart` does. That covers loading, offline, an older server and saving one setting at a time.
- What is too sensitive to cache, like security or members, uses `ServerDetailsPage` instead: it loads the page each time it opens and after every change.
- Guests with the intro layout see only entries with `isInIntroLayout`, those the web links for them.
- What depends on a setting is brought up to date in `AccountSettingsPage.send`.
- What concerns the AI or the server goes into `server_pages_screen.dart`. `GET settings_pages` tells which pages this user may open, and those without a screen here open in the browser. Such a page mixes in `AdministrationPage`, which keeps nothing on the phone.
- The self-hosting settings need no change here: the server describes them in `app/models/instance_settings.rb`, with labels from its locale files. A setting added to the web's form goes there too, or `instance_settings_controller_test.rb` fails. A group of its own also needs a title in `GROUP_TITLES`.

## Pages

Give a page that scrolls the large header with `CollapsingPage` (`collapsing_page.dart`). It brings the back button, the sync status and pull to refresh.

```dart
CollapsingPage(
  title: strings.title,
  belowHeader: isBusy ? const LinearProgressIndicator() : null,
  onRefresh: canRefresh ? _refresh : null,
  slivers: [if (isLoading) const PageFill(child: CircularProgressIndicator()) else PageList(children: rows)],
)
```

- `PageList` takes the children of a `ListView`, `PageFill` centers a loading, empty or error view. Use `SliverList.builder` for a long list.
- `bottomBar` keeps a button in view below the content. A floating button is a `PageActionButton`, which shows only its icon when large text leaves no room for the label.
- To load more on scroll, put a `NotificationListener<ScrollNotification>` around the page.
- Pass `null` to `belowHeader` and `onRefresh` instead of building another page, so the scroll position stays.
- Leave out `SafeArea`, `aboveSystemBar` and `floatingButtonClearance`: the page keeps that room itself.
- Pages that swap their bar while selecting keep a normal `AppBar`. On a page with a list it has the color `secondaryContainer`, like the large header once it is collapsed.
- The page of a form is a `FormPage` (`form_page.dart`) with a normal `AppBar`, as a large header would take the room above the keyboard. It keeps Save in view and all fields mounted; a `PageList` would drop those scrolled far away, and `validate()` would skip them. Check the fields with `validateInView`, which scrolls to the first problem.
- What a sheet shows is a `SheetBody` (`sheet_body.dart`): large title, content, and an optional footer that stays in view, clear of the keyboard and the system bar.

The content comes from `list_page_parts.dart`, so that all lists look alike:

- `RowSection` puts rows such as `ListTile`s on one rounded surface that cuts their ink to its corners, with an optional title. It is a sliver, and `RowSection.builder` is for a long list. `SheetRows` is the same in a `SheetBody`, `RowGroup` as a box, and `ExpandableRows` opens on a tap.
- `PageMessage` stands in for content that is empty, `PageMessage.failed` for what could not be loaded, and `PageNotice` tells that the content is outdated or read-only, with `onRetry` to load it again.
- `AmountPlacement` goes around a row with an amount. It moves the amount below the name when large text leaves no room beside it.
- `RowIcon`, `TotalsCard`, `SectionTitle` and `ListSearchField` are the small parts around them.

## Motion

- The theme gives every page its transition on Android (`page_transition.dart`): it fades in while sliding up, and out faster. Never push a route with a transition of its own.
- Something that grows into a page with `OpenContainer` needs the solid color of the page behind it as `closedColor`. With transparency the list shows through while it closes.
- Without animations (`MediaQuery.disableAnimationsOf`) use `Duration.zero`, and an ordinary route instead of an `OpenContainer`, which loses its closed child then.

## Taps

Every tap shows ink in the shape one sees, on a target of at least 48 px. Each action has one obvious target, and nothing looks tappable that is not.

- Rows go into one of the row groups above or a `SureCard`. A `ListTile` or `InkWell` in a colored `Container` paints its ink behind that color: use a `Material` or `Ink` for the fill, and give the `InkWell` the `borderRadius` of the fill.
- Above something opaque, like a category tile, use `InkAbove` (`ink_above.dart`). Its `margin` makes the target of a small child large enough. Name the tap for screen readers with a `MergeSemantics` or a label around it.
- A box that opens a picker is a `RecurringTapField`, for a category a `CategoryField`, and one with a short list a `RecurringSelect`. A stock `DropdownButtonFormField` shows no ink.
- Test it with `expectInk` (`test/support/ink.dart`), which presses and compares the drawn pixels.

## API service

Build on `ForkApiClient` (`api/fork_api_client.dart`), as `recurring_service.dart` does. It adds the auth headers and the timeout, decodes JSON, and `getAllPages` follows the paging. A list as a query value repeats its key.

Everything that fails is a `ForkApiException`:

- `isNetworkError`: no answer, so show the offline state.
- `isUnauthorized`: show `signInAgain`.
- `errorCode`: tells answers with the same status apart.
- `message`: the server's own words, for example what is wrong with a field. Show it, with your own text as the fallback, and always your own text for a 5xx status. Writes are answered in the app's language as far as the server has a translation.

Reads always come in English, because the server formats amounts in the language it is asked in, and the app reads numbers from some of those texts. In the answer to a write, `ForkApiClient` replaces each `amount` that has an `amount_decimal` beside it by that number. Work with `*_cents` and `*_decimal`, never with another formatted amount, and send writes only through `ForkApiClient`. Messages the server has in English only are translated in `server_texts.dart`.

Take an optional `http.Client` in the constructor and test with `MockClient`: method, path and body of each request, and how failures come out. See `recurring_service_test.dart`.

## Cache

Keep the server's last answer as raw JSON, under a versioned key such as `fork.recurring.v1`. A cache that cannot be read or written logs a warning and never throws.

Nothing of a user may stay for the next one, so all of it belongs to the `Session` (`session.dart`), which deletes it on sign-out and on "Clear local data":

- On the phone: `Session.current.read` and `write`, never `SharedPreferences`. Take the session when the cache is created, as `recurring_cache.dart` does, so that a load still running after the sign-out stores nothing.
- Files: `merchant_logo_files.dart` is the only cache of files. `Session` deletes its folder, and what was still loading then is not stored.
- In memory: an `instance` getter with `Session.current.keep`, never a `static final` or a top-level variable. Implement `LocalData`.
- Between several requests: take `Session.current` at the start, and after each `await` stop when it `isOver`. Otherwise the next request goes on with the old token while someone else is signed in. `signed_out_loads_test.dart` has an example for each publisher.
- `session_test.dart` fails for a cache that does not take part. It searches the source for variables outside a class instance, `SharedPreferences` and the usual ways to write files, so it relies on the usual formatting and only looks into `lib/fork`. It cannot see what a plugin or the Android side keeps, or an object held on to by one of upstream's providers. Those need a line in `Session.end` and a test of their own.

- `recurring_cache.dart`: one screen loads and saves it.
- `category_cache.dart`: several screens share one instance.

## Take care of

- **Messages:** tell what went wrong with `showError` on the `ScaffoldMessengerState` (`snack_bars.dart`), everything else with a plain `SnackBar` without a color of its own. A message covers the save bar of a `FormPage`, so a form shows its errors in that bar.
- **Offline:** show the cached list with a hint and disable actions. See `recurring_screen.dart`.
- **Hide amounts:** pass every amount through `MoneyMasker.mask` with `PrivacyProvider.hidden`, also in totals and dialogs.
- **Amounts and dates:** format with `deviceLocale` (`device_locale.dart`), which follows the phone's region, unlike the texts.
- **Confirmation:** ask before deleting, merging or changing many things. See `_delete` in `recurring_screen.dart`.
- **Forms:** wrap them in `UnsavedEditsGuard` (`unsaved_edits_guard.dart`), and open a form in a sheet with `showFormSheet` (`form_sheet.dart`): the stock sheet closes unasked when it is swiped down.
- **States:** loading, empty, error and offline each need a view and a test.
- **After an `await`:** check `mounted` before using `context` or `setState`.
- **Pushed routes:** open screens with `BankSyncScope.route`, or the sync status in the title is missing. More entries do this already.
