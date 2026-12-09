require "test_helper"

# v2 : « Idées » (`GET /api/v1/my/academy/idees`) et « Réglages › Codes promo »
# (`GET /api/v1/my/academy/codes-promo`) de l'Academy, pour les écrans React
# `/app/academy/idees` et `/app/academy/reglages/codes-promo`. Les mêmes
# lectures que les écrans v1, la même garde (le grant `academio` dans le hub
# courant), et rien d'un autre hub.
class ApiMyAcademyIdeesCodesPromoTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    InterfaceGrant.find_or_create_by!(user: @moi, hub: @hub, interface: "academio") { |g| g.granted_by = @moi }
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def lire(chemin, params = {})
    get "/api/v1/my/academy/#{chemin}", params: params
    assert_response :success
    JSON.parse(response.body).fetch(chemin == "idees" ? "academy_idees" : "academy_codes_promo")
  end

  def activite!(nom, hub: @hub)
    Project.create!(hub: hub, name: nom, kind: "academy", creator: @moi)
  end

  test "idées : les plus récentes d'abord, aperçu des notes, liens v1, onglets" do
    vieille = @hub.idea_notes.create!(title: "Visite d'une forêt comestible", content: "En mai, chez un voisin", category: "Visite", tags: %w[printemps])
    vieille.update_column(:updated_at, 2.days.ago)
    neuve = @hub.idea_notes.create!(title: "Atelier greffe", category: "Atelier", tags: %w[hiver arbres])

    a = lire("idees")
    assert_equal [ neuve.id, vieille.id ], a["idees"].map { |i| i["id"] }
    assert_equal 2, a["total"]
    visite = a["idees"].last
    assert_equal({ "id" => vieille.id, "titre" => "Visite d'une forêt comestible", "categorie" => "Visite", "tags" => %w[printemps],
                   "apercu" => "En mai, chez un voisin", "modifier" => "/academio/ideas/#{vieille.id}/edit" }, visite)
    assert_equal %w[Atelier Visite], a["filtres"]["categories"]
    assert_equal %w[arbres hiver printemps], a["filtres"]["tags"]
    assert_equal "/academio/ideas?nouveau=1", a["actions"]["nouvelle"]
    assert_equal "/app/academy/types/{id}/sessions", a["actions"]["activite"]
    assert_equal "/app/academy/idees", a["onglets"].find { |o| o["cle"] == "ideas" }["url"]
  end

  test "idées : recherche sans accents, filtres catégorie (sans la casse) et tag, comme la v1" do
    @hub.idea_notes.create!(title: "Visite d'une forêt comestible", category: "Visite", tags: %w[printemps])
    @hub.idea_notes.create!(title: "Atelier greffe", category: "Atelier", tags: %w[hiver])

    cherche = lire("idees", q: "foret")
    assert_equal [ "Visite d'une forêt comestible" ], cherche["idees"].map { |i| i["titre"] }
    assert_equal [ "foret" ], cherche["mots"]
    assert_equal 2, cherche["total"], "le total reste celui du carnet"
    assert_equal [ "Atelier greffe" ], lire("idees", category: "atelier")["idees"].map { |i| i["titre"] }
    assert_equal "Atelier", lire("idees", category: "atelier")["filtres"]["categorie"]
    assert_equal [ "Visite d'une forêt comestible" ], lire("idees", tag: "printemps")["idees"].map { |i| i["titre"] }
    assert_nil lire("idees", tag: "inconnu")["filtres"]["tag"], "un tag qui n'existe pas n'est pas un filtre"
  end

  test "codes promo : actifs d'abord, réduction, état, activités, validité, utilisations" do
    focus = activite!("Focus forêt comestible")
    actif = @hub.promo_codes.create!(code: "FOCUS790", label: "Anciens", discount_kind: "price", amount_cents: 79_000, max_uses: 10,
                                     ends_on: Date.new(2027, 3, 31), activity_ids: [ focus.id ])
    inactif = @hub.promo_codes.create!(code: "VIEUX", discount_kind: "percent", percent_off: 10, active: false)
    liste = focus.install_tool!(kind: "participant_list", name: "Participants", creator: @moi).root_recording
    [ "registered", "cancelled" ].each do |statut|
      contact = @hub.contacts.create!(kind: "person", first_name: "Alice", last_name: "Exemple", email: "alice#{SecureRandom.hex(3)}@exemple.org")
      Recording.compose!(bucket: focus, creator: @moi, parent: liste,
                         recordable: Participant.new(contact: contact, status: statut, source: "manual", promo_code: actif), title: "Alice")
    end

    a = lire("codes-promo")
    assert_equal [ actif.id, inactif.id ], a["codes"].map { |c| c["id"] }
    c = a["codes"].first
    assert_equal "FOCUS790", c["code"]
    assert_equal actif.summary, c["reduction"]
    assert_equal [ "valid", "Actif" ], c.values_at("etat", "etat_libelle")
    assert_equal [ "Focus forêt comestible" ], c["activites"]
    assert_equal "Anciens", c["libelle"]
    assert_match(/jusqu'au/, c["validite"])
    assert_equal 1, c["utilisations"], "une inscription annulée ne compte pas"
    assert_equal "1 / 10 utilisations", c["utilisations_libelle"]
    assert_equal "/academio/promo_codes/#{actif.id}/edit", c["modifier"]
    v = a["codes"].last
    assert_equal [ "inactive", "Désactivé" ], v.values_at("etat", "etat_libelle")
    assert_nil v["validite"]
    assert_equal "Jamais utilisé", v["utilisations_libelle"]
    assert_equal %w[locations promo_codes gift_vouchers], a["sous_onglets"].map { |o| o["cle"] }
    assert_equal "/app/academy/reglages/codes-promo", a["sous_onglets"].find { |o| o["cle"] == "promo_codes" }["url"]
    assert_equal "/academio/promo_codes?nouveau=1", a["actions"]["nouveau"]
  end

  test "sans le grant academio dans ce hub : 403, rien ne sort" do
    @hub.idea_notes.create!(title: "Atelier greffe")
    @hub.promo_codes.create!(code: "SECRET", discount_kind: "percent", percent_off: 10)
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "academio").delete_all
    InterfaceGrant.find_or_create_by!(user: @moi, hub: hubs(:catalunya), interface: "academio") { |g| g.granted_by = @moi }
    %w[idees codes-promo].each do |chemin|
      get "/api/v1/my/academy/#{chemin}"
      assert_response :forbidden
      assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
      refute_includes response.body, "greffe"
      refute_includes response.body, "SECRET"
    end
  end

  test "un jeton sans le scope academio : 403, même avec le grant" do
    token = ApiToken.create!(user: @moi, hub: @hub, name: "test", scopes: %w[projecto])
    %w[idees codes-promo].each do |chemin|
      get "/api/v1/my/academy/#{chemin}", headers: { "Authorization" => "Bearer #{token.raw_token}" }
      assert_response :forbidden
    end
  end

  test "isolation : ni les idées ni les codes d'un autre hub" do
    catalunya = hubs(:catalunya)
    catalunya.idea_notes.create!(title: "Taller de poda", category: "Taller", tags: %w[poda])
    catalunya.promo_codes.create!(code: "PODA", discount_kind: "percent", percent_off: 10)

    a = lire("idees")
    assert_empty a["idees"]
    assert_equal 0, a["total"]
    assert_empty a["filtres"]["categories"]
    assert_empty a["filtres"]["tags"]
    assert_empty lire("idees", q: "poda")["idees"]
    assert_empty lire("codes-promo")["codes"]
  end

  test "v1 : ?nouveau=1 ouvre le formulaire de création déplié" do
    get academio_ideas_path(nouveau: 1)
    assert_select "#academio-ideas-new[data-disclosure-open-value=true]"
    get academio_ideas_path
    assert_select "#academio-ideas-new[data-disclosure-open-value=false]"
    get academio_promo_codes_path(nouveau: 1)
    assert_select "#academio-promo-codes-new[data-disclosure-open-value=true]"
  end
end
