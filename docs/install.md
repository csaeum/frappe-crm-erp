<!-- docs/install.md - Frappe CRM + ERPNext - START -->
# Installation & Deployment — Frappe CRM + ERPNext

Schritt-für-Schritt-Anleitung für lokale Inbetriebnahme und späteren Live-Einsatz. Ergänzt
`README.md` (Kurzreferenz) um die Details und Hintergründe für ein Produktiv-Deployment.

---

## 1. Voraussetzungen

- Docker Engine **v23+** mit BuildKit (Pflicht für `--secret` beim Image-Build)
- Docker Compose v2
- Für den **Live-Betrieb** zusätzlich:
  - Externes Docker-Netz `traefik_proxy_network` (zentraler Traefik-Stack)
  - Zentrale Stacks: `docker-autoheal-neustart`, `docker-ofelia-cronjobs`,
    `docker-docker-backup-backups`
  - Backup-Zielverzeichnis auf dem Host (Pfad in `BACKUP_PATH`)
- Für den **lokalen Test**: keine zusätzlichen Stacks nötig, direkter Port-Zugriff genügt

Prüfen:
```bash
docker --version
docker buildx version
```

---

## 2. Repo vorbereiten

```bash
cd ~/Entwicklungsumgebung/Forgejo/Docker-Stacks/frappe-crm-erp
mkdir -p volumes/{sites,db,redis-queue,backups}
```

> **Wichtig:** Diese Verzeichnisse müssen **vor** dem ersten `docker compose up` existieren —
> die `volumes:`-Einträge in `docker-compose.yml` sind Bind-Mounts (siehe Abschnitt 8,
> Datensicherheit), keine von Docker automatisch angelegten Pfade.

---

## 3. `.env` prüfen/anpassen

Lokal reichen die Platzhalter (`change-me-local`). **Für einen Live-Server vorher ändern:**

| Variable | Live-Wert |
|---|---|
| `DB_PASSWORD` | starkes Passwort, z. B. `openssl rand -hex 32` |
| `REDIS_PASSWORD` | starkes Passwort, z. B. `openssl rand -hex 32` |
| `PROXY_NETWORK` | Name des externen Traefik-Netzes, i. d. R. `traefik_proxy_network` |
| `HOSTRULE` | z. B. `` Host(`crm.example.com`) `` |
| `CRONJOB_USER` | User, unter dem Ofelia-Jobs laufen |
| `BACKUP_PATH` | Host-Pfad des zentralen Backup-Verzeichnisses |
| `BACKUP_SCHEDULE` | shyim-Cron, 5-Feld, z. B. `0 */6 * * *` |
| `BACKUP_RETENTION` | Aufbewahrungstage |

**Werte, die schon einmal in Git lagen (z. B. aus einem Testcommit), gelten als kompromittiert
und müssen vor dem Live-Einsatz rotiert werden.**

---

## 4. Image bauen

```bash
./build.sh
```

Baut `frappe-crm-erp:version-16` per **Remote-Git-Build-Context** aus dem offiziellen
`frappe/frappe_docker`-Repo (`images/custom/Containerfile`), mit `apps.json` als
BuildKit-Secret — kein Vendoring von `frappe_docker` in dieses Repo nötig. Aktuell in
`apps.json` eingetragen:

| App | Branch |
|---|---|
| `erpnext` | `version-16` |
| `crm` | `main` |
| `LeadScraper-Google` (eigen) | `main` |
| `ecommerce_integrations` (eigen) | `shopware6-dach` |
| `erpnext_germany` (ALYF) | `version-16` |
| `eu_einvoice` (ALYF) | `version-16` |
| `erpnext_pdf-on-submit` (ALYF) | `version-16` |

`frappe`/`erpnext` selbst laufen auf dem fest versionierten Branch `version-16` (Build-Arg
`FRAPPE_BRANCH` in `build.sh`) — bewusst statt `develop`, damit der Stack reproduzierbar bleibt
und zu den eigenen Apps passt, die ebenfalls auf v16 laufen. `crm` hat keine eigenen
`version-*`-Branches, `main` deklariert aber `frappe>=15.0.0,<17.0.0` und ist damit zu v16
kompatibel. Details zur Auswahl und zum Zusammenspiel der ALYF-Apps: siehe `Projekt.md`.

