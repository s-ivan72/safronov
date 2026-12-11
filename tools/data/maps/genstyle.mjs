import { layers, namedFlavor } from "@protomaps/basemaps";
import fs from "fs";
const ls = layers("basemap", namedFlavor("light"), { lang: "ru" });
const style = {
  version: 8,
  name: "moj-navigator-offline",
  glyphs: "__GLYPHS_URL__/{fontstack}/{range}.pbf",
  sources: { basemap: { type: "vector", url: "pmtiles://__PMTILES_URL__",
    attribution: "© OpenStreetMap" } },
  layers: ls,
};
fs.writeFileSync("style_offline.json", JSON.stringify(style));
const fonts = new Set();
for (const l of ls) { const f = l.layout?.["text-font"]; if (f) fonts.add(JSON.stringify(f)); if (l.layout?.["icon-image"]) console.log("icon", l.id); }
console.log([...fonts]);
console.log(ls.length, "layers");
