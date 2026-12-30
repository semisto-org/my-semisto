require "test_helper"

# v2 : le « Prix » d'une session (`GET /api/v1/my/academy/sessions/:id/pricing`), lu
# comme la section « Prix » de l'écran v1 `trainings#edit`, et la suppression
# d'un autre tarif (`DELETE /api/v1/participant_categories/:id`) avec la raison
# de l'écran. Ce que ce banc gèle :
# - la garde de l'onglet Réglages : membre du projet, jamais un autre hub ni une
#   session fermée, aucun grant academio, outil éteint = 404 ;
# - la matière : prix de base, acompte, TVA, intitulé, autres tarifs et pourquoi
#   chacun ne se supprime pas ;
# - les écritures passent par les portes existantes et se relisent ;
# - les liens qui menaient à la section v1 mènent à l'écran v2.
class ApiMyAcademyPrixTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:two)
    @autre = users(:one)
    memberships(:two_wallonie).update_column(:role, "member")
    @activity = Project.create!(hub: @hub, name: "CFC 2027", kind: "academy", academy_status: "planned",
                                registration_mode: "closed", creator: @moi, access: "invite_only")
    @activity.project_memberships.create!(user: @moi)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @moi).root_recording
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def lire(id = @list.id)
    get "/api/v1/my/academy/sessions/#{id}/pricing"
    assert_response :success
    JSON.parse(response.body)["academy_session_prix"]
  end

  def tarif!(label, euros, deposit: nil, quota: nil)
    ParticipantCategory.add_to!(@list, creator: @moi, attributes: { label: label, price_euros: euros, deposit_euros: deposit, quota: quota })
  end

  test "sans prix : rien, et l'intitulé par défaut" do
    r = lire
    assert_equal @activity.id, r["projet_id"]
    assert_nil r["base"]
    assert_equal [], r["autres_tarifs"]
    assert_equal "Participation", r["libelle_defaut"]
    assert_equal [], r["packs"]
    assert_equal [], r["tarifs_pack"]
    assert_equal "/app/academy/sessions/#{@list.id}/settings", r.dig("entete", "reglages")
  end

  test "le prix de base se pose et se corrige par PATCH /projects/:id/training, puis se relit" do
    patch "/api/v1/projects/#{@activity.id}/training", headers: ORIGINE, as: :json,
          params: { price_euros: "250", deposit_euros: "50", price_label: "", vat_rate: "21" }
    assert_response :success
    r = lire
    assert_equal({ "libelle" => "Participation", "prix_cents" => 25_000, "acompte_cents" => 5_000 }, r["base"].except("id"))
    assert_in_delta 21.0, r["tva"]

    patch "/api/v1/projects/#{@activity.id}/training", headers: ORIGINE, as: :json,
          params: { price_euros: "260.5", deposit_euros: "", price_label: "Adulte" }
    assert_response :success
    assert_equal({ "libelle" => "Adulte", "prix_cents" => 26_050, "acompte_cents" => 0 }, lire["base"].except("id"))
  end

  test "une TVA vidée vaut 0, jamais une erreur serveur ; une session neuve lit 0" do
    assert_equal 0.0, lire["tva"]
    patch "/api/v1/projects/#{@activity.id}/training", headers: ORIGINE, as: :json,
          params: { price_euros: "100", deposit_euros: "", vat_rate: "21", price_label: "" }
    assert_response :success
    patch "/api/v1/projects/#{@activity.id}/training", headers: ORIGINE, as: :json,
          params: { price_euros: "100", deposit_euros: "", vat_rate: "", price_label: "" }
    assert_response :success
    assert_equal 0, @activity.reload.vat_rate
    assert_equal 0.0, lire["tva"]
  end

  test "les autres tarifs : ajout, correction, et pourquoi chacun ne se supprime pas" do
    tarif!("Adulte", 250)
    post "/api/v1/participant_lists/#{@list.id}/participant_categories", headers: ORIGINE, as: :json,
         params: { label: "Enfant", price_euros: "120", deposit_euros: "30", quota: "4" }
    assert_response :created
    child = JSON.parse(response.body).dig("participant_category", "recording_id")

    r = lire
    assert_equal "Adulte", r.dig("base", "libelle")
    assert_equal [ { "id" => child, "libelle" => "Enfant", "prix_cents" => 12_000, "acompte_cents" => 3_000, "quota" => 4, "suppression" => nil } ],
                 r["autres_tarifs"]

    patch "/api/v1/participant_categories/#{child}", headers: ORIGINE, as: :json, params: { label: "Enfant (−12 ans)", quota: "" }
    assert_response :success
    assert_equal [ "Enfant (−12 ans)", nil, 3_000 ], lire["autres_tarifs"].first.values_at("libelle", "quota", "acompte_cents")

    contact = Contact.create!(hub: @hub, kind: "person", first_name: "Jeanne", last_name: "Exemple", email: "jeanne@exemple.org")
    registered = Recording.compose!(bucket: @activity, creator: @moi, parent: @list,
                                 recordable: Participant.new(contact_id: contact.id, status: "registered", source: "manual",
                                                             participant_category_id: Recording.find(child).recordable_id),
                                 title: "Jeanne")
    assert_equal "Utilisé par 1 inscription : impossible à supprimer.", lire["autres_tarifs"].first["suppression"]
    delete "/api/v1/participant_categories/#{child}", headers: ORIGINE
    assert_response :unprocessable_content
    assert_equal({ "code" => "tariff_not_removable", "reason" => "registrations", "count" => 1,
                   "message" => "Le tarif « Enfant (−12 ans) » est utilisé par 1 inscription : il ne peut pas être supprimé." },
                 JSON.parse(response.body)["error"])

    base = lire.dig("base", "id")
    delete "/api/v1/participant_categories/#{base}", headers: ORIGINE
    assert_response :unprocessable_content
    assert_equal "base", JSON.parse(response.body).dig("error", "reason")

    registered.recordable.update!(participant_category_id: Recording.find(base).recordable_id)
    assert_nil lire["autres_tarifs"].first["suppression"]
    delete "/api/v1/participant_categories/#{child}", headers: ORIGINE
    assert_response :success
    assert_equal "Tarif « Enfant (−12 ans) » supprimé (il est dans la corbeille du projet).", JSON.parse(response.body)["message"]
    assert_equal "trashed", Recording.find(child).status
    assert_equal [], lire["autres_tarifs"]
  end

  test "un tarif dans un pack ne se supprime pas" do
    tarif!("Adulte", 250)
    child = tarif!("Enfant", 120)
    pack = TrainingPack.add_to!(@list, creator: @moi, attributes: { name: "Famille", price_euros: 300 })
    pack.recordable.update_from!({}, items: { child.recordable_id.to_s => 1 })
    r = lire
    assert_equal [ "Famille" ], r["packs"].map { |p| p["nom"] }
    assert_equal "Fait partie de 1 pack : retire-le d'abord du pack.", r["autres_tarifs"].first["suppression"]
    delete "/api/v1/participant_categories/#{child.id}", headers: ORIGINE
    assert_response :unprocessable_content
    assert_equal [ "packs", 1 ], JSON.parse(response.body)["error"].values_at("reason", "count")
  end

  test "les liens qui menaient à la section v1 mènent à l'écran v2" do
    get "/api/v1/my/academy/sessions/#{@list.id}/settings"
    assert_equal "/app/academy/sessions/#{@list.id}/pricing", JSON.parse(response.body).dig("academy_session_reglages", "prix", "modifier")
    get "/api/v1/my/academy/sessions/#{@list.id}"
    assert_equal "/app/academy/sessions/#{@list.id}/pricing", JSON.parse(response.body).dig("academy_session", "prix", "modifier")
  end

  test "une session fermée, un autre hub, une liste qui n'est pas Academy, un outil éteint : 404 ; un tarif d'ailleurs aussi" do
    Current.set(session: nil, user: @autre) do
      closed = Project.create!(hub: @hub, name: "Fermée", kind: "academy", academy_status: "planned", registration_mode: "closed",
                               creator: @autre, access: "invite_only")
      closed.project_memberships.create!(user: @autre)
      @fermee = closed.install_tool!(kind: "participant_list", name: "P", creator: @autre).root_recording
      @tarif_ferme = ParticipantCategory.add_to!(@fermee, creator: @autre, attributes: { label: "A", price_euros: 1 })
      @autre_tarif_ferme = ParticipantCategory.add_to!(@fermee, creator: @autre, attributes: { label: "B", price_euros: 1 })
      elsewhere = Project.create!(hub: hubs(:catalunya), name: "Ailleurs", kind: "academy", academy_status: "planned",
                                 registration_mode: "closed", creator: @autre, access: "invite_only")
      elsewhere.project_memberships.create!(user: @autre)
      @ailleurs = elsewhere.install_tool!(kind: "participant_list", name: "P", creator: @autre).root_recording
      circle = Project.create!(hub: @hub, name: "Cercle", kind: "circle", creator: @autre)
      circle.project_memberships.create!(user: @autre)
      circle.project_memberships.create!(user: @moi)
      @cercle = circle.install_tool!(kind: "participant_list", name: "P", creator: @autre).root_recording
    end
    [ @fermee, @ailleurs, @cercle ].each do |l|
      get "/api/v1/my/academy/sessions/#{l.id}/pricing"
      assert_response :not_found
    end
    delete "/api/v1/participant_categories/#{@autre_tarif_ferme.id}", headers: ORIGINE
    assert_response :not_found
    assert_equal "active", @autre_tarif_ferme.reload.status

    assert_not InterfaceGrant.exists?(user: @moi, hub: @hub, interface: "academio")
    lire
    @hub.update!(disabled_tools: [ "participant_list" ])
    get "/api/v1/my/academy/sessions/#{@list.id}/pricing"
    assert_response :not_found
  end

  test "les packs : créer avec le nombre de personnes, lire l'économie, corriger, sélectionner, supprimer" do
    base = tarif!("Participation", 980)
    [ [ "2" ], { base.recordable_id.to_s => "1,5" } ].each do |items|
      post "/api/v1/participant_lists/#{@list.id}/training_packs", headers: ORIGINE, as: :json,
           params: { name: "Cassé", price_euros: "10", items: items }
      assert_response :unprocessable_content, items.inspect
      assert_equal "items_invalid", JSON.parse(response.body).dig("error", "code")
    end
    assert_equal 0, TrainingPack.where(name: "Cassé").count

    post "/api/v1/participant_lists/#{@list.id}/training_packs", headers: ORIGINE, as: :json,
         params: { name: "Duo", price_euros: "1700", deposit_euros: "300", items: { base.recordable_id.to_s => 2 } }
    assert_response :created
    duo = JSON.parse(response.body).dig("training_pack", "recording_id")

    r = lire
    assert_equal [ { "categorie_id" => base.recordable_id, "libelle" => "Participation", "prix_cents" => 98_000 } ], r["tarifs_pack"]
    p = r["packs"].sole
    assert_equal [ duo, "Duo", 170_000, 30_000, 26_000, 196_000, 2, 0, 0, [] ],
                 p.values_at("id", "nom", "prix_cents", "acompte_cents", "economie_cents", "au_lieu_de_cents", "places", "ventes", "recette_cents", "selections")
    assert_equal [ { "categorie_id" => base.recordable_id, "libelle" => "Participation", "quantite" => 2 } ], p["composition"]

    patch "/api/v1/participant_lists/#{@list.id}/training_packs/#{duo}", headers: ORIGINE, as: :json,
          params: { name: "Trio", price_euros: "2500", items: { base.recordable_id.to_s => 3 } }
    assert_response :success
    assert_equal [ "Trio", 3, 30_000 ], lire["packs"].sole.values_at("nom", "places", "acompte_cents")

    contact = Contact.create!(hub: @hub, kind: "person", first_name: "Jeanne", last_name: "Exemple", email: "jeanne@exemple.org")
    registered = Recording.compose!(bucket: @activity, creator: @moi, parent: @list,
                                 recordable: Participant.new(contact_id: contact.id, status: "registered", source: "manual"), title: "Jeanne")
    assert_equal [ { "id" => registered.id, "nom" => contact.display_name } ], lire["participants"]
    post "/api/v1/participant_lists/#{@list.id}/training_packs/#{duo}/selections", headers: ORIGINE, as: :json, params: { participant_id: registered.id }
    assert_response :created
    selection = JSON.parse(response.body).dig("registration_pack", "id")
    p = lire["packs"].sole
    assert_equal [ 1, 250_000, [ { "id" => selection, "nom" => contact.display_name } ] ], p.values_at("ventes", "recette_cents", "selections")

    post "/api/v1/participant_lists/#{@list.id}/training_packs/#{duo}/selections", headers: ORIGINE, as: :json, params: { participant_id: registered.id }
    assert_response :unprocessable_content

    delete "/api/v1/participant_lists/#{@list.id}/training_packs/#{duo}/selections/#{selection}", headers: ORIGINE
    assert_response :success
    assert_equal [], lire["packs"].sole["selections"]

    delete "/api/v1/participant_lists/#{@list.id}/training_packs/#{duo}", headers: ORIGINE
    assert_response :success
    assert_equal "trashed", Recording.find(duo).status
    assert_equal [], lire["packs"]
  end

  test "un pack ou un participant d'une autre session : 404" do
    tarif!("Participation", 100)
    pack = TrainingPack.add_to!(@list, creator: @moi, attributes: { name: "Duo", price_euros: 150 })
    other = Project.create!(hub: @hub, name: "Autre", kind: "academy", academy_status: "planned", registration_mode: "closed",
                            creator: @moi, access: "invite_only")
    other.project_memberships.create!(user: @moi)
    other_list = other.install_tool!(kind: "participant_list", name: "P", creator: @moi).root_recording
    contact = Contact.create!(hub: @hub, kind: "person", first_name: "Noé", last_name: "Exemple", email: "noe@exemple.org")
    elsewhere = Recording.compose!(bucket: other, creator: @moi, parent: other_list,
                                  recordable: Participant.new(contact_id: contact.id, status: "registered", source: "manual"), title: "Noé")
    post "/api/v1/participant_lists/#{@list.id}/training_packs/#{pack.id}/selections", headers: ORIGINE, as: :json, params: { participant_id: elsewhere.id }
    assert_response :not_found
    delete "/api/v1/participant_lists/#{other_list.id}/training_packs/#{pack.id}", headers: ORIGINE
    assert_response :not_found
    assert_equal "active", pack.reload.status
  end

  test "le calcul du prix : vierge, puis du modèle du type, enregistré, appliqué au prix de base, et l'on repart du modèle" do
    c = lire["calcul"]
    assert_equal "blank", c.dig("estimation", "source")
    assert_equal PriceEstimate::PRESETS.size, c.dig("estimation", "lines").size
    assert_not c["repartir"]
    assert_nil c["taux_pot_commun"]
    assert_equal({ "libelle" => "Animation", "unite" => "jours" }, c.dig("genres", "trainer"))
    assert_equal({ "libelle" => "Autre coût", "unite" => "×" }, c.dig("genres", "other"))

    type = @hub.training_types.create!(name: "Taille douce")
    rows = [ { kind: "trainer", per: "session", label: "Animation", quantity: "2", unit_euros: "300" },
               { kind: "venue", per: "session", label: "Lieu", quantity: "1", unit_euros: "150" },
               { kind: "mileage", per: "session", label: "Déplacements", quantity: "120", unit_euros: "0.47" },
               { kind: "meals", per: "participant", label: "Repas", quantity: "1", unit_euros: "15" },
               { kind: "material", per: "participant", label: "Matériel", quantity: "1", unit_euros: "5" } ]
    type.save_cost_model!(participants: 12, margin_percent: 30, lines: rows)
    @activity.update!(training_type: type)
    c = lire["calcul"]
    assert_equal "type", c.dig("estimation", "source")
    assert_match(/Taille douce/, c["source"])
    assert_equal [ 15_000, 8 ], c["estimation"].values_at("price_incl_vat_cents", "break_even_participants")

    patch "/api/v1/projects/#{@activity.id}/training/price_estimate", headers: ORIGINE, as: :json,
          params: { participants: 10, margin_percent: 30, practiced_price_euros: "", lines: rows }
    assert_response :success
    c = lire["calcul"]
    assert_equal [ "session", 10 ], [ c.dig("estimation", "source"), c.dig("estimation", "participants") ]
    assert c["repartir"]

    post "/api/v1/projects/#{@activity.id}/training/price_estimate/apply", headers: ORIGINE
    assert_response :success
    assert_equal c.dig("estimation", "price_incl_vat_cents"), lire.dig("base", "prix_cents")

    delete "/api/v1/projects/#{@activity.id}/training/price_estimate", headers: ORIGINE
    assert_response :success
    assert_equal "type", lire.dig("calcul", "estimation", "source")
  end
end
