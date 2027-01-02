# Procedural Damage

Break any map in Garry's Mod: blow holes in walls, dig tunnels, cut pieces out and watch damaged buildings come down.

This download has two parts:

- **The DLL** (two files) does the heavy work: solid walls, the look of the holes and the light that comes through them.
- **The addon** has the weapons, menus, sounds and effects. The DLL does nothing without it.

## You need

- Windows
- The normal version of Garry's Mod, which is 64-bit on Windows since December 2026. In Steam: right-click Garry's Mod > **Properties** > **Betas** must say **None**.

**Did you pick the x86-64 beta because this page used to say so? Switch back to None.** That beta is now for Linux and Mac, and the DLL doesn't fit it.

In the 32-bit game the addon still works, but without the DLL, so it is slower and looks simpler.

## Install (easy way)

1. Close Garry's Mod.
2. Download `ProceduralDamage.zip` from the **Releases** section of this page.
3. Right-click the zip > **Extract All**. Don't run it from inside the zip.
4. Double-click **Install.bat** in the extracted folder.
5. If it can't find your game, drag your `garrysmod` folder into the window and press Enter.
6. Start the game. The weapons are under **Weapons > Procedural Damage**.

Windows may warn you because the files aren't signed. Only continue if you downloaded them from this page.

## Install (by hand)

To find the game folder: Steam > right-click Garry's Mod > **Manage** > **Browse local files**, then open `garrysmod`.

1. Copy `files/mapbreaker` into `garrysmod/addons/`.
2. Copy both files from `files/bin` into `garrysmod/lua/bin/`. Make the `bin` folder if it isn't there.

**Subscribed on the Steam Workshop (Procedural Map Destruction)?** Then you already have the addon. Skip step 1 and don't run `Install.bat`, only do step 2.

It should look like this:

```
garrysmod/addons/mapbreaker/addon.json
garrysmod/lua/bin/gmsv_mapbreaker_win64.dll
garrysmod/lua/bin/gmcl_mapbreaker_win64.dll
```

## Is the DLL working?

Load a map, then open these files. They say how the DLL is doing:

- `garrysmod/data/mapbreaker_dll_server.txt`
- `garrysmod/data/mapbreaker_dll_client.txt`

If they aren't there, check that Betas says None and that both DLLs are in `garrysmod/lua/bin`.

## Good to know

- The DLL is for single player and games you host yourself.
- Settings are under **Utilities > Procedural Damage**.
- Want only explosions to break things? Press **Only explosions** on the Server page there. Bullets, props, hand tools and fire have their own switches too.
- Works with ACF (ACF-3, ACE and the old ACF): shells punch through walls and their explosions blow holes.
- Fire spreads and brings buildings down. `mb_fire_out` puts it all out.
- Nothing breaks? Type `mb_status` in the console: it says why.
- `mb_repair_all` in the console mends the whole map.
- Very big collapses can still cause a short hitch.

## Update or remove

- **Update:** close the game, download the new zip and run its **Install.bat**. It replaces the old version.
- **Remove:** close the game and run **Uninstall.bat**. Other addons are left alone.
