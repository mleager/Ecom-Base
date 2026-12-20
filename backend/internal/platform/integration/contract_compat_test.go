//go:build integration

package integration

import (
	"testing"

	"ecom/backend/internal/commerce"
)

// TestProductsAfterContract runs this release against the schema the contract
// migration (18) leaves: no sync trigger and no image_url. Every product
// endpoint must still work, so the contract can land while this release runs.
func TestProductsAfterContract(t *testing.T) {
	f := newTestDatabase(t)
	api := newCatalogAPI(t, f)
	for _, statement := range []string{
		`DROP TRIGGER products_sync_image_location ON products`,
		`DROP FUNCTION products_sync_image_location()`,
		`ALTER TABLE products DROP COLUMN image_url`,
	} {
		if _, err := f.migrator.Exec(f.ctx, statement); err != nil {
			t.Fatal(err)
		}
	}
	seeded := seedCatalogProduct(t, f, "CONTRACT-SEED", "Contract seed", true)

	created := decodeResponse[commerce.Product](t, api.request(t, "POST", "/api/v1/admin/products",
		`{"sku":"CONTRACT-NEW","name":"Contract new","image_url":"https://example.com/a.png","unit_price_cents":100}`, api.admin, nil, false, 201))
	if created.ImageURL != "https://example.com/a.png" {
		t.Fatalf("create: image %q", created.ImageURL)
	}
	updated := decodeResponse[commerce.Product](t, api.request(t, "PATCH", "/api/v1/admin/products/"+created.ID,
		`{"image_url":"https://example.com/b.png"}`, api.admin, nil, false, 200))
	if updated.ImageURL != "https://example.com/b.png" {
		t.Fatalf("update: image %q", updated.ImageURL)
	}
	if got := decodeResponse[commerce.Product](t, api.request(t, "GET", "/api/v1/admin/products/"+created.ID, "", api.admin, nil, false, 200)); got.ImageURL != updated.ImageURL {
		t.Fatalf("admin detail: image %q", got.ImageURL)
	}
	if rows := decodeResponse[[]commerce.Product](t, api.request(t, "GET", "/api/v1/admin/products", "", api.admin, nil, false, 200)); len(rows) != 2 {
		t.Fatalf("admin list: %d products", len(rows))
	}
	if rows := decodeResponse[[]commerce.Product](t, api.request(t, "GET", "/api/v1/products", "", "", nil, false, 200)); len(rows) != 2 {
		t.Fatalf("storefront list: %d products", len(rows))
	}
	api.request(t, "GET", "/api/v1/products/"+seeded, "", "", nil, false, 200)
}
