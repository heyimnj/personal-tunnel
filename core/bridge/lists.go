package ptbridge

import (
	"bytes"
	"context"
	"net/netip"
	"os"
	"strings"

	"github.com/sagernet/sing-box/adapter"
	"github.com/sagernet/sing-box/common/srs"
	"github.com/sagernet/sing-box/route/rule"
)

// RuleListHas says whether a built-in list (a binary rule set) has the domain or one of
// the addresses, which are separated by spaces: the router's own answer, for the app's
// check of a site (5.0 beta 8). A list that cannot be read has nothing.
func RuleListHas(path string, domain string, addresses string) bool {
	content, err := os.ReadFile(path)
	if err != nil {
		return false
	}
	stored, err := srs.Read(bytes.NewReader(content), false)
	if err != nil {
		return false
	}
	list, err := stored.Upgrade()
	if err != nil {
		return false
	}
	metadata := adapter.InboundContext{Domain: domain}
	for _, text := range strings.Fields(addresses) {
		if address, err := netip.ParseAddr(text); err == nil {
			metadata.DestinationAddresses = append(metadata.DestinationAddresses, address.Unmap())
		}
	}
	for _, options := range list.Rules {
		headless, err := rule.NewHeadlessRule(context.Background(), options)
		if err == nil && headless.Match(&metadata) {
			return true
		}
	}
	return false
}
