# Βάση δεδομένων του backup server

Η βάση κρατάει τα στοιχεία των contestant μηχανημάτων, των ομάδων και του Syncthing συγχρονισμού τους με τον κεντρικό (backup) server.
Το schema βρίσκεται στο [`schema.sql`](schema.sql).

## Η βασική ιδέα

**Ο Syncthing φάκελος ανήκει στην ομάδα, όχι στο μηχάνημα.**

Κάθε ομάδα έχει έναν φάκελο στον server, π.χ. `/srv/backups/team-017`. Το μηχάνημα στο οποίο κάθεται η ομάδα απλά συγχρονίζει αυτόν τον φάκελο.
Αν το μηχάνημα χαλάσει, η ομάδα ανατίθεται σε άλλο μηχάνημα, το νέο μηχάνημα μπαίνει στον ίδιο φάκελο και κατεβάζει τα αρχεία της.
Δεν χρειάζεται αντιγραφή με το χέρι.

Γι' αυτό η σύνδεση ομάδας και μηχανήματος δεν είναι στήλη σε κάποιον πίνακα, αλλά ξεχωριστός πίνακας (`assignment`) που κρατάει και ιστορικό.

## Διάγραμμα

```mermaid
erDiagram
    machine    ||--o{ assignment : "έχει"
    team       ||--o{ assignment : "έχει"
    machine    |o--o{ event_log  : "αφορά"
    team       |o--o{ event_log  : "αφορά"

    machine {
        int      id PK
        smallint desk UK
        varchar  ip_address
        char     mac_address UK
        char     syncthing_device_id UK
        enum     status
        datetime last_seen
    }
    team {
        int     id PK
        varchar team_name
        varchar domjudge_team_id UK
        varchar syncthing_folder_id UK
        varchar server_folder_path UK
    }
    assignment {
        int      id PK
        int      team_id FK
        int      machine_id FK
        datetime assigned_at
        datetime released_at
        varchar  reason
    }
    registration_token {
        int      id PK
        char     token_hash UK
        datetime expires_at
        bool     revoked
    }
    event_log {
        bigint   id PK
        int      machine_id FK
        int      team_id FK
        varchar  event_type
        text     details
    }
```

## Πίνακες

### `machine`: τα φυσικά contestant PCs

Μία γραμμή για κάθε μηχάνημα που έχει κάνει εγγραφή.

| Στήλη | Τι κρατάει |
|---|---|
| `desk` | Ο αριθμός της θέσης στην αίθουσα. Μοναδικός. |
| `hostname` | Το hostname του μηχανήματος (προαιρετικό). |
| `ip_address` | Η IP του μηχανήματος. Χωράει και IPv6. |
| `mac_address` | Βοηθάει να αναγνωρίσεις το ίδιο PC αν αλλάξει IP. Μοναδική. |
| `syncthing_device_id` | Το Syncthing device ID του μηχανήματος (μορφή `XXXXXXX-XXXXXXX-…`, 63 χαρακτήρες). Μοναδικό. |
| `status` | Η κατάσταση του μηχανήματος (δες παρακάτω). |
| `registered_at` | Πότε έκανε εγγραφή. |
| `last_seen` | Πότε επικοινώνησε τελευταία φορά (heartbeat ή Syncthing). |

Τιμές του `status`:

| Τιμή | Σημασία |
|---|---|
| `registered` | Έκανε εγγραφή, αλλά δεν έχει ακόμα συγχρονίσει. |
| `active` | Συγχρονίζει κανονικά. |
| `offline` | Δεν έχει επικοινωνήσει για αρκετή ώρα. |
| `broken` | Χάλασε και έχει αντικατασταθεί. |
| `retired` | Δεν χρησιμοποιείται πια. |

### `team`: οι ομάδες και οι φάκελοί τους

| Στήλη | Τι κρατάει |
|---|---|
| `team_name` | Το όνομα της ομάδας. |
| `domjudge_team_id` | Προαιρετική σύνδεση με την ομάδα στο DOMjudge. |
| `syncthing_folder_id` | Το ID του Syncthing φακέλου, π.χ. `team-017`. Το ίδιο ID χρησιμοποιείται στον server και στο μηχάνημα. |
| `server_folder_path` | Πού βρίσκονται τα αρχεία στον server, π.χ. `/srv/backups/team-017`. |

