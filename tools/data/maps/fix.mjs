import fs from "fs";
const s = JSON.parse(fs.readFileSync("style_offline.json"));
s.layers = s.layers.filter(l => !["roads_oneway","roads_shields","pois"].includes(l.id));
for (const l of s.layers) {
  if (l.layout) {
    for (const k of Object.keys(l.layout)) if (k.startsWith("icon-")) delete l.layout[k];
    const f = l.layout["text-font"];
    if (f && f[0] === "case") l.layout["text-font"] = ["Noto Sans Medium"];
  }
}
fs.writeFileSync("style_offline.json", JSON.stringify(s, null, 1));
console.log(s.layers.length, JSON.stringify(s).length);
