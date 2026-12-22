-- Backup server database schema (MariaDB)
--
-- Stores the contestant machines, the teams, which team sits at which
-- machine (with history), the registration tokens used by contestant PCs,
-- and an event log. See DATABASE.md for how it is used.
--
-- No CREATE DATABASE / USE on purpose: when this file is placed in the
-- MariaDB container's /docker-entrypoint-initdb.d/, it runs against the
-- database named by MYSQL_DATABASE. To load it by hand:
--   mysql -u root -p <database> < schema.sql

SET NAMES utf8mb4;

-- One row per physical contestant PC.
CREATE TABLE IF NOT EXISTS machine (
    id                   INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    desk                 SMALLINT UNSIGNED NOT NULL,
    hostname             VARCHAR(64)  NULL,
    ip_address           VARCHAR(45)  NOT NULL,             -- 45 chars fits IPv6 too
    mac_address          CHAR(17)     NULL,                 -- aa:bb:cc:dd:ee:ff
    syncthing_device_id  CHAR(63)     NOT NULL,             -- XXXXXXX-XXXXXXX-... (8 groups of 7)
    status               ENUM('registered', 'active', 'offline', 'broken', 'retired')
                         NOT NULL DEFAULT 'registered',
    registered_at        DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    last_seen            DATETIME NULL,

    UNIQUE KEY uq_machine_desk      (desk),
    UNIQUE KEY uq_machine_mac       (mac_address),
    UNIQUE KEY uq_machine_device_id (syncthing_device_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- One row per team. The Syncthing folder belongs to the team, not to the
-- machine, so a team keeps its files when it moves to another PC.
CREATE TABLE IF NOT EXISTS team (
    id                   INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    team_name            VARCHAR(128) NOT NULL,
    domjudge_team_id     VARCHAR(32)  NULL,                 -- optional link to DOMjudge
    syncthing_folder_id  VARCHAR(64)  NOT NULL,             -- e.g. 'team-017'
    server_folder_path   VARCHAR(255) NOT NULL,             -- e.g. '/srv/backups/team-017'
    created_at           DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,

    UNIQUE KEY uq_team_domjudge_id (domjudge_team_id),
    UNIQUE KEY uq_team_folder_id   (syncthing_folder_id),
    UNIQUE KEY uq_team_folder_path (server_folder_path)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Which team sits at which machine, and since when.
-- released_at IS NULL means the assignment is the current one.
-- MariaDB has no partial indexes, so the generated column is_current
-- (1 when current, NULL otherwise; NULLs never collide in a UNIQUE key)
-- enforces at most one current assignment per machine and per team.
CREATE TABLE IF NOT EXISTS assignment (
    id                   INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    team_id              INT UNSIGNED NOT NULL,
    machine_id           INT UNSIGNED NOT NULL,
    assigned_at          DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    released_at          DATETIME NULL,
    reason               VARCHAR(255) NULL,                 -- e.g. 'initial', 'hardware failure'
    is_current           TINYINT AS (IF(released_at IS NULL, 1, NULL)) PERSISTENT,

    UNIQUE KEY uq_assignment_current_machine (machine_id, is_current),
    UNIQUE KEY uq_assignment_current_team    (team_id, is_current),
    CONSTRAINT fk_assignment_team    FOREIGN KEY (team_id)    REFERENCES team(id),
    CONSTRAINT fk_assignment_machine FOREIGN KEY (machine_id) REFERENCES machine(id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Tokens that contestant PCs present to the registration API.
-- Only the SHA-256 hash is stored, never the token itself.
CREATE TABLE IF NOT EXISTS registration_token (
    id                   INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    token_hash           CHAR(64) NOT NULL,                 -- hex SHA-256
    description          VARCHAR(128) NULL,                 -- e.g. 'SEERC 2026 contestant image'
    expires_at           DATETIME NULL,                     -- NULL = never expires
    revoked              BOOLEAN NOT NULL DEFAULT FALSE,
    created_at           DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,

    UNIQUE KEY uq_token_hash (token_hash)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- What happened and when: registrations, swaps, retrieves, errors.
CREATE TABLE IF NOT EXISTS event_log (
    id                   BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    machine_id           INT UNSIGNED NULL,
    team_id              INT UNSIGNED NULL,
    event_type           VARCHAR(32) NOT NULL,              -- 'register', 'swap', 'retrieve', 'error', ...
    details              TEXT NULL,
    created_at           DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,

    KEY ix_event_created (created_at),
    KEY ix_event_type    (event_type),
    CONSTRAINT fk_event_machine FOREIGN KEY (machine_id) REFERENCES machine(id) ON DELETE SET NULL,
    CONSTRAINT fk_event_team    FOREIGN KEY (team_id)    REFERENCES team(id)    ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Convenience view: who is where right now.
CREATE OR REPLACE VIEW current_seating AS
SELECT
    m.desk,
    m.id                  AS machine_id,
    m.hostname,
    m.ip_address,
    m.syncthing_device_id,
    m.status              AS machine_status,
    m.last_seen,
    t.id                  AS team_id,
    t.team_name,
    t.syncthing_folder_id,
    t.server_folder_path,
    a.assigned_at
FROM machine m
LEFT JOIN assignment a ON a.machine_id = m.id AND a.released_at IS NULL
LEFT JOIN team t       ON t.id = a.team_id;
