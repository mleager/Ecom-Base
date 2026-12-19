-- +goose Up
-- cicd-unsafe-migration variant (CI/CD lab, ADR-0002): renames the column in one
-- step instead of expand and contract. Releases with schema below 17 still read
-- image_url, so they fail every catalog read once this has run. The column-level
-- grants from 00007 follow the column.
ALTER TABLE products RENAME COLUMN image_url TO image_location;

-- +goose Down
ALTER TABLE products RENAME COLUMN image_location TO image_url;
