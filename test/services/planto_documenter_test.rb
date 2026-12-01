require "test_helper"

# ISC-1491→1495 — Nova documente sur preuves. Jev est remplacé par un faux
# déterministe : on vérifie ce que le CODE fait de ses réponses (seuils,
# nombres jamais inventés, confrontation des sources, corrections), pas le
# modèle lui-même.
class PlantoDocumenterTest < ActiveSupport::TestCase
  PFAF_TEXT = <<~TEXT.freeze
    USDA hardiness zones: 4-8.
    Prunus mahaleb is a deciduous Tree growing to 9 m (29ft) by 7 m (23ft). It is hardy to UK zone 5.
    It is in flower from April to May, and the seeds ripen from July to August.
    The species is hermaphrodite (has both male and female organs) and is pollinated by Insects.
    It can grow in semi-shade (light woodland) or no shade. It prefers moist soil.
    Edible Parts: Fruit Seed.
  TEXT

  # Un Jev de laboratoire : il répond aux questions qu'on lui pose d'après une
  # table, et note ce qu'on lui a demandé.
  class FakeJev
    attr_reader :calls

    def initialize(choices: {}, nouls: {}, lines: {}, pick: {})
      @choices, @nouls, @lines, @pick = choices, nouls, lines, pick
      @calls = []
    end

    def ask(state:, questions:)
      @calls << { state: state, questions: questions }
      answers = questions.to_h do |id, q|
        field, sub = id.split(".", 2)
        answer =
          if q[:type] == "noul" then { "type" => "noul", "noul" => @nouls.fetch(id, 0.05) }
          elsif sub == "line"
            line = @lines[field]
            idx = line && state[:lines].lines.index { _1.include?(line) }
            { "type" => "choice", "choice" => idx ? format("S%03d", idx) : "none", "confidence" => 0.9 }
          elsif @pick.key?(id)
            key = q[:criteria].find { |k, v| v.to_s.include?(@pick[id]) }&.first || "none"
            { "type" => "choice", "choice" => key, "confidence" => 0.95 }
          elsif @choices.key?(id)
            value, confidence = @choices[id]
            { "type" => "choice", "choice" => value, "confidence" => confidence }
          else { "type" => "choice", "choice" => q[:criteria].key?("not_stated") ? "not_stated" : "none", "confidence" => 0.99 }
          end
        [ id, answer ]
      end
      { "answers" => answers, "usage" => { "input_tokens" => 100 } }
    end
  end

  setup do
    @species = Plant::Species.create!(latin_name: "Prunus mahaleb")
    @page = Planto::Sources::Page.new(key: "pfaf", name: "PFAF", url: "https://pfaf.org/x", text: PFAF_TEXT)
  end

  def document(jev, pages: [ @page ], species: @species)
    documentation = Plant::Documentation.create!(species: species)
    sources = pages.map { |p| [ p.key, p.name, -> { p } ] }
    Planto::Documenter.new(documentation, client: jev, sources: sources).run
    documentation.reload
  end

  def pfaf_jev
    FakeJev.new(
      choices: { "plant_type" => [ "tree", 0.98 ], "foliage_type" => [ "deciduous", 1.0 ],
                 "soil_moisture" => [ "moist", 0.97 ], "fertility" => [ "self-fertile", 0.55 ] },
      nouls: { "exposures.sun" => 0.9, "exposures.partial-shade" => 0.85, "edible_parts.fruit" => 0.95, "edible_parts.seed" => 0.8 },
      lines: { "plant_type" => "deciduous Tree", "foliage_type" => "deciduous Tree", "harvest_months" => "seeds ripen",
               "exposures" => "semi-shade", "edible_parts" => "Edible Parts" },
      pick: { "height_max_cm" => "[value: 9 m]", "spread_max_cm" => "[value: 7 m]", "hardiness" => "USDA hardiness zones: 4-8" }
    )
  end

  test "ISC-1492/1494 — each finding becomes a pending suggestion with source, URL, excerpt and confidence" do
    documentation = document(pfaf_jev)
    assert_equal "done", documentation.status
    s = @species.suggestions.pending.index_by(&:field)

    assert_equal "tree", s["plant_type"].value
    assert_equal "fill", s["plant_type"].kind
    assert_equal "PFAF", s["plant_type"].source
    assert_equal "https://pfaf.org/x", s["plant_type"].source_url
    assert_match "deciduous Tree", s["plant_type"].excerpt
    assert_in_delta 0.98, s["plant_type"].confidence.to_f
    assert_equal %w[partial-shade sun], s["exposures"].value.sort
    assert_equal %w[fruit seed], s["edible_parts"].value.sort
    # Sous le seuil de 0,6 : Nova se tait plutôt que de proposer fragile.
    assert_nil s["fertility"]
    # Rien n'est écrit dans la fiche.
    assert_nil @species.reload.height_max_cm
    assert_equal documentation, s["plant_type"].documentation
    assert Event.exists?(action: "planto.suggested", target: @species)
  end

  test "ISC-1493 — numbers come from the text, never from the model" do
    document(pfaf_jev)
    s = @species.suggestions.pending.index_by(&:field)
    assert_equal 900, s["height_max_cm"].value
    assert_equal 700, s["spread_max_cm"].value
    # La preuve est la phrase entière, pas un fragment coupé au milieu d'un mot.
    assert_equal "Prunus mahaleb is a deciduous Tree growing to 9 m (29ft) by 7 m (23ft).", s["height_max_cm"].excerpt
    # Zone USDA retenue (la plus basse de 4-8) ; la « UK zone 5 » n'est jamais candidate.
    assert_equal "zone-4", s["hardiness"].value
    hardiness_options = pfaf_jev.tap { document(_1, species: Plant::Species.create!(latin_name: "Prunus x")) }
                                .calls.first[:questions]["hardiness"][:criteria]
    assert hardiness_options.values.none? { _1.to_s.include?("UK zone") }
    # Les mois : ceux de la maturité, pas ceux de la floraison dite dans la même phrase.
    assert_equal %w[jul aug], s["harvest_months"].value
  end

  test "ISC-1495 — a known value contradicted with high confidence becomes a correction" do
    @species.update!(audited_at: Time.current, plant_type: "shrub", foliage_type: "deciduous", height_max_cm: 880)
    document(pfaf_jev)
    s = @species.suggestions.pending.index_by(&:field)
    assert_equal "correction", s["plant_type"].kind
    assert_equal "shrub", s["plant_type"].previous_value
    assert_equal "tree", s["plant_type"].value
    # Même valeur (caduc) ou mesure proche (880 ≈ 900) : rien à corriger.
    assert_nil s["foliage_type"]
    assert_nil s["height_max_cm"]
  end

  test "ISC-1495 — a correction needs 0.9; a known list is never 'corrected'" do
    @species.update!(audited_at: Time.current, plant_type: "shrub", exposures: [ "shade" ])
    jev = pfaf_jev
    jev.instance_variable_get(:@choices)["plant_type"] = [ "tree", 0.8 ]
    document(jev)
    assert_nil @species.suggestions.pending.find_by(field: "plant_type")
    assert_nil @species.suggestions.pending.find_by(field: "exposures")
  end

  test "two confident sources that disagree halve the confidence" do
    wiki = Planto::Sources::Page.new(key: "wikipedia", name: "Wikipédia (EN)", url: "https://en.wikipedia.org/x", text: PFAF_TEXT)
    jev = pfaf_jev
    other = FakeJev.new(choices: { "plant_type" => [ "shrub", 0.9 ] })
    router = Object.new
    router.define_singleton_method(:ask) { |state:, questions:| (state[:source] == "PFAF" ? jev : other).ask(state: state, questions: questions) }
    document(router, pages: [ @page, wiki ])
    s = @species.suggestions.pending.find_by(field: "plant_type")
    assert_equal "tree", s.value
    assert_in_delta 0.49, s.confidence.to_f, 0.01
    # La contradiction voyage avec la proposition : la relecture sait qui dit quoi.
    assert_equal [ { "source" => "Wikipédia (EN)", "url" => "https://en.wikipedia.org/x", "value" => "shrub", "confidence" => 0.9 } ], s.alternatives
  end

  test "a previously rejected value is not proposed again, a pending one is not stacked" do
    Plant::Suggestion.create!(target: @species, field: "plant_type", value: "tree", status: "rejected")
    Plant::Suggestion.create!(target: @species, field: "foliage_type", value: "evergreen")
    document(pfaf_jev)
    assert_nil @species.suggestions.pending.find_by(field: "plant_type")
    assert_equal [ "evergreen" ], @species.suggestions.pending.where(field: "foliage_type").map(&:value)
  end

  test "ISC-1496 — sources are logged step by step, a failing source does not stop the others" do
    broken = [ "reference_0", "Tela Botanica", -> { raise Planto::Sources::Unavailable, "HTTP 503" } ]
    missing = [ "wikipedia", "Wikipédia (EN)", -> { nil } ]
    documentation = Plant::Documentation.create!(species: @species)
    Planto::Documenter.new(documentation, client: pfaf_jev,
                                          sources: [ [ "pfaf", "PFAF", -> { @page } ], missing, broken ]).run
    documentation.reload
    assert_equal "done", documentation.status
    assert_equal %w[done missing unavailable], documentation.sources.map { _1["status"] }
    assert_equal "tree", documentation.sources.first.dig("found", "plant_type")
    assert_equal "HTTP 503", documentation.sources.last["error"]
  end

  test "ISC-1503 — no API key: a readable failure, never a silent one" do
    documentation = Plant::Documentation.create!(species: @species)
    with_env("TYPESAFE_API_KEY" => nil) { Planto::Documenter.new(documentation, sources: [ [ "pfaf", "PFAF", -> { @page } ] ]).run }
    documentation.reload
    assert_equal "failed", documentation.status
    assert_match "TYPESAFE_API_KEY", documentation.error
  end

  test "ISC-1503 — Jev failing on every source fails the documentation" do
    down = Object.new
    down.define_singleton_method(:ask) { |**| raise TypeSafe::Error, "TypeSafe 529" }
    documentation = document(down)
    assert_equal "failed", documentation.status
    assert_equal "error", documentation.sources.first["status"]
    assert_equal 0, @species.suggestions.count
  end

  test "ISC-1504 — one documentation in flight per sheet" do
    assert Plant::Documentation.enqueue!(@species, requested_by: nil)
    assert_nil Plant::Documentation.enqueue!(@species, requested_by: nil)
    assert_equal 1, @species.documentations.in_flight.count
  end

  private

  def with_env(vars)
    saved = vars.keys.to_h { [ _1, ENV[_1] ] }
    vars.each { |k, v| ENV[k] = v }
    yield
  ensure
    saved.each { |k, v| ENV[k] = v }
  end
end
