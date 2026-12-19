package commerce

import (
	"context"
	"errors"
	"strings"
	"unicode/utf8"
)

// servedTextBytes is the scratch buffer checkServedText copies into, sized for
// a typical product description.
const servedTextBytes = 512

var (
	errServedTextTooLong = errors.New("commerce: stored text exceeds the served-text buffer")
	errServedTextInvalid = errors.New("commerce: stored text is not valid for serving")
)

// GetPublicProduct returns a product for the storefront. Rows written by SQL
// rather than the API skip input validation, so the description is checked
// again before it is served.
func (s *Service) GetPublicProduct(ctx context.Context, productID string) (Product, error) {
	product, err := s.GetProduct(ctx, productID)
	if err != nil {
		return Product{}, err
	}
	if err := checkServedText(product.Description); err != nil {
		return Product{}, err
	}
	return product, nil
}

// checkServedText applies the input rules (valid UTF-8, no NUL) to stored text.
func checkServedText(value string) error {
	var buffer [servedTextBytes]byte
	if len(value) > len(buffer) {
		return errServedTextTooLong
	}
	text := buffer[:copy(buffer[:], value)]
	if !utf8.Valid(text) || strings.ContainsRune(string(text), 0) {
		return errServedTextInvalid
	}
	return nil
}
