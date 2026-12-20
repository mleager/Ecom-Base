//go:build integration

package integration

import (
	"testing"

	"ecom/backend/internal/commerce"
)

// TestProductsAfterContract checks the schema the contract migration (18)
// leaves, with no sync trigger and no image_url, and runs every product
// endpoint against it.
func TestProductsAfterContract(t *testing.T) {
	f := newTestDatabase(t)
	api := newCatalogAPI(t, f)
	var leftovers int
	if err := f.migrator.QueryRow(f.ctx, `SELECT
 (SELECT count(*) FROM information_schema.columns WHERE table_name='products' AND column_name='image_url') +
 (SELECT count(*) FROM pg_trigger WHERE tgname='products_sync_image_location') +
 (SELECT count(*) FROM pg_proc WHERE proname='products_sync_image_location')`).Scan(&leftovers); err != nil || leftovers != 0 {
		t.Fatalf("contract left %d of image_url, its trigger and function: %v", leftovers, err)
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
