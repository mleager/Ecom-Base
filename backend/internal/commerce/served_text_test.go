package commerce

import (
	"errors"
	"testing"
)

func TestCheckServedText(t *testing.T) {
	for _, tc := range []struct {
		name, in string
		want     error
	}{
		{"empty", "", nil},
		{"plain", "A sturdy mug. Dishwasher safe.", nil},
		{"multibyte", "Café crème, 250 ml 😀", nil},
		{"invalid utf-8", "bad \xff byte", errServedTextInvalid},
		{"nul", "a\x00b", errServedTextInvalid},
	} {
		if err := checkServedText(tc.in); !errors.Is(err, tc.want) {
			t.Errorf("%s: checkServedText(%q) = %v; want %v", tc.name, tc.in, err, tc.want)
		}
	}
}
