# Aerodrome dataset

`airports.csv` — downloaded from [OurAirports](https://ourairports.com/data/airports.csv) on
2026-08-08.

**Licence:** OurAirports data is public domain
([ourairports.com/data](https://ourairports.com/data/)). No attribution is legally required; this
file records provenance anyway so the source is traceable if the data ever needs re-verifying or
re-downloading.

**Filter (#106):** the app looks aerodromes up by ICAO or IATA code only, so every row with neither is
dropped, along with any row whose position can't be read. That leaves 11,681 of 85,836. A closed
aerodrome that still has a code is kept, because old flights may name it. OurAirports'
`countries.csv` and `regions.csv` were bundled too and never read, so they are gone.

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