> **Bewusst nicht in `apps.json`: `erpnext_druckformate`.** Sieht wie eine vierte ALYF-App aus,
> ist aber keine installierbare Frappe-App (kein `hooks.py`), sondern ein einmalig auszuführendes
> CLI-Tool (`frappe-pf-init`), das DIN-5008-Druckformate in eine bestehende App scaffoldet. Als
> `apps.json`-Eintrag klont `bench init` es zwar anstandslos, aber sein Python-Package-Name
> (`erpnext-druckformate-migrator`, mit Bindestrichen) ist für Frappe nicht als Modul importierbar
> → `configurator`/`migrator`/jeder `bench`-Befehl crasht in einer Schleife mit
> `ModuleNotFoundError: No module named 'erpnext-druckformate-migrator'`. Lokal am 2026-08-23
> reproduziert und durch Entfernen aus `apps.json` behoben. Details: `Projekt.md`.

**Dauert ca. 20–40 Minuten**, da für `version-16` zwar ein vorgebautes Docker-Hub-Image
existiert (`layered`-Typ), dieser Stack aber bewusst den `custom`-Image-Typ nutzt (nötig, um
die eigenen Apps aus `apps.json` mit einzubauen) und daher komplett aus Source baut:
System-Pakete → `bench init` (klont Frappe, ERPNext, CRM und alle eigenen Apps frisch per Git)
→ Python-Dependencies → Frontend-Assets (Yarn/Vite, größter Zeitanteil, v. a. für die
Vue-basierte CRM-App). Details siehe `README.md`, Abschnitt 6.

> **Neue eigene App hinzufügen** (z. B. ein zweiter Custom-App neben LeadScraper-Google):
> Eintrag in `apps.json` ergänzen, dann `./build.sh` erneut ausführen. `build.sh` setzt bei
> jedem Aufruf automatisch einen frischen `CACHE_BUST`-Wert — **das ist zwingend nötig**,
> weil BuildKit-Secrets (`apps.json`) nicht in den Layer-Cache-Key einfließen: ohne
> `CACHE_BUST` würde eine reine `apps.json`-Änderung den `bench init`-Schritt nicht neu
> auslösen und Docker stillschweigend das alte (gecachte) Ergebnis weiterverwenden.
>
> Für die schnelle lokale Entwicklung an einer eigenen App **ohne** Rebuild bei jeder
> Codeänderung: siehe `README.md`, Abschnitt 7 (`docker-compose.dev-apps.yml`).

Build-Log wird in `build.log` mitgeschrieben (nicht committen, siehe `.gitignore`).

---

## 5. Stack starten

> `docker compose` **immer aus diesem Stack-Verzeichnis** ausführen (`${PWD}`-Bind-Mounts in
> `docker-compose.yml`).

### Startbefehle-Referenz (alle Szenarien)

| Szenario | Befehl | Compose-Dateien |
|---|---|---|
| **Lokal, Standard** (Default — kein Dev-Mount, direkter Port) | `docker compose up -d` | `docker-compose.yml` + `docker-compose.override.yml` (**automatisch**, kein `-f` angegeben) |
| **Lokal, mit LeadScraper-Dev-Mount** (Codeänderungen sofort sichtbar, kein Rebuild — siehe `README.md` Abschnitt 7) | `docker compose -f docker-compose.yml -f docker-compose.override.yml -f docker-compose.dev-apps.yml up -d` | Alle drei **explizit** |
| **Live/Produktiv** (Traefik statt Port) | `docker compose -f docker-compose.yml -f docker-compose.prod.yml up -d` | `docker-compose.yml` + `docker-compose.prod.yml` |

