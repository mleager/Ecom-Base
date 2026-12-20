-- +goose Up
-- cicd-expand variant (CI/CD lab, ADR-0002): the expand half of renaming
-- products.image_url to image_location. This release reads and writes
-- image_location; releases with schema 16 still use image_url. A trigger
-- copies whichever column a statement writes into the other, so both
-- releases see the same image while they run side by side. The contract
-- migration (18) drops the trigger and image_url once no release below 17
-- is deployed.
ALTER TABLE products ADD COLUMN image_location text;
UPDATE products SET image_location = image_url;

-- +goose StatementBegin
CREATE FUNCTION products_sync_image_location() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_OP = 'INSERT' THEN
  NEW.image_location := COALESCE(NEW.image_location, NEW.image_url);
 ELSIF NEW.image_location IS DISTINCT FROM OLD.image_location THEN
  NULL;
 ELSIF NEW.image_url IS DISTINCT FROM OLD.image_url THEN
  NEW.image_location := NEW.image_url;
 END IF;
 NEW.image_url := NEW.image_location;
 RETURN NEW;
END $$;
-- +goose StatementEnd

CREATE TRIGGER products_sync_image_location BEFORE INSERT OR UPDATE ON products
 FOR EACH ROW EXECUTE FUNCTION products_sync_image_location();

GRANT INSERT (image_location), UPDATE (image_location) ON products TO ecom_app;

-- +goose Down
REVOKE INSERT (image_location), UPDATE (image_location) ON products FROM ecom_app;
DROP TRIGGER products_sync_image_location ON products;
DROP FUNCTION products_sync_image_location();
ALTER TABLE products DROP COLUMN image_location;
