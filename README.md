# FW Builder

Build firework shapes in the sky in front of you. Pick a shape, colour, shell type and timing, then launch it, keep it repeating, or line several designs up into a show.

A Lua script for the **b0rk3d** RDR2 Online mod menu. It shows up in the menu as **FW Builder**.

![FW Builder menu in b0rk3d](images/fireworks_builder_menu.png)

## Settings

shared by every launch. the whole session sees the fireworks.

- **Colour** - Rainbow, Random, or one of 13 solid colours.
- **Shell type** - Random mix, Burst, Long burst, Short burst, Points, Ribbon, Train firework, Race finish burst, Race finish sparks or Starting flare. every one comes from the game's own particle asset lists.
- **Distance** and **Height** - how far out and how high the shape goes off.
- **Launch trails** - a rising streak about a second before each burst.
- **Boom per shell** - a real firework explosion with every shell, with a boom size slider.
- **Test colour burst** - one shell to check the colour before you commit.

## Shapes

- **18 shapes** - Spread, Ring, Heart, Star, Diamond, Spiral, Flower, Infinity, Sunburst, Triangle, Square, Target, Smiley, Crescent, Butterfly, Wave, Horseshoe and Cross.
- **Timing** - Draw in, All at once, Sweep left to right, or Random pops.
- **Shape size**, **Shape points** and **Rotation** to tilt any shape.
- **Launch shape**, or tick **Repeat launch** to fire it again every 2-30 s.

shapes are drawn facing the way your camera looks.

## Design slots

save the current design to one of 3 slots, then launch it any time. **Print design to log** writes the current settings to the menu log so you can keep them somewhere else.

## Show

line designs up into a show. **Add current design to show**, set the gap between steps, then **Play show**. **Cancel shells still waiting to fire** clears anything queued that hasn't gone off yet.

how it fires: nothing goes off right away. each shell is queued with a fire time and set off as its time comes - the same scheduler Frontier Spectacle uses.

## networking

every shell is a networked particle effect and the optional booms are networked explosions, so the whole session sees and hears the show.

## install

1. drop `fireworks_builder.lua` into b0rk3d's `scripts` folder.
2. load it from the LUA Loader tab. it shows up as **FW Builder**.

works with b0rk3d 2.8 and V3.

## saving

on b0rk3d builds with the storage library, the 3 design slots and the show are kept in `scripts/config/fireworks_builder_saves.json`, so they come back every time the script loads. a saved design with a missing or out-of-range value gets the default for that value, so a hand-edited file can't break anything.

on an older build without storage the slots and the show only last until the script is unloaded or reloaded.

## credit

MIT licensed. if you use or build on this, please credit **GrymRpr / b0rk3d**.

- b0rk3d: https://github.com/GrymRpr/b0rk3d-V2
- YouTube: https://www.youtube.com/@Grym-b0rk3d
