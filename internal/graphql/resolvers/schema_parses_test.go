package resolvers

import (
	"testing"

	gqlschema "ncogearthchain-api-graphql/internal/graphql/schema"

	"github.com/graph-gophers/graphql-go"
)

// TestSchemaBundleParsesAgainstTheResolver parses the committed GraphQL schema bundle the same way
// the server does, and binds it to the real resolver type.
//
// WHY THIS DID NOT EXIST AND HAD TO. `internal/graphql/schema/bundle.go` is a generated file holding
// the whole SDL as one Go string constant, and the only thing that ever PARSED it was
// `graphql.MustParseSchema` in internal/handlers/api.go:37 -- i.e. at server start, in production.
// Nothing in the test suite parsed it at all:
//
//   - `go build ./...` cannot: a string constant compiles whatever is inside it.
//   - `TestBundleContent` in the schema package is a list of regexes over that string -- it asserts
//     that certain `type X {` lines are PRESENT. Measured 2026-12-08: injecting `type Price { !!!broken`
//     into the bundle leaves that test GREEN, because every regex it looks for still matches.
//
// So a malformed bundle, or a schema field with no corresponding resolver method, was a panic on
// startup that no gate could see. Binding to the resolver is the half that matters most in practice:
// MustParseSchema checks every field against the resolver's methods, so this fails if the SDL and the
// Go code drift apart in either direction.
//
// The zero-value `&rootResolver{}` is deliberate and sufficient: parsing is reflection over the TYPE
// and never calls a resolver, so this needs no config, no logger, no database and no RPC -- which is
// why it can live in the PR gate instead of behind an integration tag. `New()` would panic without
// config and is not what this test is about.
//
// UseFieldResolvers mirrors internal/handlers/api.go. MaxDepth and MaxParallelism are not passed:
// they bound execution, not parsing, and taking them from a config would reintroduce the dependency
// this test exists without.
func TestSchemaBundleParsesAgainstTheResolver(t *testing.T) {
	s := gqlschema.Schema()
	if len(s) < 1000 {
		// A bundle this small means Schema() is not returning the real thing, and every assertion
		// below would pass over nothing. The committed bundle is ~2100 lines.
		t.Fatalf("the schema bundle is only %d bytes: this test did not see its subject, so a pass would mean nothing", len(s))
	}

	if _, err := graphql.ParseSchema(s, &rootResolver{}, graphql.UseFieldResolvers()); err != nil {
		t.Fatalf("the committed schema bundle does not parse against the resolver, which is what the\n"+
			"server does at startup -- so this would have been a panic on boot, not a test failure:\n%v", err)
	}
}
