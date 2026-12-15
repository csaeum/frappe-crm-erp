---
name: frappe-crm-erp-status
description: "Repo ist auf das neue Forgejo umgezogen, CI nach Standard; der Stack läuft lokal, keine offenen Aufgaben bekannt"
updated: 2026-12-15
---

## Aktueller Stand — 2026-12-15

**Aktives Issue:** keines
**Nächster Schritt:** Keiner geplant. Neue Apps werden über `apps.json` und einen Image-Rebuild (`build.sh`) aufgenommen.
**Blocker / Offene Fragen:** keine bekannt
**Stolperfallen:** Die Historie wurde am 2026-12-15 neu begonnen; frühere Commits und PRs gibt es nur im alten Repo. `volumes/` enthält die Daten des laufenden Stacks und liegt nicht im Git. Dort nichts löschen oder verschieben.

## Offene Themen

### Versionen der CI-Werkzeuge

Gitleaks, Trivy, Semgrep, die Semgrep-Constraints und das Job-Image sind in `.forgejo/` fest eingetragen (mit Prüfsummen).

**Warum:** Feste Versionen, mindestens zwei Wochen alt. Dependabot meldet diese Einträge nicht.
**Anwenden:** Von Hand aktualisieren, Prüfsummen mit anpassen.

## Streng beachten (prüft kein Test)

- `docker-compose.override.yml` und `docker-compose.prod.yml` nie zusammen laden (Port gegen Traefik).
- `PROXY_NETWORK` in `.env` bleibt leer und wird nur auf dem Server gesetzt.
- Ein Image-Rebuild dauert 20 bis 40 Minuten. `build.sh` erzwingt einen frischen `CACHE_BUST`, damit Änderungen an `apps.json` greifen.
- Keine Zugangsdaten in `.env` (nur Platzhalter), echte Werte nur live.
- Das Repo bleibt auf GitHub **privat**, solange es nicht ausdrücklich veröffentlicht wird.
