require "test_helper"

# #840 — le socket de Nova. Observé en prod (/todos/8074) : un commentaire portant
# une image lui faisait poster « 🤖 Nova a rencontré un souci : Net::ReadTimeout
# with #<TCPSocket:(closed)> », deux fois de suite. Trois défauts en un : un plafond
# de 60 s trop court pour une requête qui embarque une image, aucune reprise sur une
# panne pourtant passagère, et l'exception brute affichée à l'écran.
#
# Le banc bouchonne Net::HTTP#request — tout le reste de NovaBrain.post (URI,
# en-têtes, délais, boucle de reprise) s'exécute pour de vrai.
class NovaBrainTimeoutTest < ActiveSupport::TestCase
  def setup
    @seen = []
  end

  # `scripted` : une réponse ou une exception par appel, dans l'ordre.
  def with_http(scripted)
    seen = @seen
    original = Net::HTTP.instance_method(:request)
    Net::HTTP.send(:define_method, :request) do |req, *_args|
      seen << { request: req, read_timeout: read_timeout, open_timeout: open_timeout, write_timeout: write_timeout }
      outcome = scripted.shift
      raise outcome if outcome.is_a?(Exception) || (outcome.is_a?(Class) && outcome <= Exception)

      outcome
    end
    # La pause entre deux tentatives n'a rien à prouver ici — elle ne ferait
    # qu'ajouter des secondes au banc.
    stub_singleton(NovaBrain, :pause_before_retry, ->(_attempt) { }) { yield }
  ensure
    Net::HTTP.send(:define_method, :request, original)
  end

  def response(klass, code, message, body)
    res = klass.new("1.1", code, message)
    res.instance_variable_set(:@body, body)
    res.instance_variable_set(:@read, true)
    res
  end

  def ok(text = "voici ce que je vois sur ton logo")
    response(Net::HTTPOK, "200", "OK",
             { "stop_reason" => "end_turn", "content" => [ { "type" => "text", "text" => text } ] }.to_json)
  end

  # ── Le délai ───────────────────────────────────────────────────────────

  test "le délai de lecture est dérivé de max_tokens, plus jamais 60 s en dur" do
    assert_equal (NovaBrain::MAX_TOKENS / NovaBrain::MIN_TOKENS_PER_SECOND) + NovaBrain::FIRST_BYTE_MARGIN,
                 NovaBrain::READ_TIMEOUT
    assert_operator NovaBrain::READ_TIMEOUT, :>, 60,
      "60 s ne couvre pas la génération de MAX_TOKENS tokens — c'est le plafond qui coupait Nova"
  end

  test "chaque appel pose explicitement ses trois délais" do
    with_http([ ok ]) { NovaBrain.post("clef", { model: "m" }) }

    assert_equal NovaBrain::READ_TIMEOUT, @seen.first[:read_timeout]
    assert_equal NovaBrain::OPEN_TIMEOUT, @seen.first[:open_timeout]
    assert_equal NovaBrain::WRITE_TIMEOUT, @seen.first[:write_timeout]
  end

  # ── La reprise ─────────────────────────────────────────────────────────

  test "un Net::ReadTimeout est rejoué, et la réponse finit par arriver" do
    data = nil
    with_http([ Net::ReadTimeout.new, ok("le logo est vert") ]) do
      data = NovaBrain.post("clef", { model: "m" })
    end

    assert_equal 2, @seen.size, "un timeout doit être rejoué au moins une fois"
    assert_equal "le logo est vert", data.dig("content", 0, "text")
  end

  test "une surcharge de l'API (529) est rejouée comme un timeout" do
    with_http([ response(Net::HTTPServiceUnavailable, "529", "Overloaded", '{"error":{"message":"overloaded"}}'), ok ]) do
      NovaBrain.post("clef", { model: "m" })
    end

    assert_equal 2, @seen.size
  end

  test "une requête refusée (400) n'est PAS rejouée — la répéter la répéterait" do
    with_http([ response(Net::HTTPBadRequest, "400", "Bad Request", '{"error":{"message":"image too large"}}') ]) do
      assert_raises(NovaBrain::ApiError) { NovaBrain.post("clef", { model: "m" }) }
    end

    assert_equal 1, @seen.size
  end

  test "une réponse non-2xx ne passe plus pour une réponse valide" do
    with_http([ response(Net::HTTPUnauthorized, "401", "Unauthorized", '{"error":{"message":"invalid x-api-key"}}') ]) do
      error = assert_raises(NovaBrain::ApiError) { NovaBrain.post("clef", { model: "m" }) }
      assert_equal 401, error.status
      assert_includes error.message, "invalid x-api-key"
    end
  end

  # ── Le message d'échec ─────────────────────────────────────────────────

  # Le test qui garde la porte : ce qui est POSTÉ dans un commentaire ne doit
  # jamais ressembler à une exception Ruby.
  def assert_no_ruby_internals(message)
    refute_match(/::/, message, "un nom de classe Ruby ne renseigne personne")
    refute_match(/Net::|TCPSocket|#</, message)
    refute_match(/\b(Error|Exception|Timeout|StandardError)\b/, message)
  end

  test "après deux timeouts, le commentaire est en français et ne cite aucune classe Ruby" do
    message = nil
    stub_singleton(NovaBrain, :api_key, ->(*) { "clef" }) do
      with_http([ Net::ReadTimeout.new, Net::ReadTimeout.new ]) do
        message = NovaBrain.respond(prompt: "que vois-tu ?", context: "")
      end
    end

    assert_equal 2, @seen.size
    assert_no_ruby_internals(message)
    assert_match(/temps imparti/i, message)
    assert_match(/réessayé une fois/i, message)
    assert_match(/journaux/i, message)
  end

  test "un échec non passager donne un message français, sans cause inventée" do
    message = nil
    stub_singleton(NovaBrain, :api_key, ->(*) { "clef" }) do
      with_http([ response(Net::HTTPBadRequest, "400", "Bad Request", '{"error":{"message":"boom"}}') ]) do
        message = NovaBrain.respond(prompt: "que vois-tu ?", context: "")
      end
    end

    assert_no_ruby_internals(message)
    assert_match(/relancer/i, message)
    refute_match(/lourd|volumineux|saturé/i, message,
      "aucune cause supposée : c'est exactement l'invention qu'on corrige")
  end

  # Critère : Nova n'invente pas la cause d'un échec quand on l'interroge dessus.
  test "le SYSTEM interdit d'inventer la cause d'un échec technique" do
    assert_match(/n'en INVENTE JAMAIS la cause/, NovaBrain::SYSTEM)
    assert_match(/trop lourd/i, NovaBrain::SYSTEM)
    assert_match(/journaux/i, NovaBrain::SYSTEM)
  end
end
