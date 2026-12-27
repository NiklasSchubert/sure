# Account, Merchant and Security Logos

Sure supports custom account icons and integrates with the [Brandfetch Logo Link](https://brandfetch.com/developers/logo-api) service to provide logos for accounts, merchants and securities.
Logos are currently matched in the following ways:

- For accounts, icons are discovered using the institution domain, supplied by a bank sync provider or entered manually. In the account form under **Additional details → Icon**, you can pick an icon from the App Store, Google Play, RuStore or favicon services, upload your own image, or choose Brandfetch when configured. Plaid is not required; uploads and discovery from other services work without a Brandfetch Client ID. Uploaded or manually picked icons are preserved during automatic updates.
- For merchants, logos are matched via the merchant's website FQDN. The website comes from the bank sync provider (e.g. Plaid, Akahu) or from an AI provider that matches it to the merchant name. A logo the provider already supplies is kept
- For securities, logos are matched using the ticker symbol

> [!NOTE]
> Currently ticker symbol matching cannot specify the exchange and since US exchanges are prioritized, securities from other exchanges might not have the right logo.

## Which merchant logo is shown

The first one there is:

1. The logo a user uploaded, or one that the bank sync provider supplies.
2. The copy this server stored for the merchant's website. It comes from the website itself, DuckDuckGo, Google, or the App Store and Google Play, asked in this order.
3. A logo that ships with Sure. It is found by the website, or by the exact name when the merchant has no website.
4. The Brandfetch logo, when a Client ID is set. Its terms do not allow storing it, so it always comes from Brandfetch.
5. The first letter of the name.

### Stored copies

The server looks for a logo when a merchant gets a website, and every night for merchants without one. It asks again after 30 days, or after 3 days when it found nothing. Merchants take turns, one every 30 seconds, so after a large import it can take a few hours. The other side only learns the domain of the website. A copy is shared by all merchants with the same website, and deleted once no merchant has it.

This is on by default. Turn it off under `Self-Hosting`, or with `MERCHANT_LOGO_FETCH_ENABLED=false` for the web and worker services, which overrides the setting. Copies that are already stored stay.

Websites are only asked on their public addresses, so a merchant with a website inside your own network gets no stored copy.

### Logos that ship with Sure

`script/brand_logos/brands.json` lists them for the server and the mobile app. After changing it, run `script/brand_logos/generate.mjs` as described there. The origin and license are in `script/brand_logos/NOTICE.md`.

## Enabling Brandfetch Integration

A Brandfetch Client ID is required and to obtain a client ID, sign up for an account [here](https://brandfetch.com/developers/logo-api).

Once you enter the Client ID into the Sure settings under the `Self-Hosting` section, logos from Brandfetch integration will be enabled.
Alternatively, you can provide the client id using the `BRAND_FETCH_CLIENT_ID` environment variable to the web and worker services.

Merchants that already have a website but no logo, for example because they were matched before the Client ID was configured, get their logo on the next sync.

![CLIENT_ID screenshot](logos-clientid.png)
