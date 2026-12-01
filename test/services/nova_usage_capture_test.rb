require "test_helper"

# ISC-105→107 + ISC-116 — Nova records a usage event per interaction, best-effort.
class NovaUsageCaptureTest < ActiveSupport::TestCase
  # Same minimal class-method stub as NovaBrainTest (no minitest/mock here).
  def stub_cm(obj, name, impl)
    sc = obj.singleton_class
    original = sc.instance_method(name)
    sc.send(:define_method, name) { |*a, **k| impl.respond_to?(:call) ? impl.call(*a, **k) : impl }
    yield
  ensure
    sc.send(:define_method, name, original)
  end

  setup do
    @hub = hubs(:wallonie)
    @owner = users(:one)
    @nova = User.nova
    @project = Project.create!(hub: @hub, name: "Chantier test", kind: "circle", creator: @owner)
    @project.project_memberships.find_or_create_by!(user: @nova)
  end

  def plain_answer(usage:)
    { "stop_reason" => "end_turn", "usage" => usage,
      "content" => [ { "type" => "text", "text" => "Voilà." } ] }
  end

  # ISC-105 — one call → one event, tokens captured from the native `usage`.
  test "a project chat reply records a usage event with tokens and cost" do
    resp = plain_answer(usage: { "input_tokens" => 1000, "output_tokens" => 500,
                                 "cache_read_input_tokens" => 200, "cache_creation_input_tokens" => 100 })
    assert_difference -> { NovaUsageEvent.count }, 1 do
      stub_cm(NovaBrain, :api_key, "k") do
        stub_cm(NovaBrain, :post, ->(_k, _b, **_kw) { resp }) do
          NovaBrain.respond(prompt: "@nova bonjour", context: "", hub: @hub,
                            project: @project, actor: @nova, triggered_by: @owner)
        end
      end
    end

    ev = NovaUsageEvent.order(:created_at).last
    # ISC-106 — source = project, trigger = the human (never Nova).
    assert_equal @hub, ev.hub
    assert_equal @project, ev.project
    assert_nil ev.ping_conversation
    assert_equal @owner, ev.user
    assert_equal 1000, ev.input_tokens
    assert_equal 500, ev.output_tokens
    assert_equal 200, ev.cache_read_input_tokens
    assert_equal 100, ev.cache_creation_input_tokens
    assert_equal 1, ev.turns
    # ISC-107 — cost = tokens × rate.
    expected = NovaPricing.cost_usd(model: NovaBrain::MODEL, input_tokens: 1000, output_tokens: 500,
                                    cache_read_input_tokens: 200, cache_creation_input_tokens: 100)
    assert_in_delta expected, ev.cost_usd, 0.0000001
  end

  # ISC-624 — le nombre de recherches web est capturé depuis l'usage natif,
  # sommé sur les tours, persisté, et facturé en plus des tokens.
  test "web search requests are captured, summed and priced" do
    turn1 = { "stop_reason" => "pause_turn",
              "usage" => { "input_tokens" => 100, "output_tokens" => 50,
                           "server_tool_use" => { "web_search_requests" => 2 } },
              "content" => [ { "type" => "server_tool_use", "id" => "s1", "name" => "web_search", "input" => {} } ] }
    turn2 = { "stop_reason" => "end_turn",
              "usage" => { "input_tokens" => 80, "output_tokens" => 40,
                           "server_tool_use" => { "web_search_requests" => 1 } },
              "content" => [ { "type" => "text", "text" => "Voilà, d'après https://semisto.org." } ] }
    responses = [ turn1, turn2 ]
    stub_cm(NovaBrain, :api_key, "k") do
      stub_cm(NovaBrain, :post, ->(_k, _b, **_kw) { responses.shift }) do
        NovaBrain.respond(prompt: "@nova va voir semisto.org", context: "", hub: @hub,
                          project: @project, actor: @nova, triggered_by: @owner)
      end
    end
    ev = NovaUsageEvent.order(:created_at).last
    assert_equal 3, ev.web_search_requests
    expected = NovaPricing.cost_usd(model: NovaBrain::MODEL, input_tokens: 180, output_tokens: 90,
                                    web_search_requests: 3)
    assert_in_delta expected, ev.cost_usd, 0.0000001
    # 3 recherches = 0,03 $ de plus que les seuls tokens.
    tokens_only = NovaPricing.cost_usd(model: NovaBrain::MODEL, input_tokens: 180, output_tokens: 90)
    assert_in_delta 0.03, ev.cost_usd - tokens_only, 0.0000001
  end

  # ISC-624 — une réponse sans server tool laisse le compteur à zéro (non nul).
  test "a reply without any web search records zero, not nil" do
    resp = plain_answer(usage: { "input_tokens" => 10, "output_tokens" => 5 })
    stub_cm(NovaBrain, :api_key, "k") do
      stub_cm(NovaBrain, :post, ->(_k, _b, **_kw) { resp }) do
        NovaBrain.respond(prompt: "salut", context: "", hub: @hub,
                          project: @project, actor: @nova, triggered_by: @owner)
      end
    end
    assert_equal 0, NovaUsageEvent.order(:created_at).last.web_search_requests
  end

  # ISC-116 + ISC-624 — la comptabilité du web reste best-effort : si la capture
  # échoue alors qu'une recherche a eu lieu, Nova répond quand même.
  test "a capture failure after a web search never breaks Nova's reply" do
    resp = plain_answer(usage: { "input_tokens" => 10, "output_tokens" => 5,
                                 "server_tool_use" => { "web_search_requests" => 4 } })
    result = nil
    stub_cm(NovaBrain, :api_key, "k") do
      stub_cm(NovaBrain, :post, ->(_k, _b, **_kw) { resp }) do
        stub_cm(NovaUsageEvent, :create!, ->(*_a, **_k) { raise "boom" }) do
          result = NovaBrain.respond(prompt: "cherche", context: "", hub: @hub,
                                     project: @project, actor: @nova, triggered_by: @owner)
        end
      end
    end
    assert_equal "Voilà.", result
  end

  # ISC-106 — a ping reply attributes the event to the ping conversation.
  test "a ping reply records the event against the ping conversation" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @owner, @nova ])
    resp = plain_answer(usage: { "input_tokens" => 10, "output_tokens" => 20 })
    stub_cm(NovaBrain, :api_key, "k") do
      stub_cm(NovaBrain, :post, ->(_k, _b, **_kw) { resp }) do
        NovaBrain.respond(prompt: "salut", context: "", hub: @hub, project: nil,
                          actor: @nova, ping_conversation: conv, triggered_by: @owner)
      end
    end
    ev = NovaUsageEvent.order(:created_at).last
    assert_equal conv, ev.ping_conversation
    assert_nil ev.project
    assert_equal @owner, ev.user
  end

  # ISC-105 — tokens are summed across all turns of the tool-use loop.
  test "tokens are summed across tool-use turns" do
    turn1 = { "stop_reason" => "tool_use", "usage" => { "input_tokens" => 100, "output_tokens" => 50 },
              "content" => [ { "type" => "tool_use", "id" => "tu_1", "name" => "create_todo",
                               "input" => { "project_id" => @project.id, "title" => "X" } } ] }
    turn2 = plain_answer(usage: { "input_tokens" => 80, "output_tokens" => 40 })
    responses = [ turn1, turn2 ]
    stub_cm(NovaBrain, :api_key, "k") do
      stub_cm(NovaBrain, :post, ->(_k, _b, **_kw) { responses.shift }) do
        NovaBrain.respond(prompt: "@nova crée une tâche", context: "", hub: @hub,
                          project: @project, actor: @nova, triggered_by: @owner)
      end
    end
    ev = NovaUsageEvent.order(:created_at).last
    assert_equal 180, ev.input_tokens
    assert_equal 90, ev.output_tokens
    assert_equal 2, ev.turns
  end

  # ISC-116 — if usage is absent from the response, Nova still answers, no event forced.
  test "absent usage does not break the reply and records no zero-token event" do
    resp = { "stop_reason" => "end_turn", "content" => [ { "type" => "text", "text" => "OK" } ] }
    result = nil
    assert_no_difference -> { NovaUsageEvent.count } do
      stub_cm(NovaBrain, :api_key, "k") do
        stub_cm(NovaBrain, :post, ->(_k, _b, **_kw) { resp }) do
          result = NovaBrain.respond(prompt: "salut", context: "", hub: @hub,
                                     project: @project, actor: @nova, triggered_by: @owner)
        end
      end
    end
    assert_equal "OK", result
  end

  # ISC-116 — if persisting the event raises, Nova's answer is returned intact.
  test "a capture failure never breaks Nova's reply" do
    resp = plain_answer(usage: { "input_tokens" => 10, "output_tokens" => 5 })
    result = nil
    stub_cm(NovaBrain, :api_key, "k") do
      stub_cm(NovaBrain, :post, ->(_k, _b, **_kw) { resp }) do
        stub_cm(NovaUsageEvent, :create!, ->(*_a, **_k) { raise "boom" }) do
          result = NovaBrain.respond(prompt: "salut", context: "", hub: @hub,
                                     project: @project, actor: @nova, triggered_by: @owner)
        end
      end
    end
    assert_equal "Voilà.", result
  end
  # ISC-622 — VERROU. Le cache ne sert à rien si sa comptabilité se perd en route :
  # les tokens de cache d'un tour doivent s'agréger et se persister tels quels.
  test "cache tokens are accumulated across turns and persisted on the event" do
    turns = [
      { "stop_reason" => "end_turn", "usage" => { "input_tokens" => 100, "output_tokens" => 50,
        "cache_creation_input_tokens" => 8000, "cache_read_input_tokens" => 0 },
        "content" => [ { "type" => "text", "text" => "Voilà." } ] }
    ]
    acc = NovaBrain.new_usage
    NovaBrain.accumulate_usage(acc, turns.first["usage"])
    NovaBrain.accumulate_usage(acc, { "input_tokens" => 100, "output_tokens" => 50,
                                      "cache_creation_input_tokens" => 0, "cache_read_input_tokens" => 8000 })
    assert_equal 8000, acc[:cache_creation_input_tokens]
    assert_equal 8000, acc[:cache_read_input_tokens]

    assert_difference -> { NovaUsageEvent.count }, 1 do
      stub_cm(NovaBrain, :api_key, "k") do
        stub_cm(NovaBrain, :post, ->(_k, _b, **_kw) { turns.first }) do
          NovaBrain.respond(prompt: "@nova bonjour", context: "", hub: @hub,
                            project: @project, actor: @nova, triggered_by: @owner)
        end
      end
    end
    ev = NovaUsageEvent.order(:created_at).last
    assert_equal 8000, ev.cache_creation_input_tokens
    assert_equal 0, ev.cache_read_input_tokens
  end

  # ISC-622 — la raison d'être du cache : à volume d'entrée identique, une
  # conversation qui relit son préfixe coûte moins cher que la même en plein tarif.
  test "a cached conversation costs less than the same one billed in full" do
    model = NovaBrain::MODEL
    prefix = 8_000
    turns = 6
    full = NovaPricing.cost_usd(model: model, input_tokens: prefix * turns, output_tokens: 3_000)
    cached = NovaPricing.cost_usd(model: model, input_tokens: 0, output_tokens: 3_000,
                                  cache_creation_input_tokens: prefix,
                                  cache_read_input_tokens: prefix * (turns - 1))
    assert cached < full, "le cache doit coûter moins cher (#{cached} vs #{full})"
  end
end
