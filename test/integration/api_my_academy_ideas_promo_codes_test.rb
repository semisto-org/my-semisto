require "test_helper"

# v2 : « Idées » (`GET /api/v1/my/academy/ideas`) et « Réglages › Codes promo »
# (`GET /api/v1/my/academy/promo-codes`) de l'Academy, pour les écrans React
# `/app/academy/ideas` et `/app/academy/settings/promo-codes`. Les mêmes
# lectures que les écrans v1, la même garde (le grant `academio` dans le hub
# courant), et rien d'un autre hub.
class ApiMyAcademyIdeasPromoCodesTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    InterfaceGrant.find_or_create_by!(user: @me, hub: @hub, interface: "academio") { |g| g.granted_by = @me }
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  def read(path, params = {})
    get "/api/v1/my/academy/#{path}", params: params
    assert_response :success
    JSON.parse(response.body).fetch(path == "ideas" ? "academy_ideas" : "academy_promo_codes")
  end

  def activity!(name, hub: @hub)
    Project.create!(hub: hub, name: name, kind: "academy", creator: @me)
  end

  test "idées : les plus récentes d'abord, aperçu des notes, liens React, onglets" do
    old = @hub.idea_notes.create!(title: "Visite d'une forêt comestible", content: "En mai, chez un voisin", category: "Visite", tags: %w[printemps])
    old.update_column(:updated_at, 2.days.ago)
    new = @hub.idea_notes.create!(title: "Atelier greffe", category: "Atelier", tags: %w[hiver arbres])

    a = read("ideas")
    assert_equal [ new.id, old.id ], a["ideas"].map { |i| i["id"] }
    assert_equal 2, a["total"]
    visit = a["ideas"].last
    assert_equal({ "id" => old.id, "title" => "Visite d'une forêt comestible", "category" => "Visite", "tags" => %w[printemps],
                   "preview" => "En mai, chez un voisin", "edit" => "/app/academy/ideas/#{old.id}" }, visit)
    assert_equal %w[Atelier Visite], a["filters"]["categories"]
    assert_equal %w[arbres hiver printemps], a["filters"]["tags"]
    assert_equal "/app/academy/ideas/new", a["actions"]["news_item"]
    assert_equal "/app/academy/types/{id}/sessions", a["actions"]["activity"]
    assert_equal "/app/academy/ideas", a["tabs"].find { |o| o["key"] == "ideas" }["url"]
  end

  test "idées : recherche sans accents, filtres catégorie (sans la casse) et tag, comme la v1" do
    @hub.idea_notes.create!(title: "Visite d'une forêt comestible", category: "Visite", tags: %w[printemps])
    @hub.idea_notes.create!(title: "Atelier greffe", category: "Atelier", tags: %w[hiver])

    searched = read("ideas", q: "foret")
    assert_equal [ "Visite d'une forêt comestible" ], searched["ideas"].map { |i| i["title"] }
    assert_equal [ "foret" ], searched["words"]
    assert_equal 2, searched["total"], "le total reste celui du carnet"
    assert_equal [ "Atelier greffe" ], read("ideas", category: "atelier")["ideas"].map { |i| i["title"] }
    assert_equal "Atelier", read("ideas", category: "atelier")["filters"]["category"]
    assert_equal [ "Visite d'une forêt comestible" ], read("ideas", tag: "printemps")["ideas"].map { |i| i["title"] }
    assert_nil read("ideas", tag: "inconnu")["filters"]["tag"], "un tag qui n'existe pas n'est pas un filtre"
  end

  test "codes promo : actifs d'abord, réduction, état, activités, validité, utilisations" do
    focus = activity!("Focus forêt comestible")
    active = @hub.promo_codes.create!(code: "FOCUS790", label: "Anciens", discount_kind: "price", amount_cents: 79_000, max_uses: 10,
                                     ends_on: Date.new(2027, 3, 31), activity_ids: [ focus.id ])
    inactive = @hub.promo_codes.create!(code: "VIEUX", discount_kind: "percent", percent_off: 10, active: false)
    list = focus.install_tool!(kind: "participant_list", name: "Participants", creator: @me).root_recording
    [ "registered", "cancelled" ].each do |status|
      contact = @hub.contacts.create!(kind: "person", first_name: "Alice", last_name: "Exemple", email: "alice#{SecureRandom.hex(3)}@exemple.org")
      Recording.compose!(bucket: focus, creator: @me, parent: list,
                         recordable: Participant.new(contact: contact, status: status, source: "manual", promo_code: active), title: "Alice")
    end

    a = read("promo-codes")
    assert_equal [ active.id, inactive.id ], a["codes"].map { |c| c["id"] }
    c = a["codes"].first
    assert_equal "FOCUS790", c["code"]
    assert_equal active.summary, c["reduction"]
    assert_equal [ "valid", "Actif" ], c.values_at("state", "state_label")
    assert_equal [ "Focus forêt comestible" ], c["activities"]
    assert_equal "Anciens", c["label"]
    assert_match(/jusqu'au/, c["validite"])
    assert_equal 1, c["uses"], "une inscription annulée ne compte pas"
    assert_equal "1 / 10 utilisations", c["uses_label"]
    assert_equal "/app/academy/settings/promo-codes/#{active.id}", c["edit"]
    v = a["codes"].last
    assert_equal [ "inactive", "Désactivé" ], v.values_at("state", "state_label")
    assert_nil v["validite"]
    assert_equal "Jamais utilisé", v["uses_label"]
    assert_equal %w[promo_codes gift_vouchers], a["subtabs"].map { |o| o["key"] }
    assert_equal "/app/academy/settings/promo-codes", a["subtabs"].find { |o| o["key"] == "promo_codes" }["url"]
    assert_equal "/app/academy/settings/promo-codes/new", a["actions"]["new_item"]
  end

  test "sans le grant academio dans ce hub : 403, rien ne sort" do
    @hub.idea_notes.create!(title: "Atelier greffe")
    @hub.promo_codes.create!(code: "SECRET", discount_kind: "percent", percent_off: 10)
    InterfaceGrant.where(user: @me, hub: @hub, interface: "academio").delete_all
    InterfaceGrant.find_or_create_by!(user: @me, hub: hubs(:catalunya), interface: "academio") { |g| g.granted_by = @me }
    %w[ideas promo-codes].each do |path|
      get "/api/v1/my/academy/#{path}"
      assert_response :forbidden
      assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
      refute_includes response.body, "greffe"
      refute_includes response.body, "SECRET"
    end
  end

  test "un jeton sans le scope academio : 403, même avec le grant" do
    token = ApiToken.create!(user: @me, hub: @hub, name: "test", scopes: %w[projecto])
    %w[ideas promo-codes].each do |path|
      get "/api/v1/my/academy/#{path}", headers: { "Authorization" => "Bearer #{token.raw_token}" }
      assert_response :forbidden
    end
  end

  test "isolation : ni les idées ni les codes d'un autre hub" do
    catalunya = hubs(:catalunya)
    catalunya.idea_notes.create!(title: "Taller de poda", category: "Taller", tags: %w[poda])
    catalunya.promo_codes.create!(code: "PODA", discount_kind: "percent", percent_off: 10)

    a = read("ideas")
    assert_empty a["ideas"]
    assert_equal 0, a["total"]
    assert_empty a["filters"]["categories"]
    assert_empty a["filters"]["tags"]
    assert_empty read("ideas", q: "poda")["ideas"]
    assert_empty read("promo-codes")["codes"]
  end

  # ── Le formulaire d'une idée (noter, modifier) ──────────────────────────

  def idea_json(path)
    get "/api/v1/my/academy/ideas/#{path}"
    assert_response :success
    JSON.parse(response.body).fetch("academy_idea")
  end

  test "formulaire d'idée : une idée neuve est vide, avec ce que le carnet emploie déjà" do
    @hub.idea_notes.create!(title: "Atelier greffe", category: "Atelier", tags: %w[hiver arbres])
    f = idea_json("new")
    assert_nil f["idea"]
    assert_equal [ "Atelier" ], f["categories"]
    assert_equal %w[arbres hiver], f["notebook_tags"]
    assert_equal "/app/academy/ideas", f["return_to"]
    assert_equal "/app/academy/ideas", f["tabs"].find { |o| o["key"] == "ideas" }["url"]
  end

  test "formulaire d'idée : une idée d'avant l'éditeur riche reprend son texte brut en paragraphes, échappé" do
    idea = @hub.idea_notes.create!(title: "Idée", category: "Visite", tags: %w[mai], content: "Première ligne\nseconde <b>ligne</b>\n\nAutre paragraphe")
    f = idea_json(idea.id)["idea"]
    assert_equal [ idea.id, "Idée", "Visite", %w[mai], true ], f.values_at("id", "title", "category", "tags", "notes_editable")
    assert_includes f["notes_source_html"], "<p>Première ligne<br>seconde &lt;b&gt;ligne&lt;/b&gt;</p>"
    assert_includes f["notes_source_html"], "<p>Autre paragraphe</p>"
  end

  test "formulaire d'idée : l'idée d'un autre hub n'existe pas, et sans le grant academio c'est 403" do
    elsewhere = hubs(:catalunya).idea_notes.create!(title: "Ailleurs")
    get "/api/v1/my/academy/ideas/#{elsewhere.id}"
    assert_response :not_found
    InterfaceGrant.where(user: @me, hub: @hub, interface: "academio").delete_all
    %w[new 1].each do |finish|
      get "/api/v1/my/academy/ideas/#{finish}"
      assert_response :forbidden
    end
  end

  # ── Le formulaire d'un code promo (créer, modifier) ──────────────────────

  def code_json(path)
    get "/api/v1/my/academy/promo-codes/#{path}"
    assert_response :success
    JSON.parse(response.body).fetch("academy_promo_code")
  end

  test "formulaire de code : un code neuf est vide ; les activités proposables sont les sessions actives du hub" do
    class_session = activity!("Focus sur ton jardin-forêt")
    activity!("Ailleurs", hub: hubs(:catalunya))
    activity!("Modèle").update_column(:is_template, true)
    f = code_json("new")
    assert_nil f["code"]
    assert_equal [ { "id" => class_session.id, "name" => "Focus sur ton jardin-forêt" } ], f["offerable_activities"]
    assert_equal "/app/academy/settings/promo-codes", f["return_to"]
    assert_equal %w[promo_codes gift_vouchers], f["subtabs"].map { |o| o["key"] }
  end

  test "formulaire de code : les trois façons de réduire se relisent dans leur champ, en euros saisissables" do
    class_session = activity!("Focus")
    price = @hub.promo_codes.create!(code: "FOCUS790", discount_kind: "price", amount_cents: 79_000, activity_ids: [ class_session.id ],
                                    starts_on: Date.new(2027, 3, 1), ends_on: Date.new(2027, 3, 31), max_uses: 10, label: "Anciens")
    removed = @hub.promo_codes.create!(code: "MOINS15", discount_kind: "amount", amount_cents: 1_550)
    percent = @hub.promo_codes.create!(code: "DIX", discount_kind: "percent", percent_off: 10, active: false)

    f = code_json(price.id)
    assert_equal 0, f["uses"]
    assert_equal({ "id" => price.id, "code" => "FOCUS790", "label" => "Anciens", "kind" => "price", "percentage" => "",
                   "removed_amount" => "", "target_price" => "790", "from" => "2027-03-01", "until" => "2027-03-31",
                   "max_uses" => "10", "active" => true, "activities" => [ class_session.id ], "deletable" => true }, f["code"])
    assert_equal [ "15.50", "" ], code_json(removed.id)["code"].values_at("removed_amount", "target_price")
    assert_equal [ "10", false ], code_json(percent.id)["code"].values_at("percentage", "active")
  end

  test "formulaire de code : un code déjà servi ne se supprime pas, un code d'un autre hub n'existe pas, sans grant c'est 403" do
    class_session = activity!("Focus")
    code = @hub.promo_codes.create!(code: "SERVI", discount_kind: "percent", percent_off: 10, activity_ids: [ class_session.id ])
    list = class_session.install_tool!(kind: "participant_list", name: "Participants", creator: @me).root_recording
    cat = Recording.compose!(bucket: class_session, creator: @me, parent: list, recordable: ParticipantCategory.new(label: "Participation", price_cents: 10_000)).recordable
    contact = @hub.contacts.people.create!(first_name: "Ana", last_name: "Lopez")
    Recording.compose!(bucket: class_session, creator: @me, parent: list,
                       recordable: Participant.new(contact: contact, participant_category: cat, status: "registered", promo_code: code, discount_cents: 1_000))
    f = code_json(code.id)
    assert_equal [ false, 1 ], [ f["code"]["deletable"], f["uses"] ]

    elsewhere = hubs(:catalunya).promo_codes.create!(code: "AILLEURS", discount_kind: "percent", percent_off: 10)
    get "/api/v1/my/academy/promo-codes/#{elsewhere.id}"
    assert_response :not_found

    InterfaceGrant.where(user: @me, hub: @hub, interface: "academio").delete_all
    %w[new 1].each do |finish|
      get "/api/v1/my/academy/promo-codes/#{finish}"
      assert_response :forbidden
    end
  end
end
