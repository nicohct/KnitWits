"""Builds Data.lua (the bundled recipe catalog) from a Knit Wits SavedVariables
file. Every recipe in it was read from the WoW Forever client by the addon.

    pip install lupa
    python tools/catalog.py path/to/WTF/.../SavedVariables/KnitWits.lua Data.lua
"""
import sys
import lupa.lua51 as L

NAMES = {129: "First Aid", 164: "Blacksmithing", 165: "Leatherworking", 171: "Alchemy",
         182: "Herbalism", 185: "Cooking", 186: "Mining", 197: "Tailoring", 202: "Engineering",
         333: "Enchanting", 356: "Fishing", 393: "Skinning"}


def main(src, dst):
    lua = L.LuaRuntime()
    lua.execute(open(src, encoding="utf-8").read())
    db = lua.globals().KnitWitsDB
    cats = {}
    for _, g in db.guilds.items():
        for _, rec in (g.catalog or {}).items():
            for sk, p in rec.profs.items():
                cats.setdefault(int(sk), {}).update(dict(p.recipes.items()))
    # Mining once received Blacksmithing's list: keep a recipe in one profession.
    if 186 in cats and 164 in cats:
        cats[186] = {r: i for r, i in cats[186].items() if r not in cats[164]}
    reag = db.reagents
    out = ["local _, ns = ...", "",
           "-- Every recipe of each profession with what it makes and its materials,",
           "-- read from the WoW Forever client by Knit Wits itself. Made by",
           "-- tools/catalog.py; recipes the guild finds in game are added on top.",
           '-- Format: [recipeID] = itemID; materials "item*qty+item*qty".', "",
           "ns.BaseCatalog = {"]
    mats = {}
    for sk in sorted(cats):
        out.append(f"    [{sk}] = {{ -- {NAMES.get(sk, sk)}")
        line = "       "
        for r, i in sorted(cats[sk].items()):
            e = f" [{r}]={i},"
            if len(line) + len(e) > 100:
                out.append(line)
                line = "       "
            line += e
            m = reag[r]
            if m is not None:
                parts = [f"{x.itemID}*{x.qty}" for x in m.values()]
                if parts:
                    mats[r] = "+".join(parts)
        out += [line, "    },"]
    out += ["}", "", "ns.BaseReagents = {"]
    line = "   "
    for r in sorted(mats):
        e = f' [{r}]="{mats[r]}",'
        if len(line) + len(e) > 100:
            out.append(line)
            line = "   "
        line += e
    out += [line, "}", ""]
    open(dst, "w").write("\n".join(out))
    print(sum(len(v) for v in cats.values()), "recipes,", len(mats), "with materials")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
