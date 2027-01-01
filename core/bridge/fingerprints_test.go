package ptbridge

import (
	"context"
	"os"
	"reflect"
	"regexp"
	"slices"
	"testing"

	metacubex "github.com/metacubex/utls"
	refraction "github.com/refraction-networking/utls"
	boxtls "github.com/sagernet/sing-box/common/tls"
	"github.com/sagernet/sing-box/option"
	"github.com/sagernet/sing/common/logger"
	xtls "github.com/xtls/xray-core/transport/internet/tls"
)

// The app names the version of the browser beside each fingerprint («Chrome 133») and offers a REALITY server only those with
// the hybrid key share: an update of a core must not leave its lists behind.
func TestFingerprints(t *testing.T) {
	source, err := os.ReadFile("../../Packages/TunnelCore/Sources/TunnelCore/CommonFingerprint.swift")
	if err != nil {
		t.Fatal(err)
	}
	list := func(name string) string {
		found := regexp.MustCompile(`static let ` + name + `(?:: Set<String>)? = \[(.*)\]`).FindSubmatch(source)
		if found == nil {
			t.Fatal("no list ", name)
		}
		return string(found[1])
	}
	versions := func(name string) map[string]string {
		result := map[string]string{}
		for _, one := range regexp.MustCompile(`"([^"]+)": "([^"]+)"`).FindAllStringSubmatch(list(name), -1) {
			result[one[1]] = one[2]
		}
		return result
	}
	var hybrid []string
	for _, one := range regexp.MustCompile(`"([^"]+)"`).FindAllStringSubmatch(list("hybrid"), -1) {
		hybrid = append(hybrid, one[1])
	}
	own, others := versions("versions"), versions("versionsInXray")
	if len(own) != 8 || len(hybrid) == 0 {
		t.Fatal("lists: ", own, hybrid)
	}
	for name, version := range own {
		config, err := boxtls.NewUTLSClient(context.Background(), logger.NOP(), "example.com", option.OutboundTLSOptions{
			Enabled: true, UTLS: &option.OutboundUTLSOptions{Enabled: true, Fingerprint: name},
		})
		if err != nil {
			t.Fatal(name, ": ", err)
		}
		// The core keeps it to itself.
		kept := reflect.ValueOf(config).Elem().FieldByName("id")
		id := metacubex.ClientHelloID{Client: kept.FieldByName("Client").String(), Version: kept.FieldByName("Version").String()}
		spec, err := metacubex.UTLSIdToSpec(id)
		if err != nil {
			t.Fatal(name, ": ", err)
		}
		isHybrid := false
		for _, extension := range spec.Extensions {
			if shares, is := extension.(*metacubex.KeyShareExtension); is {
				isHybrid = slices.ContainsFunc(shares.KeyShares, func(it metacubex.KeyShare) bool { return it.Group == metacubex.X25519MLKEM768 })
			}
		}
		if id.Version != version || isHybrid != slices.Contains(hybrid, name) {
			t.Errorf("sing-box: %s is %s %s, hybrid: %v", name, id.Client, id.Version, isHybrid)
		}

		if another, is := others[name]; is {
			version = another
		}
		in := xtls.GetFingerprint(name)
		if in == nil {
			t.Fatal("Xray-core has no ", name)
		}
		theirs, err := refraction.UTLSIdToSpec(*in)
		if err != nil {
			t.Fatal(name, ": ", err)
		}
		isHybrid = false
		for _, extension := range theirs.Extensions {
			if shares, is := extension.(*refraction.KeyShareExtension); is {
				isHybrid = slices.ContainsFunc(shares.KeyShares, func(it refraction.KeyShare) bool { return it.Group == refraction.X25519MLKEM768 })
			}
		}
		if in.Version != version || isHybrid != slices.Contains(hybrid, name) {
			t.Errorf("Xray-core: %s is %s %s, hybrid: %v", name, in.Client, in.Version, isHybrid)
		}
	}
}
