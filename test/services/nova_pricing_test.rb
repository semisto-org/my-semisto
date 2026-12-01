require "test_helper"

class NovaPricingTest < ActiveSupport::TestCase
  # 2026-09-28 — Sonnet 5 puis Sonnet 5.5, le modèle de conversation : même
  # tarif, 2 / 10 / 0,20 / 2,50 $ par million.
  test "cost for sonnet 5 and 5.5 matches tokens × rate" do
    %w[claude-sonnet-5 claude-sonnet-5-5].each do |model|
      usd = NovaPricing.cost_usd(model: model,
                                 input_tokens: 1_000_000, output_tokens: 1_000_000,
                                 cache_read_input_tokens: 1_000_000,
                                 cache_creation_input_tokens: 1_000_000)
      assert_in_delta 14.70, usd, 0.0001, model
    end
  end

  # ISC-107 — cost derives from the per-model rate table (USD per 1M tokens).
  test "cost for sonnet 4.6 matches tokens × rate" do
    usd = NovaPricing.cost_usd(model: "claude-sonnet-4-6",
                               input_tokens: 1_000_000, output_tokens: 1_000_000,
                               cache_read_input_tokens: 1_000_000,
                               cache_creation_input_tokens: 1_000_000)
    # 3.00 + 15.00 + 0.30 (cache read) + 3.75 (cache write)
    assert_in_delta 22.05, usd, 0.0001
  end

  # ISC-624 — la recherche web se facture à la REQUÊTE : 10 USD / 1000.
  test "web searches are billed on top of the tokens" do
    usd = NovaPricing.cost_usd(model: "claude-sonnet-4-6", input_tokens: 1_000_000,
                               web_search_requests: 5)
    # 3.00 (tokens) + 5 × 0,01 $
    assert_in_delta 3.05, usd, 0.0001
  end

  # Rétro-compatibilité : un appel sans le nouvel argument rend la valeur d'avant.
  test "omitting web_search_requests returns the pre-ISC-624 cost" do
    args = { model: "claude-sonnet-4-6", input_tokens: 1_000_000, output_tokens: 1_000_000 }
    assert_equal NovaPricing.cost_usd(**args, web_search_requests: 0), NovaPricing.cost_usd(**args)
    assert_in_delta 18.00, NovaPricing.cost_usd(**args), 0.0001
  end

  # La LECTURE de page est sans surcoût — rien ne doit apparaître pour elle.
  test "web fetch has no price of its own" do
    assert_in_delta 0.0, NovaPricing.cost_usd(model: "claude-sonnet-4-6"), 0.0000001
  end

  test "unknown model falls back to default rates" do
    usd = NovaPricing.cost_usd(model: "mystery", input_tokens: 1_000_000)
    assert_in_delta 3.00, usd, 0.0001
  end

  test "EUR conversion applies the configured rate" do
    assert_in_delta 0.92, NovaPricing.eur(1.0), 0.0001
  end

  test "EUR rate is overridable via ENV" do
    ENV["NOVA_EUR_PER_USD"] = "0.80"
    assert_in_delta 0.80, NovaPricing.eur_per_usd, 0.0001
  ensure
    ENV.delete("NOVA_EUR_PER_USD")
  end
end
