package main

import (
	"regexp"
	"testing"
)

// simple test case for ensuring bgColor is set to a valid hex color
func TestBgColorIsHex(t *testing.T) {
	hex := regexp.MustCompile(`^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6})$`)
	if !hex.MatchString(bgColor) {
		t.Fatalf("bgColor = %q, want a hex colour like #617385", bgColor)
	}
}
