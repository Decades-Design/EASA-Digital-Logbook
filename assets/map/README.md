# World map

`world.bin` is the map behind the aerodromes on the Aerodromes screen: land, lakes and country
borders, at three levels of detail. It is part of the app so that the map works offline and asks no
map company for anything.

**Source:** [Natural Earth](https://www.naturalearthdata.com/) 1:10m, from
[nvkelso/natural-earth-vector](https://github.com/nvkelso/natural-earth-vector) at commit
`ca96624a56bd078437bca8184e78163e5039ad19`, downloaded on 2026-12-31.

**Licence:** public domain, no attribution required.

**Borders** are the ones Natural Earth draws, which show who controls a place rather than who claims
it. Disputed borders look like any other.

**Format:** see `lib/domain/aerodromes/world_map.dart`, which reads it.

**To rebuild it:** download `ne_10m_land.geojson`, `ne_10m_lakes.geojson` and
`ne_10m_admin_0_boundary_lines_land.geojson` from that repository's `geojson` folder to somewhere
outside this one, then run this and change the commit and date above:

```
dart run tool/build_world_map.dart <land> <lakes> <borders> assets/map/world.bin
```
