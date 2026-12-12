# hetzner-dyndns

Ein minimalistischer DynDNS-Client für **Hetzner DNS** (die neue, in die **Hetzner Cloud Console** integrierte DNS-Umgebung – nicht die alte separate DNS Console unter dns.hetzner.com). Der Container ermittelt regelmäßig die öffentliche IPv4-Adresse des Hosts und aktualisiert einen A-Record in einer Hetzner-DNS-Zone, falls sich die IP geändert hat.

## Features

- Aktualisiert einen A-Record (IPv4) automatisch über die Hetzner Cloud API (`api.hetzner.cloud`)
- Lokaler IP-Cache – ruft die Hetzner API nur auf, wenn sich die IP tatsächlich geändert hat (schont das Rate-Limit)
- Lock-Mechanismus verhindert parallele Läufe
- Health-Check-Endpoint über einen eingebauten Mini-Webserver (Port `22222`)
- Läuft als schlanker Alpine-Container, prüft alle 5 Minuten

## Voraussetzungen

- Eine Domain, deren DNS über die neue DNS-Funktion in der **Hetzner Cloud Console** ([console.hetzner.cloud](https://console.hetzner.cloud)) verwaltet wird
- Ein API-Token mit DNS-Berechtigung, erzeugt in der Hetzner Cloud Console (Projekt → Security → API Tokens)
- Der Ziel-Record (z.B. `vpn.example.com` oder `@`) muss **einmalig manuell** in der Hetzner-Cloud-DNS-UI angelegt werden – das Script legt keine neuen Records an, es aktualisiert nur bestehende
- Docker (für die Compose-Variante zusätzlich Docker Compose)

## Installation

Das fertige Image liegt in der GitHub Container Registry: `ghcr.io/mlandf/hetzner-dyndns` (für `linux/amd64`, `linux/arm64` und `linux/arm/v7`). Ein Klonen des Repos ist nicht nötig.

### Docker Compose

Lege in einem leeren Verzeichnis eine `docker-compose.yml` an:

```yaml
services:
  hetzner-ddns:
    image: ghcr.io/mlandf/hetzner-dyndns:latest
    container_name: hetzner-ddns
    env_file:
      - .env
    restart: unless-stopped
    read_only: true
    tmpfs:
      - /tmp
    cap_drop:
      - ALL
    security_opt:
      - no-new-privileges:true
    logging:
      options:
        max-size: "10m"
        max-file: "3"
    volumes:
      - ddns_state:/state
    ports:
      - "22222:22222"

volumes:
  ddns_state:
```

Daneben eine `.env` mit deinen Werten (siehe [Konfiguration](#konfiguration-env)), dann:

```bash
docker compose up -d
```

### docker run

```bash
docker run -d \
  --name hetzner-ddns \
  --env-file .env \
  --restart unless-stopped \
  --read-only --tmpfs /tmp \
  --cap-drop ALL \
  --security-opt no-new-privileges:true \
  -v ddns_state:/state \
  -p 22222:22222 \
  ghcr.io/mlandf/hetzner-dyndns:latest
```

### Update

```bash
docker compose pull
docker compose up -d
```

Der Container läuft als unprivilegierter Benutzer (UID `10001`). Wer das Image früher selbst gebaut hat (lief als root), muss das alte State-Volume einmalig löschen, sonst fehlen die Schreibrechte. Es enthält nur Cache- und Statusdateien:

```bash
docker compose down -v
docker compose up -d
```

### Image-Tags

| Tag | Inhalt |
|---|---|
| `latest` | Aktueller Stand des `main`-Branches |
| `1.2.3`, `1.2` | Release, erzeugt durch einen Git-Tag wie `v1.2.3` |
| `sha-abc1234` | Stand eines bestimmten Commits |

`latest` und `sha-…` werden zusätzlich wöchentlich neu gebaut, damit Sicherheitsupdates von Alpine ankommen.

### Selbst bauen

```bash
git clone https://github.com/mlandf/hetzner-dyndns.git
cd hetzner-dyndns
cp .env.example .env
docker build -t ghcr.io/mlandf/hetzner-dyndns:latest .
docker compose up -d
```

## Konfiguration (`.env`)

| Variable | Pflicht | Beschreibung | Beispiel |
|---|---|---|---|
| `HETZNER_TOKEN` | ja | API-Token aus der Hetzner Cloud Console (mit DNS-Berechtigung) | `abcdef123...` |
| `ZONE` | ja | Name der DNS-Zone | `example.com` |
| `RECORD_NAME` | ja | Name des zu aktualisierenden Records innerhalb der Zone | `vpn` (für `vpn.example.com`) oder `@` (für die Zone selbst) |
| `TYPE` | ja | Record-Typ, aktuell nur `A` (IPv4) unterstützt | `A` |
| `TTL` | nein | TTL des Records in Sekunden (Default: `60`) | `60` |
| `API` | nein | Basis-URL der Hetzner API (Default: `https://api.hetzner.cloud/v1`) | – |
| `IPV4_CHECK_URL` | nein | Dienst zur Ermittlung der eigenen öffentlichen IPv4 (Default: `https://ipv4.icanhazip.com`) | – |
| `STATE_DIR` | nein | Verzeichnis für Cache/Lock/Health-Dateien im Container (Default: `/state`) | – |

Eine Vorlage findest du in [`.env.example`](.env.example).

## Health-Check

Der Container startet einen kleinen Webserver auf Port `22222`, der das `/state`-Verzeichnis ausliefert:

- `http://<host>:22222/health.json` – Status als JSON (`status`, `message`, `ip`, `dns_value`, `timestamp_utc`)
- `http://<host>:22222/healthz` – einfacher Text-Status (`OK` / `ERROR`)

Damit lässt sich der Container gut mit [Uptime Kuma](https://github.com/louislam/uptime-kuma) überwachen: Monitortyp **HTTP(s) - Schlüsselwort**, URL `http://<host>:22222/healthz`, Schlüsselwort `OK`. Schlägt ein Lauf fehl (z.B. IP nicht ermittelbar oder DNS-Update fehlgeschlagen), steht dort `ERROR` und der Monitor schlägt Alarm.

Docker selbst prüft denselben Status per `HEALTHCHECK`; `docker ps` zeigt den Container als `healthy` oder `unhealthy`.

## Funktionsweise

1. Eigene öffentliche IPv4 ermitteln
2. Mit zwischengespeicherter letzter IP vergleichen – bei Gleichstand: fertig, kein API-Call
3. Zone-ID und passendes RRset (Name + Typ) über die Hetzner API auflösen
4. Falls der aktuelle DNS-Wert von der eigenen IP abweicht: Record per `set_records` aktualisieren
5. Health-Status nach jedem Lauf schreiben

Das Ganze läuft in einer Schleife mit 5 Minuten Pause zwischen den Durchläufen (`start.sh`).

## Grenzen

- Nur IPv4 / A-Records, kein IPv6/AAAA
- Der Ziel-Record muss vorher existieren – es werden keine neuen Records angelegt

## Lizenz

MIT