> **Achtung:** `docker-compose.override.yml` wird **nur** automatisch geladen, wenn `docker
> compose up` **ganz ohne** `-f`-Flag läuft (erste Zeile). Sobald irgendein `-f` explizit
> angegeben wird (Dev-Mount- oder Live-Zeile), ersetzt das die automatische Dateiauswahl
> **vollständig** — `override.yml` muss dann selbst mit aufgeführt werden, sonst fehlt der
> lokale Port-Zugriff ersatzlos (Symptom: Start läuft fehlerfrei durch, `curl localhost:8080`
> liefert „Connection refused"). `override.yml` und `prod.yml` **nicht gemeinsam** verwenden —
> Port-Mapping vs. Traefik schließen sich aus.

Nach dem Start kontrollieren, dass `configurator` und `migrator` mit Exit-Code `0`
durchgelaufen sind und alle Dauerservices `healthy`/`running` sind:
```bash
docker compose ps
docker compose logs configurator
```

---

## 6. Site anlegen (einmalig, manuell)

```bash
docker compose exec backend bench new-site crm.localdomain \
  --mariadb-user-host-login-scope='172.%.%.%' \
  --db-root-password "$DB_PASSWORD" \
  --admin-password <admin-passwort> \
  --install-app erpnext \
  --install-app crm
```

- `<sitename>` (hier `crm.localdomain`) lokal frei wählbar; **live entspricht er der Domain** aus
  `HOSTRULE`, damit Frappes Host-basierte Site-Auflösung (`FRAPPE_SITE_NAME_HEADER`) greift.
- `--db-root-password` ist der Wert aus `DB_PASSWORD` in `.env`.
- `--admin-password` frei wählen, sicher aufbewahren (Login-Passwort für `Administrator`).

Prüfen:
```bash
docker compose exec backend bench --site crm.localdomain list-apps
```
Erwartete Ausgabe: `frappe`, `erpnext`, `crm`.

### Setup-Wizard (Pflicht nach `new-site`)

`bench new-site` legt weder Firma noch Address-Templates an. Ohne Setup-Wizard scheitert das
Anlegen von `Address`-Dokumenten (und damit der LeadScraper-Import) mit
`No default Address Template found`. Deshalb einmalig im Browser anmelden
(`http://<sitename>:8080`, `Administrator`) und den Wizard durchlaufen: Land (z. B. Deutschland),
Währung (EUR), Zeitzone und Firmenname festlegen. Danach existiert ein Standard-Address-Template.

---

## 6a. CRM ↔ ERPNext Integration aktivieren (optional, aber zwei Schalter nötig)

Frappe CRM kann auf **Deal-Ebene** (nicht Lead-Ebene) automatisch ERPNext-Kunden und
-Angebote anlegen. Diese Funktion ist standardmäßig aus und braucht **zwei** Schalter an
**zwei verschiedenen Stellen** — beide sind nötig, sonst schlägt die Anlage fehl.

### Schalter 1 — CRM-Seite

`http://<domain>/app/erpnext-crm-settings` (oder im CRM-Frontend: Einstellungen →
„ERPNext-Einstellungen" / „ERPNext Settings").

| Feld | Wert (Setup: CRM + ERPNext auf derselben Site) |
|---|---|
| Enabled | ✅ aktivieren |
| Is ERPNext installed on a different site? | ❌ **aus lassen** (bei uns läuft ERPNext auf derselben Site) |
| Company in ERPNext site | die gewünschte ERPNext-Firma auswählen |
| Create customer on status change | optional: automatische Kundenanlage bei Status-Wechsel |
| Deal Status | nur relevant, wenn obiges aktiv ist |
| Bidirectional Product Sync | optional: CRM Products ↔ ERPNext Items abgleichen |
| API Key / API Secret / ERPNext Site URL | **leer lassen** — nur für den Fall einer separaten ERPNext-Site nötig |

### Schalter 2 — ERPNext-Seite (leicht zu übersehen!)

`http://<domain>/app/crm-settings` → Abschnitt „Frappe CRM" → **„Enable Frappe CRM Data
Synchronization"** aktivieren.

> **Ohne diesen zweiten Schalter schlägt jede Kunden-/Angebotserstellung aus dem CRM heraus
> fehl** — mit der Fehlermeldung *„Frappe CRM data synchronization is not enabled on
> ERPNext."* Geprüft im Quellcode: `validate_frappe_crm_sync()` in
> `erpnext/crm/frappe_crm_api.py` erzwingt das unabhängig davon, ob CRM und ERPNext auf
> derselben Site laufen.

**„Allowed Users" dabei leer lassen** — dieses Feld ist nur relevant, wenn CRM auf einer
*anderen* Site läuft. Läuft CRM lokal (unser Setup), erkennt ERPNext das automatisch
(`is_crm_installed()`) und wirft sogar einen Fehler, falls dort trotzdem Nutzer eingetragen
sind.

### Was danach funktioniert

Auf jedem **CRM Deal** (nicht Lead — ein Lead muss erst manuell zu einem Deal konvertiert
werden) erscheinen die Buttons **„Create Quotation"** und **„View Customer"**; bei aktiviertem
„Create customer on status change" wird der ERPNext-Kunde automatisch beim Erreichen des
gewählten Deal-Status angelegt.

### Nicht zu verwechseln: „Interessenten-Quelle" / Lead Sync Sources

Ein weiterer Menüpunkt in den CRM-Einstellungen („Interessenten-Quelle", automatisches
Lead-Syncing) betrifft **ausschließlich Facebook Lead Ads** (`crm/lead_syncing`-Modul im
Code — Facebook Page, Facebook Lead Form, Access Token). Dort gibt es aktuell nur die
Quellart „Facebook" — für den LeadScraper (Google Places) ist dort nichts zu konfigurieren.

---

## 7. Login prüfen

- Lokal: `http://localhost:${HTTP_PUBLISH_PORT:-8080}`
- Live: `https://<HOSTRULE-Domain>`

Login mit `Administrator` / dem gesetzten Admin-Passwort. Frappe-Desk und CRM-Oberfläche
müssen erreichbar sein.

---

## 8. Datensicherheit — was `docker compose down` löscht (und was nicht)

Die Volumes `sites`, `db-data` und `redis-queue-data` sind in `docker-compose.yml` als
benannte Volumes deklariert, zeigen über `driver_opts: {device: ..., o: bind, type: none}`
aber auf Host-Ordner unter `./volumes/`. Das bedeutet:

| Befehl | Auswirkung auf Daten |
|---|---|
| `docker compose down` | Container + Netzwerk weg, **Daten unangetastet** |
| `docker compose down --volumes` | Docker-Volume-Referenzen weg, **Host-Ordner (`./volumes/*`) und ihr Inhalt bleiben unangetastet** (Docker löscht bei Bind-Mount-Volumes nie die Quelle, nur die eigene Verwaltungsstruktur — empirisch verifiziert) |
| `docker compose down --volumes --rmi all` | zusätzlich Images weg (kostet nur Rebuild-Zeit) — **Daten weiterhin unangetastet** |
| `rm -rf volumes/` (manuell!) | **löscht die Daten wirklich** — einzige Aktion mit echtem Risiko |

Nach `down --volumes` + erneutem `up` hängt sich der Stack automatisch wieder an dieselben
Host-Ordner — kein manueller Wiederherstellungsschritt nötig.

`./volumes/` ist zusätzlich in `.gitignore` gelistet und wird nie von Git-Operationen berührt.

---

## 9. Integrationen live prüfen

- **Autoheal:** `docker inspect <frontend-container>` → Label `autoheal=true` vorhanden.
- **shyim-Backup:** Läuft über die zentrale `docker-docker-backup-backups`-Instanz, sichert
  `db` laut `BACKUP_SCHEDULE`.
- **Ofelia-Datei-Backup:** `backup-helper`-Container prüfen, ob unter `${BACKUP_PATH}/frappe-crm-erp/sites/`
  täglich ein neues `tar.gz` erscheint.

---

## 9a. Stolperfalle: `502 Bad Gateway` nach Neustart von `backend`

`nginx` (Service `frontend`) löst den Hostnamen `backend` **einmalig beim eigenen Start** zu
einer Container-IP auf und cached diese. Wird `backend` (oder `websocket`) danach einzeln
neu gestartet — z. B. `docker compose restart backend`, weil eine App-Datei aktualisiert wurde
— bekommt der Container eine **neue** IP, während `nginx` weiter gegen die alte, tote Adresse
verbindet (`connect() failed (111: Connection refused)` im `frontend`-Log).

**Symptom:** Direkter Aufruf von `backend:8000` innerhalb des Docker-Netzwerks funktioniert,
der Aufruf über `frontend`/Port 8080 liefert `502`.

**Fix:** Nach jedem Neustart von `backend` oder `websocket` **immer auch `frontend`
neu starten**:
```bash
docker compose restart backend websocket queue-short queue-long scheduler frontend
```
Gilt genauso auf dem Live-Server bei jedem Deploy, der `backend` einzeln neu startet.

---

## 9b. Stolperfalle: Jeder Service-Container hat sein eigenes Dateisystem

**Die wichtigste Falle beim manuellen Testen von Codeänderungen (`docker cp` statt Rebuild):**
`backend`, `websocket`, `queue-short`, `queue-long`, `scheduler` und `frontend` laufen zwar alle
vom **selben Image**, sind aber **separate Container mit je eigener, unabhängiger
beschreibbarer Schicht**. Eine Datei per `docker cp` in `backend` zu kopieren ändert **nur**
`backend` — `queue-long` (der Container, der die tatsächlichen Hintergrund-Jobs ausführt) sieht
diese Änderung nie, bis sie **separat auch dorthin** kopiert wird.

**Symptom (schwer zu erkennen!):** Über `bench execute` (läuft immer in `backend`) oder direkte
CLI-Aufrufe funktioniert eine neue Funktion einwandfrei — aber derselbe Code, ausgelöst über
einen echten Hintergrund-Job (`frappe.enqueue`, z. B. jeder über die CRM-UI gestartete
LeadScraper-Lauf), zeigt keine Wirkung, **ohne jeden Fehler im Error Log**. Wirkt wie ein
Cache-Problem, ist aber keins — der Worker hat die neue Funktion schlicht nie gesehen
(`AttributeError: module '...' has no attribute '...'` im `docker compose logs queue-long`,
falls man dort gezielt nachschaut).

**Fix beim manuellen Testen ohne Rebuild:** Jede geänderte Datei einzeln in **alle** relevanten
Container kopieren, nicht nur in `backend`:
```bash
for svc in backend websocket queue-short queue-long scheduler; do
  docker cp <lokale-datei> frappe-crm-erp-$svc:/home/frappe/frappe-bench/apps/<app>/<pfad>
done
```
Rekursives Kopieren eines ganzen Ordners (`docker cp ordner/. container:/ziel/`) hat sich dabei
als unzuverlässig gezeigt (meldet Erfolg, kopiert aber nicht immer vollständig) — im Zweifel
Datei für Datei kopieren und mit `docker exec <container> ls -la <pfad>` verifizieren, dass die
Datei wirklich angekommen ist, **bevor** man Stunden mit Fehlersuche verbringt.

**Der zuverlässige, saubere Weg bleibt weiterhin:** `apps.json` aktualisieren + `./build.sh`
(siehe Abschnitt 4) — das baut ein einziges Image, das alle Container konsistent nutzen. Das
manuelle `docker cp`-Verfahren ist nur für schnelle Iteration während der Entwicklung gedacht
(siehe auch `docker-compose.dev-apps.yml`, README.md Abschnitt 7 — der Bind-Mount dort betrifft
ebenfalls nur die Container, die im jeweiligen `docker compose -f ...` Aufruf enthalten sind).

---

## 9c. Zusatzservice: `ner-service` (spaCy, Inhaber-Erkennung für LeadScraper)

Neben den Kern-Frappe-Services läuft `ner-service` mit — ein schlanker Flask-Dienst
(Python 3.13, spaCy-Modell `de_core_news_sm`), der für den LeadScraper Personennamen
(Inhaber/Geschäftsführer) im gescannten Impressum-Text erkennt.

- **Gebaut aus:** `Frappe-Projekte/LeadScraper-Google.git` (Branch `main`, Unterordner
  `ner-service/`) per Remote-Git-Build-Context — kein lokaler Checkout des LeadScraper-Repos
  nötig, auch nicht auf einem Live-Server, der nur `frappe-crm-erp` ausgecheckt hat.
- **Warum ein eigener Container statt Integration in die Bench:** spaCys Kernabhängigkeit
  `thinc` hat kein PyPI-Wheel für die von Frappe (`version-16`) verlangte Python-Version
  (`>=3.14,<3.15`). Der Dienst läuft deshalb komplett isoliert mit eigener Python-Version —
  kein Risiko für die Frappe-Bench, unabhängig baubar/aktualisierbar.
- **Healthcheck:** `http://ner-service:8500/health` (intern, kein Port-Publish nach außen
  nötig — nur `backend`/`websocket`/Queues sprechen den Dienst über den internen Namen an).
- **Ausfallverhalten:** Ist der Dienst nicht erreichbar oder liefert er keinen Treffer, fällt
  der LeadScraper automatisch auf seine ursprüngliche Regex-Erkennung zurück — kein harter
  Fehler, nur schwächere Erkennungsqualität. Details: `Frappe-Projekte/LeadScraper-Google/docs/install.md`,
  Abschnitt 7a.
- Kein Bind-Mount/Dev-Overlay für diesen Service in der ersten Umsetzung (ändert sich selten,
  `docker compose build ner-service` reicht bei Bedarf).

---

## 10. Nützliche Befehle

```bash
docker compose config -q                          # Konfiguration validieren
docker compose logs -f backend
docker compose exec backend bench --site crm.localdomain <command>
docker compose exec backend bench --site crm.localdomain migrate
docker compose down                                # Container stoppen, Daten bleiben
```

<!-- docs/install.md - Frappe CRM + ERPNext - ENDE -->
