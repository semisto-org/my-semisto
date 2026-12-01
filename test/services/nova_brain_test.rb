require "test_helper"

class NovaBrainTest < ActiveSupport::TestCase
  # Minimal class-method stub (this Minitest build ships without minitest/mock).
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
    @project.project_memberships.find_or_create_by!(user: @nova) # Nova auto-ajoutée (ISC-83)
  end

  test "returns a graceful placeholder when no API key is configured" do
    stub_cm(NovaBrain, :api_key, nil) do
      assert_match(/Nova/, NovaBrain.respond(prompt: "salut", context: ""))
    end
  end

  # ISC-119 — le system prompt déclare honnêtement la lecture des pièces jointes
  # (texte/PDF/image/.docx) en chat ET en ping, sans faux refus ni renvoi trompeur.
  test "SYSTEM honestly describes Nova's file-reading capability" do
    assert_match(/pièces jointes/i, NovaBrain::SYSTEM)
    assert_match(/\.docx/i, NovaBrain::SYSTEM)
    assert_match(/ping/i, NovaBrain::SYSTEM)
    assert_match(/Ne dis jamais que tu ne peux pas lire/i, NovaBrain::SYSTEM)
  end

  # ISC-624 — le SYSTEM déclare le web et interdit le faux refus (miroir exact de
  # l'assertion sur les pièces jointes : la capacité annoncée doit être vraie).
  test "SYSTEM declares the web capability and forbids the false refusal" do
    assert_match(/accès à internet, sans restriction/i, NovaBrain::SYSTEM)
    assert_match(/web_search/, NovaBrain::SYSTEM)
    assert_match(/web_fetch/, NovaBrain::SYSTEM)
    assert_match(/Ne dis JAMAIS que tu n'as pas accès à internet/i, NovaBrain::SYSTEM)
    assert_match(/copie-colle/i, NovaBrain::SYSTEM)
  end

  # ISC-624 — les deux server tools partent DANS la requête, avec les bons types.
  test "web_search and web_fetch are declared on every request" do
    captured = nil
    stub_cm(NovaBrain, :post, ->(_k, body, **_kw) { captured = body; { "stop_reason" => "end_turn", "content" => [ { "type" => "text", "text" => "ok" } ] } }) do
      NovaBrain.run("key", "salut", "ctx", nil, "sys")
    end
    types = captured[:tools].map { |t| t[:type] }
    assert_includes types, "web_search_20260209"
    assert_includes types, "web_fetch_20260209"
    assert_equal %w[web_search web_fetch], captured[:tools].select { |t| t[:type].to_s.start_with?("web_") }.map { |t| t[:name] }
  end

  # ISC-624 — SANS RESTRICTION, noir sur blanc : rien qui borne le web ne part.
  test "no domain filter and no max_uses are ever sent" do
    captured = nil
    stub_cm(NovaBrain, :post, ->(_k, body, **_kw) { captured = body; { "stop_reason" => "end_turn", "content" => [ { "type" => "text", "text" => "ok" } ] } }) do
      NovaBrain.run("key", "salut", "ctx", nil, "sys")
    end
    captured[:tools].each do |tool|
      refute tool.key?(:allowed_domains), "aucune liste blanche de domaines"
      refute tool.key?(:blocked_domains), "aucune liste noire de domaines"
      refute tool.key?(:max_uses), "aucun plafond de recherches"
    end
    # Et surtout pas de second environnement d'exécution à côté des variantes web.
    refute captured[:tools].any? { |t| t[:type].to_s.start_with?("code_execution") }
  end

  # ISC-624 — le web ne dépend PAS des données du hub : il est là même quand les
  # outils internes sont nil (c'est la branche qui n'envoyait aucun `tools`).
  test "web tools are present even without a hub" do
    captured = nil
    stub_cm(NovaBrain, :api_key, "test-key") do
      stub_cm(NovaBrain, :post, ->(_k, body, **_kw) { captured = body; { "stop_reason" => "end_turn", "content" => [ { "type" => "text", "text" => "ok" } ] } }) do
        NovaBrain.respond(prompt: "salut", context: "")
      end
    end
    refute_nil captured[:tools], "sans hub, la requête doit quand même porter les outils web"
    assert_equal NovaBrain::WEB_TOOLS.map { |t| t[:type] }, captured[:tools].map { |t| t[:type] }
  end

  # ISC-624 — `pause_turn` : la réponse rendue est la FINALE, pas la partielle.
  test "a paused turn continues the loop instead of returning a truncated answer" do
    responses = [
      { "stop_reason" => "pause_turn", "content" => [
        { "type" => "text", "text" => "Je cherche" },
        { "type" => "server_tool_use", "id" => "srvtoolu_1", "name" => "web_search", "input" => { "query" => "semisto" } }
      ] },
      { "stop_reason" => "end_turn", "content" => [ { "type" => "text", "text" => "Voici ce que dit semisto.org." } ] }
    ]
    captured = []
    result = nil
    stub_cm(NovaBrain, :post, ->(_k, body, **_kw) { captured << Marshal.load(Marshal.dump(body)); responses.shift }) do
      result = NovaBrain.run("key", "regarde https://semisto.org", "ctx", nil, "sys")
    end

    assert_equal "Voici ce que dit semisto.org.", result
    assert_equal 2, captured.size, "la pause doit relancer un tour, pas rendre la main"
    # Le contenu en pause repart TEL QUEL — les server_tool_use compris.
    resumed = captured[1][:messages].last
    assert_equal "assistant", resumed[:role]
    assert resumed[:content].any? { |b| b["type"] == "server_tool_use" }
  end

  # ISC-624 — un server tool en erreur (HTTP 200 + objet d'erreur) ne lève pas et
  # ne s'exécute jamais localement : Nova rend un texte, honnêtement.
  test "a web_search error block does not break the loop" do
    tools = Object.new
    tools.define_singleton_method(:definitions) { [] }
    tools.define_singleton_method(:execute) { |_n, _i| raise "NovaTools ne doit jamais voir un server tool" }
    responses = [
      { "stop_reason" => "end_turn", "content" => [
        { "type" => "server_tool_use", "id" => "srvtoolu_1", "name" => "web_search", "input" => { "query" => "x" } },
        { "type" => "web_search_tool_result", "tool_use_id" => "srvtoolu_1",
          "content" => { "type" => "web_search_tool_result_error", "error_code" => "too_many_requests" } },
        { "type" => "text", "text" => "Ma recherche a échoué pour cette page." }
      ] }
    ]
    result = nil
    stub_cm(NovaBrain, :post, ->(_k, _b, **_kw) { responses.shift }) do
      result = NovaBrain.run("key", "cherche", "ctx", tools, "sys")
    end
    assert_equal "Ma recherche a échoué pour cette page.", result
  end

  # ISC-624 — un web_fetch normal : son résultat repart tel quel au tour suivant.
  test "a web_fetch result travels back verbatim on the next turn" do
    fetched = { "type" => "web_fetch_tool_result", "tool_use_id" => "srvtoolu_2",
                "content" => { "type" => "web_fetch_result", "url" => "https://semisto.org",
                               "content" => { "type" => "document", "source" => { "type" => "text", "media_type" => "text/plain", "data" => "Semisto plante des forêts." } } } }
    responses = [
      { "stop_reason" => "pause_turn", "content" => [
        { "type" => "server_tool_use", "id" => "srvtoolu_2", "name" => "web_fetch", "input" => { "url" => "https://semisto.org" } },
        fetched
      ] },
      { "stop_reason" => "end_turn", "content" => [ { "type" => "text", "text" => "Semisto plante des forêts comestibles." } ] }
    ]
    captured = []
    stub_cm(NovaBrain, :post, ->(_k, body, **_kw) { captured << Marshal.load(Marshal.dump(body)); responses.shift }) do
      assert_equal "Semisto plante des forêts comestibles.", NovaBrain.run("key", "lis https://semisto.org", "ctx", nil, "sys")
    end
    sent_back = captured[1][:messages].last[:content].find { |b| b["type"] == "web_fetch_tool_result" }
    assert_equal fetched, sent_back
  end

  # ISC-31 + ISC-48 — full tool-use loop: Claude asks for a tool, Nova runs it
  # (really creating a todo), then Claude returns the final text.
  test "agentic loop executes a tool then returns the final answer" do
    turn1 = { "stop_reason" => "tool_use", "content" => [
      { "type" => "tool_use", "id" => "tu_1", "name" => "create_todo",
        "input" => { "project_id" => @project.id, "title" => "Commander les plants" } }
    ] }
    turn2 = { "stop_reason" => "end_turn", "content" => [
      { "type" => "text", "text" => "C'est fait : j'ai créé la tâche ✅" }
    ] }
    responses = [ turn1, turn2 ]

    result = nil
    stub_cm(NovaBrain, :api_key, "test-key") do
      stub_cm(NovaBrain, :post, ->(_key, _body, **_kw) { responses.shift }) do
        result = NovaBrain.respond(prompt: "@nova crée une tâche", context: "",
                                   hub: @hub, project: @project, actor: @nova)
      end
    end

    assert_equal "C'est fait : j'ai créé la tâche ✅", result
    assert Recording.exists?(recordable_type: "Todo", bucket_id: @project.id, title: "Commander les plants"),
           "the tool actually ran and Nova created the todo"
  end

  # 2026-10-28 — « aucune inscription à notre formation pour les pros ? » : douze
  # tours d'outils, puis la phrase d'échec. Le dernier tour est désormais annoncé.
  test "the last turn is announced, and Nova answers with what she found" do
    outil = { "stop_reason" => "tool_use", "content" => [
      { "type" => "tool_use", "id" => "tu", "name" => "list_projects", "input" => {} }
    ] }
    finale = { "stop_reason" => "end_turn", "content" => [ { "type" => "text", "text" => "Aucune inscription pour l'instant." } ] }
    captured = []
    calls = 0
    result = nil
    stub_cm(NovaBrain, :api_key, "test-key") do
      stub_cm(NovaBrain, :post, ->(_k, body, **_kw) {
        captured << Marshal.load(Marshal.dump(body))
        calls += 1
        calls < NovaBrain::MAX_TURNS ? outil : finale
      }) do
        result = NovaBrain.respond(prompt: "@nova des inscrits ?", context: "", hub: @hub, project: @project)
      end
    end

    assert_equal "Aucune inscription pour l'instant.", result
    assert_equal NovaBrain::MAX_TURNS, captured.size
    avis = ->(body) { Array(body[:messages].last[:content]).any? { |b| b.is_a?(Hash) && b[:text] == NovaBrain::LAST_TURN_NOTICE } }
    assert avis.call(captured.last), "the last request tells Nova it is her last turn"
    assert_not captured[0...-1].any?(&avis), "only the last request carries the notice"
  end

  test "a tool call on the last turn returns its text instead of the failure sentence" do
    avec_texte = { "stop_reason" => "tool_use", "content" => [
      { "type" => "text", "text" => "Je vois 0 inscrit pour l'instant." },
      { "type" => "tool_use", "id" => "tu", "name" => "list_projects", "input" => {} }
    ] }
    result = nil
    stub_cm(NovaBrain, :api_key, "test-key") do
      stub_cm(NovaBrain, :post, ->(_k, _b, **_kw) { avec_texte }) do
        result = NovaBrain.respond(prompt: "@nova des inscrits ?", context: "", hub: @hub, project: @project)
      end
    end
    assert_equal "Je vois 0 inscrit pour l'instant.", result
  end

  test "without any text, running out of turns still says so" do
    outil = { "stop_reason" => "tool_use", "content" => [
      { "type" => "tool_use", "id" => "tu", "name" => "list_projects", "input" => {} }
    ] }
    result = nil
    stub_cm(NovaBrain, :api_key, "test-key") do
      stub_cm(NovaBrain, :post, ->(_k, _b, **_kw) { outil }) do
        result = NovaBrain.respond(prompt: "@nova ?", context: "", hub: @hub, project: @project)
      end
    end
    assert_equal NovaBrain::OUT_OF_TURNS, result
  end

  test "a plain answer (no tool_use) is returned directly" do
    only = { "stop_reason" => "end_turn", "content" => [ { "type" => "text", "text" => "Bonjour !" } ] }
    result = nil
    stub_cm(NovaBrain, :api_key, "test-key") do
      stub_cm(NovaBrain, :post, ->(_k, _b, **_kw) { only }) do
        result = NovaBrain.respond(prompt: "@nova bonjour", context: "", hub: @hub, project: @project)
      end
    end
    assert_equal "Bonjour !", result
  end

  # Regression (Forge audit) — a `document` (PDF) block is invalid inside
  # tool_result.content (400). It must be lifted into the user turn instead.
  test "document blocks from a tool are lifted out of tool_result into the user turn" do
    doc = { type: "document", source: { type: "base64", media_type: "application/pdf", data: "AAA" } }
    tools = Object.new
    tools.define_singleton_method(:definitions) { [] }
    tools.define_singleton_method(:execute) { |_n, _i| [ { type: "text", text: "résumé" }, doc ] }
    responses = [
      { "stop_reason" => "tool_use", "content" => [ { "type" => "tool_use", "id" => "tu_1", "name" => "read_document", "input" => {} } ] },
      { "stop_reason" => "end_turn", "content" => [ { "type" => "text", "text" => "Lu." } ] }
    ]
    captured = []
    stub_cm(NovaBrain, :post, ->(_k, body, **_kw) { captured << body; responses.shift }) do
      assert_equal "Lu.", NovaBrain.run("key", "lis", "ctx", tools, "sys")
    end
    user_turn = captured[1][:messages].last
    assert_equal "user", user_turn[:role]
    blocks = user_turn[:content]
    tr = blocks.find { |b| b[:type] == "tool_result" }
    refute_nil tr
    refute Array(tr[:content]).any? { |b| b[:type] == "document" }, "document interdit dans tool_result (400)"
    assert blocks.any? { |b| b[:type] == "document" }, "le document doit voyager dans le tour user"
  end

  # Path b — message attachments ride directly in the first user message.
  test "message attachments are sent as content blocks in the user message" do
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("%PDF fake"), filename: "x.pdf", content_type: "application/pdf")
    captured = nil
    stub_cm(NovaBrain, :post, ->(_k, body, **_kw) { captured = body; { "stop_reason" => "end_turn", "content" => [ { "type" => "text", "text" => "ok" } ] } }) do
      NovaBrain.run("key", "lis", "ctx", nil, "sys", [ blob ])
    end
    content = captured[:messages].first[:content]
    assert_kind_of Array, content
    assert content.any? { |b| b[:type] == "document" }
  end

  # ISC-94 (vision) — an image attachment rides as an `image` block Claude can see.
  test "an image attachment is sent as an image block in the user message" do
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("\x89PNG fake"), filename: "plante.png", content_type: "image/png")
    captured = nil
    stub_cm(NovaBrain, :post, ->(_k, body, **_kw) { captured = body; { "stop_reason" => "end_turn", "content" => [ { "type" => "text", "text" => "ok" } ] } }) do
      NovaBrain.run("key", "décris", "ctx", nil, "sys", [ blob ])
    end
    content = captured[:messages].first[:content]
    image = content.find { |b| b[:type] == "image" }
    refute_nil image, "l'image doit voyager en bloc image (vision)"
    assert_equal "image/png", image[:source][:media_type]
  end
  # ISC-622 — le préfixe est mis en cache : `system` part en LISTE de blocs, et le
  # dernier porte `cache_control` éphémère. Cas sans savoirs chargés.
  test "the system prompt is sent as blocks with an ephemeral cache breakpoint" do
    captured = nil
    stub_cm(NovaBrain, :post, ->(_k, body, **_kw) { captured = body; { "stop_reason" => "end_turn", "content" => [ { "type" => "text", "text" => "ok" } ] } }) do
      NovaBrain.run("key", "salut", "ctx", nil, "sys")
    end
    assert_kind_of Array, captured[:system]
    assert_equal "text", captured[:system].last[:type]
    assert_equal "sys", captured[:system].last[:text]
    assert_equal({ type: "ephemeral" }, captured[:system].last[:cache_control])
  end

  # ISC-622 — même point de coupe AVEC des savoirs chargés : le bloc caché porte
  # bien le catalogue (c'est lui qui pèse), et il reste le dernier.
  test "the cache breakpoint covers the loaded skills too" do
    captured = nil
    stub_cm(NovaBrain, :api_key, "k") do
      stub_cm(NovaSkills, :load, ->(_hub) { "\n\n# Compétences chargées (skills)\nGreffe en fente." }) do
        stub_cm(NovaBrain, :post, ->(_k, body, **_kw) { captured = body; { "stop_reason" => "end_turn", "content" => [ { "type" => "text", "text" => "ok" } ] } }) do
          NovaBrain.respond(prompt: "@nova bonjour", context: "", hub: @hub, project: @project, actor: @nova)
        end
      end
    end
    last = captured[:system].last
    assert_equal({ type: "ephemeral" }, last[:cache_control])
    assert_match(/Greffe en fente/, last[:text])
    assert_equal 1, captured[:system].count { |b| b[:cache_control] }, "un seul point de coupe"
  end

  # ISC-622 — rien n'est marqué sur les messages ni sur les outils : un point de
  # coupe mobile sur des messages qui grossissent invaliderait le cache à chaque tour.
  test "no cache breakpoint rides on the messages or the tool definitions" do
    captured = nil
    stub_cm(NovaBrain, :post, ->(_k, body, **_kw) { captured = body; { "stop_reason" => "end_turn", "content" => [ { "type" => "text", "text" => "ok" } ] } }) do
      NovaBrain.run("key", "salut", "ctx", nil, "sys")
    end
    refute captured[:messages].any? { |m| m[:cache_control] || Array(m[:content]).any? { |b| b.is_a?(Hash) && b[:cache_control] } }
    refute captured[:tools].any? { |t| t[:cache_control] }
  end
end
