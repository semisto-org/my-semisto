require "test_helper"

# v2 : Semisto Experience dans l'Academy en React. Ce que lisent le calendrier
# (`GET /my/academy/experience`) et la page d'une date
# (`GET /my/academy/experience/:id`) ; même garde que l'écran v1 (le grant
# `academio` dans le hub courant), et rien d'un autre hub.
class ApiMyAcademyExperienceTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    travel_to Time.zone.local(2026, 10, 7, 10)
    @hub = hubs(:wallonie)
    @moi = users(:one)
    InterfaceGrant.find_or_create_by!(user: @moi, hub: @hub, interface: "academio") { |g| g.granted_by = @moi }
    @type = @hub.training_types.create!(name: "Semisto Experience", experience: true)
    @lieu = @hub.training_locations.create!(name: "Jardins d'ici")
    @mars = @hub.experience_slots.create!(training_type: @type, training_location: @lieu, date: Date.new(2027, 3, 13),
                                          start_time: "09:30", end_time: "15:30", theme: "Greffe")
    @avril = @hub.experience_slots.create!(training_type: @type, date: Date.new(2027, 4, 10), start_time: "10:00", end_time: "16:00")
    @nov = @hub.experience_slots.create!(training_type: @type, training_location: @lieu, date: Date.new(2026, 11, 14),
                                         start_time: "09:30", end_time: "15:30", status: "closed")
    @convention = @hub.experience_agreements.create!(body: "<p>Article 1</p>")
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  teardown { travel_back }

  def proposer(slot, titre, prenom:, montrer_email: false)
    contact = @hub.contacts.create!(kind: "person", first_name: prenom, last_name: "Exemple", email: "#{prenom.downcase}@exemple.org")
    formateur = ExperienceTrainer.for_contact!(hub: @hub, contact: contact)
    @hub.experience_proposals.create!(experience_slot: slot, experience_trainer: formateur, experience_agreement: @convention,
                                      agreement_accepted_at: Time.current, title: titre, summary: "Une journée au jardin.",
                                      program: "10h théorie, 11h pratique", max_participants: 14, billing_name: "#{prenom} Exemple",
                                      billing_number: "BE0000000000", show_email: montrer_email,
                                      planned_costs: [ { label: "Porte-greffes", amount_euros: "42,50" }, { label: "", amount_euros: "3" } ])
  end

  test "le calendrier : l'année d'office, les dates, leur état, les propositions à examiner, les volets" do
    proposer(@mars, "Greffer ses fruitiers", prenom: "Julie")
    proposer(@mars, "Tailler en hiver", prenom: "Hugo")
    get "/api/v1/my/academy/experience"
    assert_response :success
    e = JSON.parse(response.body)["academy_experience"]
    assert_equal 2026, e["annee"], "l'année de la prochaine date ouverte"
    assert_equal [ 2026, 2027 ], e["annees"]
    assert e["deuxiemes_samedis"]
    nov = e["dates"].sole
    assert_equal({ "date" => "2026-11-14", "etat" => "closed", "etat_libelle" => "Fermée", "lieu" => "Jardins d'ici", "date_limite" => nil },
                 nov.slice("date", "etat", "etat_libelle", "lieu", "date_limite"))
    assert_equal "/app/academy/experience/#{@nov.id}", nov["url"]
    assert_equal [ { "id" => @type.id, "nom" => "Semisto Experience" } ], e["types"]
    assert_equal({ "date" => "2027-01-09", "debut" => "09:30", "fin" => "15:30", "type_id" => @type.id, "lieu_id" => @lieu.id }, e["modele"],
                 "le prochain deuxième samedi libre et encore ouvrable, les heures de la dernière date, le lieu d'office")
    assert_equal "/app/academy/experience", e["volets"].first["url"]
    assert_equal "/app/academy/experience/formateurs", e["volets"].find { |v| v["cle"] == "trainers" }["url"]
    assert_equal "/academio/experience/messages", e["volets"].find { |v| v["cle"] == "conversations" }["url"], "les messages restent en v1"
    assert_equal "/app/academy/experience", e["sous_onglets"].find { |o| o["cle"] == "experience" }["url"]

    get "/api/v1/my/academy/experience", params: { year: 2027 }
    e = JSON.parse(response.body)["academy_experience"]
    assert_equal [ "2027-03-13", "2027-04-10" ], e["dates"].map { |d| d["date"] }
    mars = e["dates"].first
    assert_equal({ "etat" => "open", "theme" => "Greffe", "propositions" => 2, "date_limite" => "2026-12-13", "session" => nil },
                 mars.slice("etat", "theme", "propositions", "date_limite", "session"))
    assert_nil e["dates"].last["theme"]
    assert_nil e["dates"].last["lieu"]
  end

  test "une année illisible vaut l'année d'office" do
    get "/api/v1/my/academy/experience", params: { year: "abc" }
    assert_equal 2026, JSON.parse(response.body).dig("academy_experience", "annee")
  end

  test "la page d'une date : ses propositions, ce qu'on peut y faire, sa suppression impossible" do
    julie = proposer(@mars, "Greffer ses fruitiers", prenom: "Julie")
    hugo = proposer(@mars, "Tailler en hiver", prenom: "Hugo", montrer_email: true)
    get "/api/v1/my/academy/experience/#{@mars.id}"
    assert_response :success
    p = JSON.parse(response.body)["academy_experience_date"]
    assert_equal({ "date" => "2027-03-13", "etat" => "open", "theme" => "Greffe", "lieu_id" => @lieu.id, "type_id" => @type.id,
                   "date_limite" => "2026-12-13", "statut" => "open", "fermable" => true },
                 p["date"].slice("date", "etat", "theme", "lieu_id", "type_id", "date_limite", "statut", "fermable"))
    assert_equal false, p["supprimable"]
    assert_nil p["session"]
    a = p["propositions"].first
    assert_equal julie.id, a["id"]
    assert_equal "Julie EXEMPLE", a["formateur"]
    assert_equal({ "cle" => "none", "libelle" => "Pas encore membre" }, a["adhesion"])
    assert_equal "À examiner", a["statut_libelle"]
    assert_equal "email masqué", a["contact"], "l'email ne sort que si le formateur le montre"
    assert_equal "hugo@exemple.org", p["propositions"].last["contact"]
    assert_equal [ { "libelle" => "Porte-greffes", "montant_cents" => 4250 }, { "libelle" => "Frais", "montant_cents" => 300 } ], a["frais"]
    assert_equal 4550, a["frais_cents"]
    assert_equal 5000, a["prix_cents"]
    assert_equal "Facture", a["remuneration"]
    assert_equal [ "10h théorie, 11h pratique" ], a["details"].map { |d| d["texte"] }
    assert_match(/\AConvention v1 acceptée le /, a["convention"])
    assert_equal [ true, true, true ], a.values_at("minimum_reglable", "retenable", "declinable")
    assert_equal "/app/academy/experience?year=2027", p.dig("liens", "calendrier")

    # Retenir passe par la route existante : la date est attribuée, la session créée.
    post "/api/v1/academio/experience_proposals/#{hugo.id}/select", headers: ORIGINE, as: :json
    assert_response :success
    get "/api/v1/my/academy/experience/#{@mars.id}"
    p = JSON.parse(response.body)["academy_experience_date"]
    assert_equal "assigned", p.dig("date", "etat")
    assert_equal false, p.dig("date", "fermable")
    assert_equal "Tailler en hiver", p.dig("session", "nom")
    assert_match %r{\A/app/academy/sessions/\d+\z}, p.dig("session", "url")
    assert_equal({ "proposition_id" => hugo.id, "annulable" => true, "inscrits" => 0, "minimum" => 6, "sous_minimum" => true, "annulee_le" => nil },
                 p["session_retenue"].slice("proposition_id", "annulable", "inscrits", "minimum", "sous_minimum", "annulee_le"))
    assert_equal [ [ "declined", false, false ], [ "selected", false, false ] ],
                 p["propositions"].map { |x| [ x["statut"], x["retenable"], x["declinable"] ] }
  end

  test "une date sans proposition se supprime" do
    get "/api/v1/my/academy/experience/#{@avril.id}"
    assert JSON.parse(response.body).dig("academy_experience_date", "supprimable")
  end

  test "sans le grant academio : 403 sur les deux lectures" do
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "academio").delete_all
    get "/api/v1/my/academy/experience"
    assert_response :forbidden
    get "/api/v1/my/academy/experience/#{@mars.id}"
    assert_response :forbidden
  end

  test "isolation : les dates d'un autre hub ne se lisent pas" do
    ailleurs = hubs(:catalunya)
    type = ailleurs.training_types.create!(name: "Experiència", experience: true)
    sienne = ailleurs.experience_slots.create!(training_type: type, date: Date.new(2026, 11, 14), start_time: "09:30", end_time: "15:30")
    get "/api/v1/my/academy/experience/#{sienne.id}"
    assert_response :not_found
    get "/api/v1/my/academy/experience", params: { year: 2026 }
    assert_equal [ @nov.id ], JSON.parse(response.body).dig("academy_experience", "dates").map { |d| d["id"] }
  end
end
