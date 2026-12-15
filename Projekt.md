<!-- Projekt.md - Frappe CRM + ERPNext - START -->
# Docker Stack: Frappe CRM + ERPNext (WSC Standard Stack)

Selbst gehostete Frappe-Bench auf Version 16 (`frappe`/`erpnext` Branch `version-16`, `crm`
Branch `main`), als Grundlage für die eigenen Apps `LeadScraper-Google` und
`ecommerce_integrations` sowie die deutsche ERPNext-Lokalisierung von ALYF
(`erpnext_germany`, `eu_einvoice`, `erpnext_pdf-on-submit`).

## Services
- **configurator**: Einmalig beim Start, schreibt DB-/Redis-Konfiguration in `common_site_config.json`
- **backend**: Frappe App-Server (Gunicorn/Werkzeug)
- **frontend**: Nginx (Assets + Reverse-Proxy zu backend/websocket), lauscht auf Port 8080
- **websocket**: Socket.IO (Echtzeit-Updates)
- **queue-short** / **queue-long**: RQ-Worker für Background-Jobs (`queue-long` läuft später
  auch den LeadScraper-Scraping-Job)
- **scheduler**: Frappes Cron-Äquivalent (`bench schedule`), führt später auch die
  `scheduler_events` des LeadScraper-Plugins aus
- **migrator**: `bench --site all migrate` bei jedem Start (No-Op solange keine Site existiert)
- **db**: MariaDB 11.8
- **redis-cache** / **redis-queue**: getrennte Redis-Instanzen, beide passwortgeschützt
- **backup-helper**: idle Alpine, Ziel für den Ofelia-Datei-Backup des `sites`-Volumes

## Image
`frappe/frappe` und `frappe/erpnext` werden bewusst auf dem fest versionierten Branch
`version-16` gehalten (nicht `develop`) — reproduzierbar und kompatibel zu den eigenen Apps, die
ebenfalls auf v16 laufen. Dafür gibt es kein vorgebautes Docker-Hub-Image (Frappe veröffentlicht
nur versionierte Branches als `layered`-Basis) → eigener `custom`-Image-Build via `build.sh`
(Remote-Git-Build-Context auf `frappe/frappe_docker`, kein Vendoring in dieses Repo nötig).
Details und Build-Dauer siehe `README.md`.

## Integrationen (zentrale Stacks, nur live via `docker-compose.prod.yml`)
- **Traefik**: Routing/TLS via `traefik_proxy_network`
- **Autoheal**: `autoheal=true` auf `frontend`/`db`/`redis-cache`/`redis-queue` (mit Healthcheck)
- **Ofelia**: Datei-Backup (`backup-helper`, sichert das `sites`-Volume)
- **shyim/docker-backup**: DB-Backup (Label auf `db`)

Lokal (Default über `docker-compose.override.yml`): kein Traefik, direkter Port
`HTTP_PUBLISH_PORT` (Default `8080`).

## Getroffene Entscheidungen
| Punkt | Entscheidung |
|---|---|
| Frappe-Branch | `version-16` (fest versioniert statt `develop` — reproduzierbar, passend zu den eigenen Apps; kein vorgebautes Image → `custom`-Image-Build, ~20–40 Min. Erstbuild) |
| Apps (Kern) | `erpnext` Branch `version-16`, `crm` Branch `main` (crm hat keine `version-*`-Branches, `main` deklariert `frappe>=15.0.0,<17.0.0` → kompatibel zu v16) |
| CRM + ERPNext | Ein Stack/eine Bench (Standard-Frappe-Architektur, kein Kompromiss) |
| Apps (eigene) | `LeadScraper-Google` (Branch `main`, eigenes Repo ohne Versions-Branches) und `ecommerce_integrations` (Branch `shopware6-dach`, eigener aktiver Entwicklungs-Branch, kein offizieller Versions-Tag nötig) |
| Apps (Lokalisierung DE) | `erpnext_germany`, `eu_einvoice`, `erpnext_pdf-on-submit` (alle Branch `version-16`) — siehe Abschnitt „Deutsche Lokalisierung (ALYF)" |
| `erpnext_druckformate` NICHT in `apps.json` | Ist keine installierbare Frappe-App (kein `hooks.py`, Python-Package-Name `erpnext-druckformate-migrator` mit Bindestrichen — bricht `bench`s App-Import). Es ist ein einmalig auszuführendes CLI-Tool (`frappe-pf-init`), das DIN-5008-Druckformate in eine bestehende App scaffoldet. In `apps.json` verursachte es einen Crash-Loop von `configurator`/`migrator` (`ModuleNotFoundError: No module named 'erpnext-druckformate-migrator'`), lokal verifiziert am 2026-08-23. |
| MariaDB | `11.8` (von Frappe für aktuelle Version getestet, bewusste Abweichung von `projekt-sw6`s `11.4`) |
| Redis | Passwortgeschützt (Ergänzung ggü. Frappe-Standard, konsistent zu WSC-Muster) |
| Lokal vs. Live | Gleiche Basis-Compose-Datei, Unterschied nur über zusätzliches Override |
| `.env` | Getrackt (wie `projekt-sw6`), lokal Platzhalter, live vor Deploy mit echten Werten befüllen |
| Custom Apps (App-Code) | Immer über `apps.json` + Image-Rebuild — nicht über ein persistentes Volume. `apps/` ist bewusst kein Docker-Volume (nur `sites/`+`logs/`), damit das Image weiterhin der reproduzierbare Deploy-Artefakt bleibt. Für schnelle lokale Entwicklung ohne Rebuild: optionales `docker-compose.dev-apps.yml` (Bind-Mount des lokalen App-Checkouts, siehe README.md Abschnitt 7) |
| BuildKit-Secret-Caching | `apps.json` fließt nicht in den Layer-Cache-Key ein → `build.sh` erzwingt bei jedem Lauf einen frischen `CACHE_BUST`, sonst würde eine reine `apps.json`-Änderung (z. B. neue App) beim Rebuild stillschweigend ignoriert |