### `assignment`: ποια ομάδα κάθεται σε ποιο μηχάνημα

Κάθε γραμμή είναι μια περίοδος κατά την οποία μια ομάδα χρησιμοποίησε ένα μηχάνημα.

| Στήλη | Τι κρατάει |
|---|---|
| `team_id`, `machine_id` | Η ομάδα και το μηχάνημα. |
| `assigned_at` | Από πότε ισχύει. |
| `released_at` | Μέχρι πότε ίσχυσε. **`NULL` σημαίνει ότι ισχύει τώρα.** |
| `reason` | Γιατί έγινε, π.χ. `initial`, `hardware failure`. |
| `is_current` | Υπολογίζεται αυτόματα. Δεν γράφεις ποτέ σε αυτή τη στήλη. |

Η βάση επιβάλλει ότι **κάθε μηχάνημα έχει το πολύ μία τρέχουσα ομάδα και κάθε ομάδα το πολύ ένα τρέχον μηχάνημα**.
Η MariaDB δεν υποστηρίζει partial indexes, γι' αυτό η στήλη `is_current` είναι `1` όταν `released_at IS NULL` και `NULL` αλλιώς.
Ένα `UNIQUE` index αγνοεί τα `NULL`, οπότε επιτρέπει πολλές παλιές αναθέσεις αλλά μόνο μία τρέχουσα.
Αν προσπαθήσεις να ανοίξεις δεύτερη τρέχουσα ανάθεση χωρίς να κλείσεις την πρώτη, η εντολή αποτυγχάνει με duplicate key error.

### `registration_token`: τα tokens εγγραφής

Τα contestant PCs στέλνουν ένα token στο registration API για να αποδείξουν ότι είναι δικά μας μηχανήματα.
Το token δίνει δικαίωμα **μόνο** για εγγραφή, όχι πρόσβαση στη βάση.

| Στήλη | Τι κρατάει |
|---|---|
| `token_hash` | Το SHA-256 του token σε hex. **Το ίδιο το token δεν αποθηκεύεται ποτέ.** |
| `description` | Για ποιο image ή διαγωνισμό είναι, π.χ. `SEERC 2026 contestant image`. |
| `expires_at` | Πότε λήγει. `NULL` σημαίνει ότι δεν λήγει. |
| `revoked` | Αν έχει ακυρωθεί. |

Το API ελέγχει ένα token κάνοντας hash το token που έλαβε και ψάχνοντας μια γραμμή με `revoked = FALSE` που δεν έχει λήξει.

### `event_log`: ιστορικό ενεργειών

Κρατάει τι έγινε και πότε, για debugging κατά τη διάρκεια του διαγωνισμού.

| `event_type` | Πότε γράφεται |
|---|---|
| `register` | Ένα μηχάνημα έκανε εγγραφή. |
| `swap` | Μια ομάδα μεταφέρθηκε σε άλλο μηχάνημα. |
| `retrieve` | Έγινε ανάκτηση αρχείων. |
| `error` | Κάτι απέτυχε (λεπτομέρειες στο `details`). |

Αν σβηστεί ένα μηχάνημα ή μια ομάδα, οι εγγραφές του log παραμένουν, με `NULL` στο αντίστοιχο πεδίο.

### View `current_seating`

Έτοιμο view που δείχνει για κάθε μηχάνημα ποια ομάδα κάθεται εκεί τώρα και πού είναι ο φάκελός της.
Μηχανήματα χωρίς ομάδα εμφανίζονται με `NULL` στα στοιχεία της ομάδας.

```sql
SELECT * FROM current_seating ORDER BY desk;
```

## Πώς χρησιμοποιείται

### 1. Πριν τον διαγωνισμό

Δημιουργούνται οι ομάδες, π.χ. από CSV, και ένα token εγγραφής:

