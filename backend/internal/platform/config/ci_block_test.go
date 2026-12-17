package config

import "testing"

// Fails on purpose: checks that ci blocks a PR with a failing test. Never merged.
func TestCIBlocksFailingTest(t *testing.T) {
	t.Fatal("deliberate failure: this PR must not be mergeable")
}
