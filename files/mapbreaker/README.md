# Procedural Damage
Real, walk-through destruction for any Source map in Garry's Mod. Weapons are under **Weapons > Procedural Damage**, settings under **Utilities > Procedural Damage**.
Console: `mb_repair_all` mends the map, `mb_hurt_npcs 1` lets the tools and explosives hurt NPCs, ragdolls and turrets.

## What the DLL does
With the DLL most of the work is done by it: solid walls, what is drawn behind holes, and what the holes look like (worked out
on background threads). The addon keeps the weapons, menus, sounds, effects and the rules of cutting. Without the DLL the addon
does everything itself, slower. `mb_dll_look 0` gives the look of holes back to the addon, to compare.

The DLL also changes the light baked into the map: sun, lamps and the glow of the sky come in through holes, shadows of things
that are gone disappear, and what gets lit throws some light back into the room. It appears a moment after the hole. Repairing the map puts the
old light back exactly. Limits: only in games you host, and furniture that is part of the map keeps its own old light. `mb_dll_light 0` switches it off;
the addon then paints an imitation instead (`mb_spill`). `mb_dll_lightinfo` in the console tells how it is doing.

`garrysmod/data/mapbreaker_dll_client.txt` and `mapbreaker_dll_server.txt` say how the DLL is doing.

## Other addons

Bombs, vehicles and weapons of other addons break the map by themselves: GBombs/HBombs, SW Bombs, LVS, LFS, simfphys, WAC, Glide, ArcCW, ARC9, TFA, M9K, CW2, and anything that uses `util.BlastDamage`, `env_explosion` or `FireBullets`. Crowbars, axes and hammers of other packs work as well.
`mb_explosions 0`, `mb_impacts 0` and `mb_bullets 0` switch off bombs, crashes and guns. Addon makers find the functions and hooks at the top of `lua/mapbreaker/sv_compat.lua`.
