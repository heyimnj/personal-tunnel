package ptbridge

import "testing"

const lists = "../../PacketTunnel/Rules/"

func TestRuleListHas(t *testing.T) {
	for _, item := range []struct {
		list, domain, addresses string
		has                     bool
	}{
		{"ru-domains.srs", "music.yandex.ru", "", true},
		{"ru-domains.srs", "xn--e1afmkfd.xn--p1ai", "", true},
		{"ru-domains.srs", "youtube.com", "", false},
		{"ru-ip.srs", "", "77.88.55.88", true},
		{"ru-ip.srs", "shop.example", "8.8.8.8 77.88.55.88", true},
		{"ru-ip.srs", "shop.example", "8.8.8.8", false},
		{"ru-ip.srs", "music.yandex.ru", "", false},
		{"ad-standard.srs", "tpc.googlesyndication.com", "", true},
		{"ad-standard.srs", "example.org", "", false},
		{"ad-ru.srs", "ads.adfox.ru", "", true},
		{"doh.srs", "dns.google", "", true},
		{"missing.srs", "dns.google", "", false},
		{"SHA256SUMS", "dns.google", "", false},
	} {
		if has := RuleListHas(lists+item.list, item.domain, item.addresses); has != item.has {
			t.Errorf("%s, %q, %q: %v", item.list, item.domain, item.addresses, has)
		}
	}
}