## Bezug zum LeadScraper-Plugin
`Frappe-Projekte/LeadScraper-Google` ist als App in `apps.json` eingetragen (Branch `main`) und
damit fest im Image verankert — kein separater Container, kein REST-Client, direkter Zugriff auf
Frappes ORM. Scraping-Läufe über `bench leadscraper-run` (siehe LeadScraper-Google/README.md),
Hintergrundausführung über `queue-long`, wiederkehrende Läufe optional über `scheduler`.

**Was wo liegt (App-Code vs. Daten):**
- App-**Code** (Python, DocType-Definitionen, Fixtures) → `apps.json` + Image (dieser Stack),
  Quelle der Wahrheit ist das `LeadScraper-Google`-Git-Repo, nicht dieser Stack.
- App-**Daten** (angelegte Leads, `Lead Scraper Settings`-Werte inkl. verschlüsseltem API-Key,
  Custom-Field-Inhalte) → ausschließlich im `sites`-Volume dieses Stacks, unabhängig vom
  App-Code-Deployment-Weg (Image-Build oder Dev-Bind-Mount).

## Bezug zu ecommerce_integrations
`Frappe-Projekte/ecommerce_integrations` (Fork von `frappe/ecommerce_integrations`) ist als App
in `apps.json` eingetragen, Branch `shopware6-dach` — der eigene, aktiv weiterentwickelte
Feature-Branch für die Shopware-6-DACH-Integration, nicht der Upstream-Branch. Gleiche
Trennung App-Code (`apps.json` + Image) vs. App-Daten (`sites`-Volume) wie beim LeadScraper.

## Deutsche Lokalisierung (ALYF)
Drei installierte Apps von ALYF GmbH ergänzen ERPNext um die deutsche
Rechnungsstellungs-Pflicht (E-Rechnung ab 2025) und deutsche Geschäftsprozesse:

| App | Branch | Rolle |
|---|---|---|
| `erpnext_germany` | `version-16` | Fachliche Basis: DATEV-Reports, USt-ID-Prüfung, Registerdaten, dt. Krankenkassen |
| `eu_einvoice` | `version-16` | Pflicht-E-Rechnung: erzeugt/importiert XRechnung & ZUGFeRD (PDF+XML) |
| `erpnext_pdf-on-submit` | `version-16` | Automatisierung: erzeugt/hängt beim Submit automatisch das PDF an |

Reihenfolge der fachlichen Abhängigkeit: `erpnext_germany` (Fachlogik) → `eu_einvoice`
(E-Rechnungsformat) → `erpnext_pdf-on-submit` (automatisiert den letzten Schritt).

**`erpnext_druckformate` bewusst NICHT installiert:** Trotz gleichnamigem GitHub-Repo im
ALYF-Umfeld ist es keine vierte App in diesem Sinne, sondern ein einmalig lokal auszuführendes
CLI-Tool (`frappe-pf-init`, `pip install`bar aus dem Repo), das DIN-5008-Druckformat-Quellen in
eine *bestehende* Frappe-App hinein scaffoldet (z. B. in einen eigenen Custom-App-Ordner). Ein
Eintrag in `apps.json` bringt es zwar zum Klonen, aber sein Python-Package-Name
(`erpnext-druckformate-migrator`, mit Bindestrichen) lässt sich von Frappe nicht als App-Modul
importieren — jeder `bench`-Befehl (`configurator`, `migrator`, …) crasht dann mit
`ModuleNotFoundError: No module named 'erpnext-druckformate-migrator'`. Lokal am 2026-08-23
verifiziert. Bei Bedarf: `frappe-pf-init` separat (z. B. per `pip install` außerhalb der Bench
oder in einem Wegwerf-Container) gegen den Ziel-App-Ordner ausführen, nicht über `apps.json`.

## Doku
<https://github.com/frappe/frappe_docker>
<https://frappe.github.io/frappe_docker/>
<!-- Projekt.md - Frappe CRM + ERPNext - ENDE -->
