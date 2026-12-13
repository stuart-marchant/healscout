# HealScout

Experimental World of Warcraft: **WoW Forever** addon (Interface 16001) for healers who downrank.

A floating bar shows every rank of your single-target heals. Each button always casts the same rank on
your target (or on you, with no friendly target). HealScout highlights the cheapest rank that covers
the target's missing health:

- **Green glow**: the best direct heal overall: the cheapest rank whose heal covers the deficit, or the
  biggest one you can afford if none does.
- **Gold glow**: the best rank of each spell (heals over time like Renew only get this one).

WoW doesn't let addons change what a button casts during combat, so HealScout can only *point* at a
rank. You still click it.

Supported spells: Priest (Lesser Heal, Heal, Greater Heal, Flash Heal, Renew). Druid, Shaman and Paladin
heals are listed too, but untested.

## Usage

| Command | |
|---|---|
| `/healscout` | show / hide the bar |
| `/healscout edit` | click ranks to hide or show them on the bar |
| `/healscout config` | options (also: right-click the bar's top line) |
| `/healscout probe` | record what the client reports, for bug reports |
| `/healscout reset` | reset position and hidden ranks |

Drag the bar by its top line (out of combat). Hover a button for its estimated heal, mana cost,
healing per mana and downranking penalty.

## How heal amounts are estimated

- Base heal: parsed from the spell's tooltip ("for 295 to 341" -> 318 average).
- Plus your +healing x the Classic coefficient (cast time / 3.5; heals over time: duration / 15)
  x Forever's downranking falloff: full bonus for 17 levels after the rank is learned, then -5% per
  level (community-measured, beta). Turn this off in options if the tooltips already include +healing.
- Heals already incoming on the target are subtracted from its missing health (option).

## Known unknowns (v0.1)

- Whether Forever hides unit health from addons in combat ("secret values" from the Midnight engine).
  If it does, the bar says *health hidden in combat* and no rank is highlighted.
- Whether every rank is found: HealScout reads the spellbook and also checks Classic spell IDs.
- Whether `/cast Heal(Rank 2)` casts the right rank. There's a "Cast by spell ID" option to try instead.

## Reporting

Play a session (enter combat at least once, ideally healing a group), run `/healscout probe`, `/reload`,
and send `WTF/Account/<account>/SavedVariables/HealScout.lua`.

## License

MIT
