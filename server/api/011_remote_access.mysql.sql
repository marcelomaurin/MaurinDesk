-- Migracao 0.10: Acesso remoto por senha e registro do IP do solicitante
ALTER TABLE devices ADD COLUMN remote_access_enabled TINYINT(1) NOT NULL DEFAULT 0;
ALTER TABLE devices ADD COLUMN remote_access_hash VARCHAR(255) NULL;
ALTER TABLE sessions ADD COLUMN auth_mode VARCHAR(20) NOT NULL DEFAULT 'consent';
ALTER TABLE sessions ADD COLUMN requester_ip VARCHAR(45) NULL;
