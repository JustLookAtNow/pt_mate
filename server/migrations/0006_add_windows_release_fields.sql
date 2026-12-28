-- +goose Up
-- SQL in this section is executed when the migration is applied.
ALTER TABLE app_versions ADD COLUMN windows_download_url VARCHAR(500);
ALTER TABLE app_versions ADD COLUMN windows_sha256 VARCHAR(64);

-- +goose Down
-- SQL in this section is executed when the migration is rolled back.
ALTER TABLE app_versions DROP COLUMN windows_sha256;
ALTER TABLE app_versions DROP COLUMN windows_download_url;
