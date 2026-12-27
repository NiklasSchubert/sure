#!/usr/bin/env node
// Builds the brand logos of the server and the app from brands.json:
//   npm pack simple-icons@16.41.0 && tar -xzf simple-icons-16.41.0.tgz
//   node script/brand_logos/generate.mjs package
import { mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const SIMPLE_ICONS_VERSION = "16.41.0";
const FREE_LICENSES = ["CC0-1.0", "MIT", "Apache-2.0", "CC-BY-4.0", "CC-BY-3.0"];
const MIN_CONTRAST = 3;

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(HERE, "../..");
const SVG_DIR = resolve(ROOT, "app/assets/images/brand_logos");
const SERVER_INDEX = resolve(ROOT, "config/brand_logos.json");
const APP_PACK = resolve(ROOT, "mobile/assets/brand_logos.json");
const NOTICE = resolve(HERE, "NOTICE.md");

const packageDir = resolve(process.argv[2] ?? "package");
const readJson = (path) => JSON.parse(readFileSync(path, "utf8"));

const { version } = readJson(resolve(packageDir, "package.json"));
if (version !== SIMPLE_ICONS_VERSION) {
  throw new Error(`Expected simple-icons ${SIMPLE_ICONS_VERSION}, got ${version}`);
}

// The same rule as BrandLogo.normalize and the app's normalizeBrandName
const normalize = (name) =>
  name
    .normalize("NFKC")
    .toLowerCase()
    .replace(/[^\p{L}\p{N}&+]/gu, "");

const luminance = (hex) => {
  const [red, green, blue] = [0, 2, 4]
    .map((start) => Number.parseInt(hex.slice(start, start + 2), 16) / 255)
    .map((part) => (part <= 0.04045 ? part / 12.92 : ((part + 0.055) / 1.055) ** 2.4));
  return 0.2126 * red + 0.7152 * green + 0.0722 * blue;
};
const contrastWithWhite = (hex) => 1.05 / (luminance(hex) + 0.05);

const icons = new Map(
  readJson(resolve(packageDir, "data/simple-icons.json")).map((icon) => [icon.slug, icon]),
);

const buildLogo = (slug) => {
  const icon = icons.get(slug);
  if (!icon) throw new Error(`simple-icons has no ${slug}`);
  if (icon.license && !FREE_LICENSES.includes(icon.license.type)) {
    throw new Error(`The license of ${slug} does not allow this: ${icon.license.type}`);
  }

  const svg = readFileSync(resolve(packageDir, `icons/${slug}.svg`), "utf8");
  return {
    background: `#${icon.hex}`,
    foreground: contrastWithWhite(icon.hex) >= MIN_CONTRAST ? "#FFFFFF" : "#111111",
    path: svg.match(/<path d="([^"]+)"/)[1],
  };
};

const toSvg = ({ background, foreground, path }) =>
  `<svg xmlns="http://www.w3.org/2000/svg" viewBox="-10 -10 44 44"><path fill="${background}" d="M-10-10h44v44h-44z"/><path fill="${foreground}" d="${path}"/></svg>\n`;

const addKey = (index, key, slug) => {
  const taken = index[key];
  if (taken && taken !== slug) throw new Error(`${key} stands for ${taken} and ${slug}`);
  index[key] = slug;
};

const brands = readJson(resolve(HERE, "brands.json"));
const logos = {};
const domains = {};
const names = {};
for (const [slug, brand] of Object.entries(brands)) {
  logos[slug] = buildLogo(slug);

  // Banks often write the domain where the name belongs
  const titles = brand.without_title ? [] : [icons.get(slug).title];
  const spellings = [...titles, ...(brand.names ?? []), ...brand.domains];
  for (const domain of brand.domains) addKey(domains, domain, slug);
  for (const name of spellings) addKey(names, normalize(name), slug);
}

rmSync(SVG_DIR, { recursive: true, force: true });
mkdirSync(SVG_DIR, { recursive: true });
for (const [slug, logo] of Object.entries(logos)) {
  writeFileSync(resolve(SVG_DIR, `${slug}.svg`), toSvg(logo));
}
writeFileSync(SERVER_INDEX, `${JSON.stringify({ domains, names }, null, 1)}\n`);
writeFileSync(APP_PACK, `${JSON.stringify({ domains, names, logos })}\n`);

const attributions = Object.keys(brands)
  .map((slug) => icons.get(slug))
  .filter((icon) => icon.license && icon.license.type !== "CC0-1.0")
  .map((icon) => `- ${icon.title}: ${icon.license.type}, ${icon.source}`);
writeFileSync(
  NOTICE,
  `# Brand logos

The icons in \`app/assets/images/brand_logos/\` and \`mobile/assets/brand_logos.json\` come from
[Simple Icons](https://simpleicons.org) ${SIMPLE_ICONS_VERSION}, released under
[CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/), drawn on the color of the brand.

The names and logos are trademarks of their owners. They are used only to recognize a merchant, and
do not mean that its owner endorses this project.
${attributions.length > 0 ? `\nIcons with a license of their own:\n\n${attributions.join("\n")}\n` : ""}`,
);

console.log(`${Object.keys(logos).length} logos`);
