# Docs index

Start here. This folder documents the sitescope course project (DHBW TIF24A, *Entwicklung mobiler Apps*, team: Leonard Aichele, David Westhauser), submitted on 2026-12-20. The root [README](../README.md) is the submission overview in German; these files are the details, in English.

| File | What it holds |
|---|---|
| [REQUIREMENTS.md](REQUIREMENTS.md) | Everything we had to deliver: our agreed MUST/NICE list, the course's general MUST-HAVEs, process rules and the grading scheme |
| [STATUS.md](STATUS.md) | Requirement-by-requirement state at submission, known issues, test runs |
| [tickets/](tickets/) | One file per ticket with what was built and what was decided not to do, in `todo/` or `done/` |
| [ARCHITECTURE.md](ARCHITECTURE.md) | Code layout, data flow, spatial/coordinate contract, storage and sync |
| [CONVENTIONS.md](CONVENTIONS.md) | Code style, comments, naming, layering; formatter/linter commands; ticket rules |
| [BACKEND_SETUP.md](BACKEND_SETUP.md) | Supabase setup, migrations, seed data, test accounts |
| [DATABASE_API.md](DATABASE_API.md) | Database model, permission levels, storage paths and the Supabase API |
| [DEVICE_TESTING.md](DEVICE_TESTING.md) | Manual checklist for real iPhones (AR cannot be tested in the simulator) |
| [AI_USAGE.md](AI_USAGE.md) | AI tool use and reviewed or corrected examples |
| [decisions/](decisions/) | Architecture decision records (why, not how) |

## If work continues

1. Work from a ticket; when done, set `Status: done`, move it to `done/` and update the matching row in STATUS.md.
2. Never mark something done that wasn't run or tested.
3. The agreed MUST-HAVEs in REQUIREMENTS.md change only with the lecturer's agreement.
4. Replace outdated text instead of appending; git keeps the history. Dates are absolute (YYYY-MM-DD).
5. Everything is named **sitescope**: app, repository, source folders, Xcode project and scheme, package module `sitescopeCore`. The mockups still say SiteAR, the earlier working name.
