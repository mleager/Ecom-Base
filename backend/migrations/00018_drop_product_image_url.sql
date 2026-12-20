-- +goose Up
-- cicd-contract variant (CI/CD lab, ADR-0002): the contract half of renaming
-- products.image_url to image_location. It drops the sync trigger from 17 and
-- image_url, whose column grants go with it. Releases with schema below 17
-- still read image_url, so this release declares Schema-Breaks-Below: 17 and
-- may be deployed only after a release with schema 17 or later.
DROP TRIGGER products_sync_image_location ON products;
DROP FUNCTION products_sync_image_location();
ALTER TABLE products DROP COLUMN image_url;

-- +goose Down
ALTER TABLE products ADD COLUMN image_url text;
UPDATE products SET image_url = image_location;
GRANT INSERT (image_url), UPDATE (image_url) ON products TO ecom_app;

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
