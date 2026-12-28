# Experience goals

The flight experience a licence, rating or certificate asks for, one file each, read by
`lib/domain/experience/`. Unlike the rules in `assets/rules/`, nothing here expires: a goal adds
up and stays met.

The parser rejects any key it does not know. Add a new file to
`lib/ui/progress/goal_asset_paths.dart`, which also sets the order on screen.

## A goal

| Key | Meaning |
|---|---|
| `id`, `jurisdiction`, `title`, `citation`, `effective_from` | As in a currency rule. `effective_from` is when the wording checked here took effect. |
| `subtitle` | Which route to the licence this is, where there are several. |
| `held_when` | Any of `level`, `rating` (a kind) and `designator`. The pilot already has it, so the goal is not offered. |
| `requirements` | See below. |
| `check_yourself` | What the regulation also asks and the app cannot see. Always shown. |

## A requirement

Exactly one of these says what is asked:

| Key | Asks for |
|---|---|
| `hours` | Time matching everything in `time`. |
| `takeoffs`, `landings` | A number of them, narrowed by `night` and `full_stop`. |
| `flight` | One flight that meets every listed condition at once. |
| `either` | Any one of the listed requirements. |

`time` lists projection quantities that must all apply to the same time:
`time: [night, dual]` is dual instruction at night. An item can also be

- `soleOccupant`, the raw fact, for an authority whose projection has no solo quantity
- `{any_of: [pic, copilot]}`, whose items can be any of these too
- `{quantity: pic, except: [spic, picus]}`, leaving out flights that have any of the others
- `{outside: ifr}`, the rest of the flight

Two quantities that each cover only part of a flight may or may not overlap. Only the overlap that
is certain counts: 1:00 of night and 1:30 of instruments in a 2:00 flight share at least 0:30.

The rest is optional:

| Key | Meaning |
|---|---|
| `aircraft` | `category`, `engines` (`single` or `multi`), `requires` (qualifications recorded on the aircraft), `or_engine` (engine types that do instead). |
| `in_one` | All in one class or type: the one with the most. Everything in `of_which` is then about that same one. |
| `credits` | Time in other aircraft that counts up to a limit. |
| `simulator` | Device time that counts up to a limit. A list gives alternatives, and the best one is used. |
| `starting` | The starting-totals figure that adds to this. Without it, time carried over from a paper logbook cannot count here, and the app says so. |
| `within_months` | Only flights this recent, counted back from today. |
| `only_if` | Shown, but not needed for the goal unless this is true. |
| `unless_level` | Not asked of a pilot who holds one of these. |
| `of_which` | Requirements inside this one. |
| `note` | A line shown under it. |
