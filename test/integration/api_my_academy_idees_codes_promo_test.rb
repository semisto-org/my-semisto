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

  test "idées : les plus récentes d'abord, aperçu des notes, liens React, onglets" do
    vieille = @hub.idea_notes.create!(title: "Visite d'une forêt comestible", content: "En mai, chez un voisin", category: "Visite", tags: %w[printemps])
    vieille.update_column(:updated_at, 2.days.ago)
    neuve = @hub.idea_notes.create!(title: "Atelier greffe", category: "Atelier", tags: %w[hiver arbres])

    a = lire("idees")
    assert_equal [ neuve.id, vieille.id ], a["idees"].map { |i| i["id"] }
    assert_equal 2, a["total"]
    visite = a["idees"].last
    assert_equal({ "id" => vieille.id, "titre" => "Visite d'une forêt comestible", "categorie" => "Visite", "tags" => %w[printemps],
                   "apercu" => "En mai, chez un voisin", "modifier" => "/app/academy/idees/#{vieille.id}" }, visite)
    assert_equal %w[Atelier Visite], a["filtres"]["categories"]
    assert_equal %w[arbres hiver printemps], a["filtres"]["tags"]
    assert_equal "/app/academy/idees/nouvelle", a["actions"]["nouvelle"]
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
    assert_equal "/app/academy/reglages/codes-promo/#{actif.id}", c["modifier"]
    v = a["codes"].last
    assert_equal [ "inactive", "Désactivé" ], v.values_at("etat", "etat_libelle")
    assert_nil v["validite"]
    assert_equal "Jamais utilisé", v["utilisations_libelle"]
    assert_equal %w[locations promo_codes gift_vouchers], a["sous_onglets"].map { |o| o["cle"] }
    assert_equal "/app/academy/reglages/codes-promo", a["sous_onglets"].find { |o| o["cle"] == "promo_codes" }["url"]
    assert_equal "/app/academy/reglages/codes-promo/nouveau", a["actions"]["nouveau"]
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

  # ── Le formulaire d'une idée (noter, modifier) ──────────────────────────

  def idee_json(chemin)
    get "/api/v1/my/academy/idees/#{chemin}"
    assert_response :success
    JSON.parse(response.body).fetch("academy_idee")
  end

  test "formulaire d'idée : une idée neuve est vide, avec ce que le carnet emploie déjà" do
    @hub.idea_notes.create!(title: "Atelier greffe", category: "Atelier", tags: %w[hiver arbres])
    f = idee_json("nouvelle")
    assert_nil f["idee"]
    assert_equal [ "Atelier" ], f["categories"]
    assert_equal %w[arbres hiver], f["tags_du_carnet"]
    assert_equal "/app/academy/idees", f["retour"]
    assert_equal "/app/academy/idees", f["onglets"].find { |o| o["cle"] == "ideas" }["url"]
  end

  test "formulaire d'idée : une idée d'avant l'éditeur riche reprend son texte brut en paragraphes, échappé" do
    idee = @hub.idea_notes.create!(title: "Idée", category: "Visite", tags: %w[mai], content: "Première ligne\nseconde <b>ligne</b>\n\nAutre paragraphe")
    f = idee_json(idee.id)["idee"]
    assert_equal [ idee.id, "Idée", "Visite", %w[mai], true ], f.values_at("id", "titre", "categorie", "tags", "notes_editable")
    assert_includes f["notes_source_html"], "<p>Première ligne<br>seconde &lt;b&gt;ligne&lt;/b&gt;</p>"
    assert_includes f["notes_source_html"], "<p>Autre paragraphe</p>"
  end

  test "formulaire d'idée : l'idée d'un autre hub n'existe pas, et sans le grant academio c'est 403" do
    ailleurs = hubs(:catalunya).idea_notes.create!(title: "Ailleurs")
    get "/api/v1/my/academy/idees/#{ailleurs.id}"
    assert_response :not_found
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "academio").delete_all
    %w[nouvelle 1].each do |fin|
      get "/api/v1/my/academy/idees/#{fin}"
      assert_response :forbidden
    end
  end

  # ── Le formulaire d'un code promo (créer, modifier) ──────────────────────

  def code_json(chemin)
    get "/api/v1/my/academy/codes-promo/#{chemin}"
    assert_response :success
    JSON.parse(response.body).fetch("academy_code_promo")
  end

  test "formulaire de code : un code neuf est vide ; les activités proposables sont les sessions actives du hub" do
    seance = activite!("Focus sur ton jardin-forêt")
    activite!("Ailleurs", hub: hubs(:catalunya))
    activite!("Modèle").update_column(:is_template, true)
    f = code_json("nouveau")
    assert_nil f["code"]
    assert_equal [ { "id" => seance.id, "nom" => "Focus sur ton jardin-forêt" } ], f["activites_proposables"]
    assert_equal "/app/academy/reglages/codes-promo", f["retour"]
    assert_equal %w[locations promo_codes gift_vouchers], f["sous_onglets"].map { |o| o["cle"] }
  end

  test "formulaire de code : les trois façons de réduire se relisent dans leur champ, en euros saisissables" do
    seance = activite!("Focus")
    prix = @hub.promo_codes.create!(code: "FOCUS790", discount_kind: "price", amount_cents: 79_000, activity_ids: [ seance.id ],
                                    starts_on: Date.new(2027, 3, 1), ends_on: Date.new(2027, 3, 31), max_uses: 10, label: "Anciens")
    retire = @hub.promo_codes.create!(code: "MOINS15", discount_kind: "amount", amount_cents: 1_550)
    pourcent = @hub.promo_codes.create!(code: "DIX", discount_kind: "percent", percent_off: 10, active: false)

    f = code_json(prix.id)
    assert_equal 0, f["utilisations"]
    assert_equal({ "id" => prix.id, "code" => "FOCUS790", "libelle" => "Anciens", "genre" => "price", "pourcentage" => "",
                   "montant_retire" => "", "prix_cible" => "790", "du" => "2027-03-01", "au" => "2027-03-31",
                   "max_utilisations" => "10", "actif" => true, "activites" => [ seance.id ], "supprimable" => true }, f["code"])
    assert_equal [ "15.50", "" ], code_json(retire.id)["code"].values_at("montant_retire", "prix_cible")
    assert_equal [ "10", false ], code_json(pourcent.id)["code"].values_at("pourcentage", "actif")
  end

  test "formulaire de code : un code déjà servi ne se supprime pas, un code d'un autre hub n'existe pas, sans grant c'est 403" do
    seance = activite!("Focus")
    code = @hub.promo_codes.create!(code: "SERVI", discount_kind: "percent", percent_off: 10, activity_ids: [ seance.id ])
    liste = seance.install_tool!(kind: "participant_list", name: "Participants", creator: @moi).root_recording
    cat = Recording.compose!(bucket: seance, creator: @moi, parent: liste, recordable: ParticipantCategory.new(label: "Participation", price_cents: 10_000)).recordable
    contact = @hub.contacts.people.create!(first_name: "Ana", last_name: "Lopez")
    Recording.compose!(bucket: seance, creator: @moi, parent: liste,
                       recordable: Participant.new(contact: contact, participant_category: cat, status: "registered", promo_code: code, discount_cents: 1_000))
    f = code_json(code.id)
    assert_equal [ false, 1 ], [ f["code"]["supprimable"], f["utilisations"] ]

    ailleurs = hubs(:catalunya).promo_codes.create!(code: "AILLEURS", discount_kind: "percent", percent_off: 10)
    get "/api/v1/my/academy/codes-promo/#{ailleurs.id}"
    assert_response :not_found

    InterfaceGrant.where(user: @moi, hub: @hub, interface: "academio").delete_all
    %w[nouveau 1].each do |fin|
      get "/api/v1/my/academy/codes-promo/#{fin}"
      assert_response :forbidden
    end
  end
end