```sql
INSERT INTO team (team_name, syncthing_folder_id, server_folder_path)
VALUES ('Team Alpha', 'team-001', '/srv/backups/team-001');

-- το token δημιουργείται εκτός βάσης, π.χ. με: openssl rand -hex 32
INSERT INTO registration_token (token_hash, description, expires_at)
VALUES (SHA2('<token>', 256), 'SEERC 2026 contestant image', '2027-01-31 23:59:59');
```

### 2. Εγγραφή μηχανήματος (firstboot)

Το μηχάνημα στέλνει στο registration API το desk, την IP, τη MAC, το Syncthing device ID και το token. Το API:

1. ελέγχει το token,
2. γράφει ή ενημερώνει τη γραμμή στο `machine`,
3. αν η ομάδα του desk είναι γνωστή, ανοίγει ανάθεση στο `assignment`,
4. προσθέτει το device και κάνει share τον φάκελο της ομάδας στον Syncthing του server,
5. γράφει ένα `register` στο `event_log`.

```sql
INSERT INTO machine (desk, hostname, ip_address, mac_address, syncthing_device_id)
VALUES (%s, %s, %s, %s, %s)
ON DUPLICATE KEY UPDATE
    ip_address          = VALUES(ip_address),
    hostname            = VALUES(hostname),
    syncthing_device_id = VALUES(syncthing_device_id),
    last_seen           = NOW();
```

### 3. Αντικατάσταση μηχανήματος που χάλασε

Μέσα σε ένα transaction, για να μη μείνει ποτέ η ομάδα με δύο ή με κανένα μηχάνημα:

```sql
START TRANSACTION;

-- κλείνει η παλιά ανάθεση
UPDATE assignment
SET released_at = NOW()
WHERE team_id = %s AND released_at IS NULL;

-- το παλιό μηχάνημα σημειώνεται ως χαλασμένο
UPDATE machine SET status = 'broken' WHERE id = %s;

-- ανοίγει η νέα ανάθεση
INSERT INTO assignment (team_id, machine_id, reason)
VALUES (%s, %s, 'hardware failure');

INSERT INTO event_log (machine_id, team_id, event_type, details)
VALUES (%s, %s, 'swap', 'moved from desk 12 to desk 40');

COMMIT;
```

Μετά το API κάνει share τον φάκελο της ομάδας στο device ID του νέου μηχανήματος και τον αφαιρεί από το παλιό.

### 4. Ανάκτηση αρχείων (retrieve)

Ποια ομάδα είναι στο desk 42 και πού είναι τα αρχεία της:

```sql
SELECT team_name, server_folder_path, ip_address
FROM current_seating
WHERE desk = %s;
```

Ολόκληρο το ιστορικό μιας ομάδας:

```sql
SELECT m.desk, a.assigned_at, a.released_at, a.reason
FROM assignment a
JOIN machine m ON m.id = a.machine_id
WHERE a.team_id = %s
ORDER BY a.assigned_at;
```

## Τι **δεν** αποθηκεύεται στη βάση

| Τι | Πού μένει |
|---|---|
| Το API key του Syncthing του server | Στο `config.xml` του Syncthing ή στις ρυθμίσεις του API. |
| Τα certificates και private keys των μηχανημάτων | Μόνο στο κάθε μηχάνημα. Ο server χρειάζεται μόνο το device ID. |
| Τα tokens αυτούσια | Πουθενά στον server, μόνο το hash τους. |
| Τα credentials της βάσης | Μόνο στον server (`.env` του API). **Ποτέ στο contestant image.** |

## Εγκατάσταση του schema

Με το container της MariaDB, το `schema.sql` μπαίνει στο `/docker-entrypoint-initdb.d/`.
Εκεί τρέχει αυτόματα **μόνο στην πρώτη εκκίνηση**, όταν ο φάκελος δεδομένων είναι άδειος, και φορτώνεται στη βάση που ορίζει το `MYSQL_DATABASE`.

Με το χέρι:

```bash
mysql -u root -p <database> < schema.sql
```

Όλοι οι πίνακες δημιουργούνται με `IF NOT EXISTS`, οπότε αν τρέξει ξανά δεν πειράζει τα υπάρχοντα δεδομένα.
Αλλαγές σε πίνακες που υπάρχουν ήδη θέλουν όμως `ALTER TABLE`.
