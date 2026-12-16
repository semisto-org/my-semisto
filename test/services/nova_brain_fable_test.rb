require "test_helper"

# ISC-1166 (#1185) — UN MODÈLE PAR TÂCHE, ET FABLE PRÊT À SERVIR.
#
# Tout se mesure sur le CORPS DE REQUÊTE réellement envoyé : c'est le seul
# endroit où « on n'envoie jamais `thinking` » cesse d'être une intention. Le
# HTTP est bouchonné comme dans `nova_brain_test.rb` — aucun appel réseau.
class NovaBrainFableTest < ActiveSupport::TestCase
  # Même bouchon de méthode de classe que `NovaBrainTest` (ce build de Minitest
  # n'embarque pas minitest/mock).
  def stub_cm(obj, name, impl)
    sc = obj.singleton_class
    original = sc.instance_method(name)
    sc.send(:define_method, name) { |*a, **k| impl.respond_to?(:call) ? impl.call(*a, **k) : impl }
    yield
  ensure
    sc.send(:define_method, name, original)
  end

  FIN = { "stop_reason" => "end_turn", "content" => [ { "type" => "text", "text" => "ok" } ] }.freeze
  REFUS = { "stop_reason" => "refusal", "content" => [],
            "usage" => { "input_tokens" => 12, "output_tokens" => 3 } }.freeze

  def capturer(reponses = [ FIN ], &bloc)
    envoyes = []
    file = reponses.dup
    stub_cm(NovaBrain, :post, ->(_k, body, **kwargs) {
      envoyes << Marshal.load(Marshal.dump(body)).merge(read_timeout: kwargs[:read_timeout])
      file.shift || FIN
    }, &bloc)
    envoyes
  end

  # ── La table des tâches ────────────────────────────────────────────────────

  test "la table nomme des tâches, et Fable y est" do
    assert_equal "claude-sonnet-5-5", NovaBrain::MODELS[:default]
    assert_equal "claude-fable-5-1", NovaBrain::MODELS[:drafting]
    assert_equal NovaBrain::MODELS[:default], NovaBrain::MODEL, "le défaut ne bouge pas"
  end

  test "une TÂCHE se traduit en modèle ; une chaîne est refusée" do
    assert_equal "claude-fable-5-1", NovaBrain.model_for(:drafting)
    assert_equal "claude-sonnet-5-5", NovaBrain.model_for(nil)
    assert_raises(ArgumentError) { NovaBrain.model_for("claude-fable-5-1") }
    assert_raises(ArgumentError) { NovaBrain.model_for(:inventée) }
  end

  # ── Ce qui part dans la requête ────────────────────────────────────────────

  test "la rédaction part avec Fable, son plafond de tokens et son effort" do
    envoyes = capturer do
      NovaBrain.run("key", "rédige", "ctx", nil, "sys", [], nil,
                    model: :drafting, max_tokens: 16_000, effort: "high", read_timeout: 600)
    end
    body = envoyes.first
    assert_equal "claude-fable-5-1", body[:model]
    assert_equal 16_000, body[:max_tokens]
    assert_equal({ effort: "high" }, body[:output_config])
    assert_equal 600, body[:read_timeout], "le délai de lecture suit la tâche jusqu'à Net::HTTP"
  end

  # Les trois champs qui font un 400 sur Fable. Aucun n'est envoyé — et ce test
  # est le seul endroit qui empêchera quelqu'un de les rajouter « au cas où ».
  test "ni thinking, ni budget_tokens, ni tool_choice forcé ne sont jamais envoyés" do
    envoyes = capturer do
      NovaBrain.run("key", "rédige", "ctx", nil, "sys", [], nil, model: :drafting, effort: "medium")
    end
    body = envoyes.first
    refute body.key?(:thinking)
    refute body.key?(:budget_tokens)
    refute body.key?(:tool_choice)
  end

  test "le plafond de tokens est borné à 16 000, même si l'appelant en demande plus" do
    envoyes = capturer { NovaBrain.run("key", "x", "c", nil, "s", [], nil, max_tokens: 99_000) }
    assert_equal NovaBrain::MAX_TOKENS_CEILING, envoyes.first[:max_tokens]
  end

  test "sans effort demandé, aucun output_config ne part" do
    envoyes = capturer { NovaBrain.run("key", "x", "c", nil, "s") }
    refute envoyes.first.key?(:output_config)
  end

  # ── La NON-RÉGRESSION : les appels existants ne bougent pas ────────────────

  test "un appel écrit avant B5 part exactement comme avant" do
    envoyes = capturer { NovaBrain.run("key", "salut", "ctx", nil, "sys") }
    body = envoyes.first
    assert_equal NovaBrain::MODEL, body[:model]
    assert_equal NovaBrain::MAX_TOKENS, body[:max_tokens]
    assert_equal NovaBrain::READ_TIMEOUT, body[:read_timeout]
    refute body.key?(:output_config)
  end

  # ── Le refus ───────────────────────────────────────────────────────────────

  test "un refus est rejoué UNE fois avec le modèle par défaut" do
    envoyes = capturer([ REFUS, FIN ]) do
      assert_equal "ok", NovaBrain.run("key", "rédige", "ctx", nil, "sys", [], nil, model: :drafting)
    end
    assert_equal 2, envoyes.size
    assert_equal "claude-fable-5-1", envoyes.first[:model]
    assert_equal "claude-sonnet-5-5", envoyes.last[:model], "le rejeu change de famille, sinon il redonne le même refus"
  end

  test "deux refus de suite lèvent Refused" do
    envoyes = capturer([ REFUS, REFUS ]) do
      assert_raises(NovaBrain::Refused) do
        NovaBrain.run("key", "rédige", "ctx", nil, "sys", [], nil, model: :drafting)
      end
    end
    assert_equal 2, envoyes.size, "on rejoue UNE fois, pas en boucle"
  end

  test "un refus du modèle par défaut lève tout de suite — il n'y a pas de repli" do
    envoyes = capturer([ REFUS ]) do
      assert_raises(NovaBrain::Refused) { NovaBrain.run("key", "x", "c", nil, "s") }
    end
    assert_equal 1, envoyes.size
  end

  test "le tour refusé est COMPTÉ — se faire refuser coûte aussi" do
    usage = NovaBrain.new_usage
    capturer([ REFUS, FIN ]) do
      NovaBrain.run("key", "rédige", "ctx", nil, "sys", [], usage, model: :drafting)
    end
    assert_equal 12, usage[:input_tokens]
    assert_equal 3, usage[:output_tokens]
  end

  # ── Le tarif ───────────────────────────────────────────────────────────────

  test "le tarif de Fable est celui d'Anthropic, pas le repli Sonnet" do
    rates = NovaPricing.rates_for("claude-fable-5-1")
    assert_equal 10.00, rates[:input]
    assert_equal 50.00, rates[:output]
    assert_equal 0.25, rates[:cache_read]
    assert_equal 12.50, rates[:cache_write]
    assert_operator NovaPricing.cost_usd(model: "claude-fable-5-1", input_tokens: 1_000_000),
                    :>, NovaPricing.cost_usd(model: NovaBrain::MODEL, input_tokens: 1_000_000)
  end

  # ISC-1166 — le coût est attribué AU MODÈLE RÉELLEMENT EMPLOYÉ. Sans ça,
  # Adminland facturerait une rédaction Fable au tarif de la conversation.
  test "l'événement d'usage enregistre le modèle de la tâche" do
    hub = hubs(:wallonie)
    reponse = { "stop_reason" => "end_turn", "content" => [ { "type" => "text", "text" => "écrit" } ],
                "usage" => { "input_tokens" => 100, "output_tokens" => 50 } }
    stub_cm(NovaBrain, :api_key, "test-key") do
      stub_cm(NovaBrain, :post, ->(_k, _b, **_kw) { reponse }) do
        NovaBrain.respond(prompt: "rédige", context: "", hub: hub, model: :drafting)
      end
    end
    event = NovaUsageEvent.order(:created_at).last
    assert_equal "claude-fable-5-1", event.model
    assert_in_delta NovaPricing.cost_usd(model: "claude-fable-5-1", input_tokens: 100, output_tokens: 50),
                    event.cost_usd, 0.000001
  end
  # ── 2026-12-16 (réunion 10537) — tout le budget parti en pensée ────────────

  test "un tour arrêté sur max_tokens sans texte rend la non-réponse, reconnue comme telle" do
    pensee = { "stop_reason" => "max_tokens", "content" => [ { "type" => "thinking", "thinking" => "…" } ],
               "usage" => { "input_tokens" => 57_935, "output_tokens" => 8192 } }
    rendu = nil
    capturer([ pensee ]) { rendu = NovaBrain.run("key", "rédige", "", nil, "sys") }

    assert_equal NovaBrain::EMPTY_REPLY, rendu
    assert NovaBrain.non_answer?(rendu)
    assert NovaBrain.non_answer?(I18n.t("nova.failure.timeout"))
    refute NovaBrain.non_answer?("## L'essentiel\n- Un vrai compte rendu.")
  end
end
