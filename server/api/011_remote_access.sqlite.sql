-- Migracao 0.10 SQLite: Acesso remoto por senha e registro do IP do solicitante
ALTER TABLE devices ADD COLUMN remote_access_enabled INTEGER NOT NULL DEFAULT 0;
ALTER TABLE devices ADD COLUMN remote_access_hash TEXT;
ALTER TABLE sessions ADD COLUMN auth_mode TEXT NOT NULL DEFAULT 'consent';
ALTER TABLE sessions ADD COLUMN requester_ip TEXT;
