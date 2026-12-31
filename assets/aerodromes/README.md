# Aerodrome dataset

`airports.csv` — [OurAirports](https://ourairports.com/data/)' `airports.csv`, downloaded on 2026-12-31
from its [daily copy on GitHub](https://github.com/davidmegginson/ourairports-data).

**Licence:** OurAirports data is public domain
([ourairports.com/data](https://ourairports.com/data/)). No attribution is legally required; this
file records provenance anyway so the source is traceable if the data ever needs re-verifying or
re-downloading.

**Filter (#106):** the app looks aerodromes up by ICAO or IATA code only, so every row with neither is
dropped, along with any row whose position can't be read. That leaves 23,110 of 86,638. A closed
aerodrome that still has a code is kept, because old flights may name it. OurAirports'
`countries.csv` and `regions.csv` were bundled too and never read, so they are gone.

**ICAO codes:** OurAirports leaves `icao_code` empty for thousands of small airfields, such as Sabadell
(LELL) and Lesce (LJBL), and has the code in `gps_code` or `ident`. A code of four letters there is
used too. Without it the app couldn't place those airfields on the map, or use them to work out night,
cross-country and distance.

**Codes that OurAirports has dropped** since the last update are kept, because old flights may name them.

**Format:** one CSV, one row per aerodrome, with only the columns the app reads:

```
icao_code, iata_code, name, latitude_deg, longitude_deg, elevation_ft, iso_country
```

The rule itself is `parseOurAirportsCsv` in `lib/domain/model/aerodrome_directory.dart`, which reads
the full download and this cut of it alike.

**To update it:** download `airports.csv` somewhere outside the repository, then run this and change
the date above:

```
dart run tool/slim_aerodromes.dart <downloaded.csv> assets/aerodromes/airports.csv
```

The full download stays out of git.
