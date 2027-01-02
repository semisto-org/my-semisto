require "test_helper"

# Academy › Idées (2027-01-02): the page, the card with its seven questions, the
# sorting, and the session created from an idea.
class ApiAcademyIdeaCardsTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    InterfaceGrant.find_or_create_by!(user: @me, hub: @hub, interface: "academio") { |g| g.granted_by = @me }
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  def idea!(title, **attributes) = @hub.idea_notes.create!(title: title, **attributes)

  def page(params = {})
    get "/api/v1/my/academy/ideas", params: params
    assert_response :success
    response.parsed_body.fetch("academy_ideas")
  end

  def card(idea)
    get "/api/v1/my/academy/ideas/#{idea.id}"
    assert_response :success
    response.parsed_body.fetch("academy_idea")
  end

  def write(idea, attributes, verb: :patch, path: "")
    public_send(verb, "/api/v1/academio/ideas/#{idea.id}#{path}", params: attributes, headers: ORIGIN, as: :json)
    response.parsed_body
  end

  def titles(rows) = rows.map { |r| r["title"] }

  def facilitator! = @hub.contacts.create!(kind: "person", first_name: "Alice", last_name: "Exemple", email: "alice@exemple.org")

  # ── The page ───────────────────────────────────────────────────────────────
  test "page: in progress, reserve with the most complete first, launched, and nothing of what was set aside" do
    idea!("Vide")
    idea!("Avancée", period: "Mai", theme: "visits")
    idea!("En cours", stage: "in_progress", owner: @me)
    idea!("Lancée", stage: "launched")
    idea!("Pas une activité", stage: "set_aside")

    a = page
    assert_equal [ "En cours" ], titles(a["in_progress"])
    assert_equal @me.full_name, a["in_progress"].first.dig("owner", "name")
    assert_equal [ "Avancée", "Vide" ], titles(a["reserve"])
    assert_equal [ 1, "venue" ], a["reserve"].first.values_at("answered", "next_question")
    assert_equal [ "Lancée" ], titles(a["launched"])
    assert_equal [ 4, 2, 3 ], a.values_at("total", "reserve_total", "max_in_progress")
    assert_equal [ { "key" => "visits", "label" => "Visites et voyages", "count" => 1 } ], a["themes"]
    assert_equal({ "duplicates" => 0, "without_theme" => 1, "set_aside" => 1 }, a["sorting"])
  end

  test "page: search without accents and theme narrow the reserve only" do
    idea!("Visite d'une forêt comestible", theme: "visits")
    idea!("Atelier greffe", theme: "skills")
    idea!("En cours", stage: "in_progress")

    found = page(q: "foret")
    assert_equal [ "Visite d'une forêt comestible" ], titles(found["reserve"])
    assert_equal [ "foret" ], found["words"]
    assert_equal [ 3, 2 ], found.values_at("total", "reserve_total")
    assert_equal [ "En cours" ], titles(found["in_progress"])
    assert_equal [ "Atelier greffe" ], titles(page(theme: "skills")["reserve"])
    assert_nil page(theme: "unknown")["filters"]["theme"]
  end

  test "a note imported with HTML in its plain text is read without its tags, and without its scripts" do
    idea = idea!("Importée", content: "<p>Une <strong>visite</strong></p><script>alert(1)</script>")
    assert_equal "Une visite", page["reserve"].first["preview"].sub("alert(1)", "").strip
    html = card(idea)["idea"]["notes"]
    assert_includes html, "<strong>visite</strong>"
    refute_includes html, "<script"
  end

  # ── The card ───────────────────────────────────────────────────────────────
  test "card: the seven questions are answered one by one" do
    idea = idea!("Greffe")
    venue = @hub.training_locations.create!(name: "Jardin d'essai")
    alice = facilitator!
    c = card(idea)["idea"]
    assert_equal IdeaNote::QUESTIONS, c["missing"]
    assert_nil c["price"]

    write(idea, { training_location_id: venue.id, period: " Mars ", audience: "<p>Les débutant·es</p>", takeaways: "<p>Savoir greffer</p>" })
    assert_response :success
    write(idea, { program: [ { day: 1, starts: "10:00", ends: "11:00", title: "Accueil" }, { day: 1, title: "" } ], facilitator_ids: [ alice.id ] })
    assert_response :success
    assert_equal [ "price" ], response.parsed_body["idea"]["missing"]
    write(idea, { price_estimate: { participants: 10, margin_percent: 0, practiced_price_euros: "85", lines: [ { kind: "other", label: "Salle", per: "session", quantity: "1", unit_euros: "200" } ] } })
    assert_response :success

    c = card(idea)["idea"]
    assert_empty c["missing"]
    assert_equal [ "Mars", "Jardin d'essai" ], [ c["period"], c.dig("venue", "name") ]
    assert_equal [ { "day" => 1, "starts" => "10:00", "ends" => "11:00", "title" => "Accueil", "note" => nil } ], c["program"]
    assert_equal [ alice.id ], c["facilitators"].map { |f| f["id"] }
    assert_equal 8_500, c.dig("price", "price_cents")
    write(idea, { price_estimate: nil })
    assert_equal [ "price" ], card(idea)["idea"]["missing"]
  end

  test "card: nothing of another hub can be written in, and an unreadable programme is refused" do
    idea = idea!("Greffe")
    there = hubs(:catalunya)
    venue = there.training_locations.create!(name: "Ailleurs")
    type = there.training_types.create!(name: "Ailleurs")
    contact = there.contacts.create!(kind: "person", first_name: "Bob", last_name: "Exemple")
    stranger = User.where.not(id: @hub.users.select(:id)).first || User.create!(first_name: "Bob", last_name: "Exemple", email_address: "bob@exemple.org", password: "motdepasse-long")
    [ { training_location_id: venue.id }, { training_type_id: type.id }, { facilitator_ids: [ contact.id ] }, { owner_id: stranger.id },
      { program: [ { starts: "10:00", ends: "09:00", title: "À l'envers" } ] }, { program: [ { starts: "10:00" } ] }, { program: [ { starts: "25:99", title: "X" } ] },
      { stage: "unknown" }, { theme: "unknown" }, { duration_days: 0 } ].each do |attributes|
      write(idea, attributes)
      assert_response :unprocessable_content, attributes.inspect
    end
    assert_empty idea.reload.answered

    get "/api/v1/my/academy/ideas/#{there.idea_notes.create!(title: "Ailleurs").id}"
    assert_response :not_found
  end

  test "venues: those that suit the type first, then the most used; the others are not suggested" do
    type = @hub.training_types.create!(name: "Greffe")
    idea = idea!("Greffe", training_type: type)
    @hub.training_locations.create!(name: "Ancien")
    used = @hub.training_locations.create!(name: "Souvent")
    suits = @hub.training_locations.create!(name: "Verger", compatible_training_type_ids: [ type.id ])
    Project.create!(hub: @hub, name: "Passée", kind: "academy", creator: @me, training_location: used)

    venues = card(idea)["choices"]["venues"].select { |v| %w[Ancien Souvent Verger].include?(v["name"]) }
    assert_equal %w[Verger Souvent Ancien], venues.map { |v| v["name"] }
    assert_equal [ true, true, false ], venues.map { |v| v["suggested"] }
    assert venues.first["suits"]
    assert_equal 1, venues.second["sessions"]
    assert_equal suits.id, venues.first["id"]
  end

  # ── Gestures ───────────────────────────────────────────────────────────────
  test "start: three at a time, one goes back to the reserve, and whoever starts carries it" do
    current = 3.times.map { |n| idea!("Chantier #{n}", stage: "in_progress") }
    idea = idea!("Greffe")
    write(idea, {}, verb: :post, path: "/start")
    assert_response :unprocessable_content
    assert_equal "reserve", idea.reload.stage

    write(idea, { instead_of: current.first.id }, verb: :post, path: "/start")
    assert_response :success
    assert_equal [ "in_progress", @me.id ], [ idea.reload.stage, idea.owner_id ]
    assert_equal "reserve", current.first.reload.stage
    write(current.first, { stage: "in_progress" })
    assert_response :unprocessable_content
  end

  test "merge: the kept idea takes the notes, tags, answers and sessions of the others, which leave" do
    kept = idea!("Visite", tags: %w[mai], period: "Mai")
    other = idea!("visite !", tags: %w[juin], period: "Juin", content: "Chez un voisin", theme: "visits", program: [ { starts: "10:00", title: "Accueil" } ])
    other.update!(audience: "<p>Les familles</p>")
    session = Project.create!(hub: @hub, name: "Passée", kind: "academy", creator: @me, idea_note: other)

    get "/api/v1/my/academy/ideas/sorting"
    groups = response.parsed_body.dig("academy_ideas_sorting", "duplicates")
    assert_equal [ [ other.id, kept.id ] ], groups.map { |g| g["ideas"].map { |i| i["id"] } }

    write(kept, { idea_ids: [ kept.id ] }, verb: :post, path: "/merge")
    assert_response :unprocessable_content
    write(kept, { idea_ids: [ other.id ] }, verb: :post, path: "/merge")
    assert_response :success
    refute IdeaNote.exists?(other.id)
    kept.reload
    assert_equal [ %w[mai juin], "Mai", "visits" ], [ kept.tags, kept.period, kept.theme ]
    assert_includes kept.notes_text, "Chez un voisin"
    assert_includes kept.audience.to_plain_text, "Les familles"
    assert_equal "Accueil", kept.program.first["title"]
    assert_equal kept.id, session.reload.idea_note_id
  end

  test "merge: an idea of another hub is not found, and nothing moves" do
    kept = idea!("Visite")
    there = hubs(:catalunya).idea_notes.create!(title: "Visite")
    write(kept, { idea_ids: [ there.id ] }, verb: :post, path: "/merge")
    assert_response :not_found
    assert IdeaNote.exists?(there.id)
  end

  # ── The session ────────────────────────────────────────────────────────────
  test "session: the answers of the idea take over from the template, and the card stays" do
    alice = facilitator!
    venue = @hub.training_locations.create!(name: "Jardin d'essai")
    type = @hub.training_types.create!(name: "Journée", default_categories: "Plein tarif | 60 | 30 | 20")
    idea = idea!("Greffe de printemps", training_type: type, training_location: venue, facilitator_ids: [ alice.id ], max_participants: 12, duration_days: 2,
                 program: [ { day: 1, starts: "10:00", ends: "11:00", title: "Accueil", note: "Café & thé" }, { day: 2, title: "Pratique" }, { day: 3, title: "En trop" } ],
                 price_estimate: PriceEstimate.from({ participants: 12, practiced_price_euros: "85", lines: [] }, vat_rate: 21).to_h)
    idea.update!(audience: "<p>Les débutant·es</p>", takeaways: "<p>Savoir greffer</p>")

    preview = card(idea)["session_preview"]
    assert_equal [ [ "Alice EXEMPLE" ], 12, "85", false ], preview.values_at("facilitators", "places", "price_euros", "price_from_type")

    write(idea, { days: [ { date: "2027-04-11", starts: "10:00", ends: "16:00" }, { date: "2027-04-10", starts: "10:00", ends: "16:00" } ] }, verb: :post, path: "/sessions")
    assert_response :created
    project = Project.find(response.parsed_body.dig("session", "id"))
    assert_equal [ "Greffe de printemps", "academy", type, venue, [ alice.id ], 12 ],
                 [ project.name, project.kind, project.training_type, project.training_location, project.facilitator_ids, project.max_participants ]
    assert_equal [ [ Date.new(2027, 4, 10), "Accueil" ], [ Date.new(2027, 4, 11), "Pratique" ], [ Date.new(2027, 4, 11), "En trop" ] ],
                 project.session_program_items.order(:id).map { |i| [ i.day, i.title ] }
    assert_includes project.description.to_plain_text, "Ce que tu en retiens"
    assert_equal 8_500, project.price_estimate["practiced_price_incl_vat_cents"]
    assert_equal [ "launched", project ], [ idea.reload.stage, idea.projects.first ]
    assert_equal [ project.id ], page["launched"].first["sessions"].map { |s| s["id"] }
  end

  test "session: every day needs a date, and the idea a type; nothing is created otherwise" do
    idea = idea!("Greffe")
    assert_no_difference -> { Project.count } do
      [ { days: [] }, { days: [ { date: "" } ] }, { days: [ { date: "2027-04-10" } ] }, { days: [ { date: "pas-une-date" } ] } ].each do |body|
        write(idea, body, verb: :post, path: "/sessions")
        assert_response :unprocessable_content
        assert_predicate response.parsed_body.dig("error", "messages") || response.parsed_body["messages"], :present?
      end
    end
    assert_equal "reserve", idea.reload.stage

    type = @hub.training_types.create!(name: "Journée")
    write(idea, { days: [ { date: "2027-04-10" } ], training_type_id: type.id }, verb: :post, path: "/sessions")
    assert_response :created
    assert_equal type, idea.reload.training_type
  end

  test "without the academio grant: 403 everywhere" do
    idea = idea!("Greffe")
    InterfaceGrant.where(user: @me, hub: @hub, interface: "academio").delete_all
    %W[my/academy/ideas my/academy/ideas/sorting my/academy/ideas/#{idea.id}].each do |path|
      get "/api/v1/#{path}"
      assert_response :forbidden
    end
    %w[start merge sessions].each do |gesture|
      write(idea, {}, verb: :post, path: "/#{gesture}")
      assert_response :forbidden
    end
  end
end
