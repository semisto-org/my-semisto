require "test_helper"

# v2 : l'Échéancier d'Administratif (`/api/v1/my/administration/deadlines`), pour
# l'écran React `/app/administration/deadlines`. Le calcul est celui de la v1
# (`AdministrativeCalendar`) ; la garde est celle de la v1 (lentille
# administratio dans le hub) ; les gestes sont ceux de l'écran v1 (fait, sans
# objet, écarter pour la structure, échéance propre, remettre à faire).
class ApiMyAdministratifEcheancierTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @membre = users(:two)
    @semisto = structures(:semisto_asbl)
    @yggdrasil = structures(:yggdrasil)
    [ @admin, @membre ].each { |u| InterfaceGrant.create!(user: u, interface: "administratio", hub: @hub) }
    @annee = Date.current.year
  end

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def lire(params = {})
    get "/api/v1/my/administration/deadlines", params: { structure_id: @semisto.id, fiscal_year: @annee }.merge(params)
    assert_response :success
    JSON.parse(response.body)["echeancier"]
  end

  def echeances(e) = e["mois"].flat_map { |m| m["echeances"] }
  def ligne(e, cle, periode = "") = echeances(e).find { |x| x["cle"] == cle && x["periode"] == periode }

  def ecrire(verbe, chemin, corps)
    send(verbe, "/api/v1/my/administration/deadlines#{chemin}", params: corps, as: :json, headers: ORIGINE)
    JSON.parse(response.body) if response.body.present?
  end

  test "sans la lentille administratio, rien" do
    InterfaceGrant.where(user: @membre).destroy_all
    connecter(@membre)
    get "/api/v1/my/administration/deadlines"
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
    ecrire(:post, "", { structure_id: @semisto.id, key: "client_listing", year: @annee, status: "done" })
    assert_response :forbidden
    assert_not AdministrativeDeadline.exists?
  end

  test "les obligations sont celles de la v1, mois par mois, la TVA seulement là où elle s'applique" do
    connecter(@membre)
    e = lire
    calendrier = AdministrativeCalendar.new(@semisto, @annee)
    assert_equal calendrier.items.map(&:id), echeances(e).map { |x| x["id"] }
    assert_equal calendrier.items.map { |i| i.state.to_s }, echeances(e).map { |x| x["etat"] }
    assert_equal 4, echeances(e).count { |x| x["cle"] == "vat_return" }
    assert_equal 1, echeances(e).count { |x| x["cle"] == "client_listing" }
    assert_equal 1, echeances(e).count { |x| x["cle"] == "general_assembly" }
    assert_equal({ "id" => @semisto.id, "nom" => @semisto.name }, e["structure"])
    assert_equal @annee, e["exercice"]["annee"]
    assert_equal @semisto.id, e.dig("contexte", "structure", "id")
    assert_equal @annee, e.dig("contexte", "exercice")
    assert_nil e["franchise"]
    c = calendrier.counts
    assert_equal [ c[:done], c[:open], c[:late], c[:not_applicable], calendrier.progress ],
                 e["compteurs"].values_at("faites", "a_faire", "en_retard", "sans_objet", "progression")
    t3 = ligne(e, "vat_return", "T3")
    assert_equal "Déclaration TVA #{VatReturn::Quarter.new(@annee, 3).label}", t3["titre"]
    assert_match %r{\A/app/administration/vat\?}, t3["lien"], "la TVA du trimestre s'ouvre dans l'écran v2"
    assert_includes t3["lien"], "quarter=#{@annee}-T3"
    assert t3["gestes"]["fait"]
    assert_not t3["gestes"]["ecarter"], "la déclaration TVA ne s'écarte pas"
    assert ligne(e, "patrimony_tax")["gestes"]["ecarter"]
    assert_equal e["mois"].map { |m| m["cle"] }, e["mois"].map { |m| m["cle"] }.uniq

    f = lire(structure_id: @yggdrasil.id)
    assert_match(/franchise de TVA/, f["franchise"])
    assert_empty echeances(f).select { |x| %w[vat_return client_listing].include?(x["cle"]) }
  end

  test "une structure d'un autre hub ne sélectionne rien ; une écriture vers elle, ou vers sa ligne, est un 404" do
    autre = structures(:catalunya_default)
    ligne_autre = AdministrativeDeadline.create!(hub: hubs(:catalunya), structure: autre, key: "custom", year: @annee, title: "Ailleurs", due_on: Date.new(@annee, 5, 1), status: "todo")
    connecter(@admin)
    e = lire(structure_id: autre.id)
    assert_equal @semisto.id, e["structure"]["id"], "la structure par défaut du hub"

    ecrire(:post, "", { structure_id: autre.id, key: "client_listing", year: @annee, status: "done" })
    assert_response :not_found
    ecrire(:patch, "/#{ligne_autre.id}", { status: "done" })
    assert_response :not_found
    ecrire(:delete, "/#{ligne_autre.id}", {})
    assert_response :not_found
    assert_equal "todo", ligne_autre.reload.status
  end

  test "fait, sans objet, remettre à faire : la même ligne, l'échéancier recalculé et le message de la v1" do
    connecter(@membre)
    r = ecrire(:post, "", { structure_id: @semisto.id, key: "client_listing", year: @annee, period: "", status: "done", done_on: "#{@annee + 1}-03-02", notes: "  Déposé sur Intervat  " })
    assert_response :created
    assert_equal "Échéance marquée faite.", r["message"]
    row = AdministrativeDeadline.find_by!(structure: @semisto, key: "client_listing", year: @annee)
    assert_equal [ "done", Date.new(@annee + 1, 3, 2), @membre, "Déposé sur Intervat" ], [ row.status, row.done_on, row.done_by, row.notes ]
    l = ligne(r["echeancier"], "client_listing")
    assert_equal [ "done", "manual", row.id, "Déposé sur Intervat" ], l.values_at("etat", "source", "ligne_id", "note")
    assert_match(/Coché le 02\/03\/#{@annee + 1} par/, l["provenance"])
    assert l["gestes"]["rouvrir"]
    assert_not l["gestes"]["fait"]

    r = ecrire(:post, "", { structure_id: @semisto.id, key: "client_listing", year: @annee, period: "", status: "not_applicable" })
    assert_response :success
    assert_equal 1, AdministrativeDeadline.where(structure: @semisto, key: "client_listing").count
    assert_equal [ "not_applicable", nil ], [ row.reload.status, row.done_on ]
    assert_equal "Déclaré sans objet", ligne(r["echeancier"], "client_listing")["provenance"]

    r = ecrire(:delete, "/#{row.id}", {})
    assert_response :success
    assert_equal "Échéance remise à faire.", r["message"]
    assert_not AdministrativeDeadline.exists?(row.id)
    assert_includes %w[todo soon late], ligne(r["echeancier"], "client_listing")["etat"]
  end

  test "écarter pour la structure : tous les exercices, et réactiver" do
    connecter(@admin)
    r = ecrire(:post, "", { structure_id: @semisto.id, key: "patrimony_tax", year: 0, period: "", status: "not_applicable", exercice: @annee })
    assert_response :created
    assert_equal "Cette obligation ne s'affichera plus pour la structure.", r["message"]
    assert_equal @annee, r["echeancier"]["exercice"]["annee"]
    assert_nil ligne(r["echeancier"], "patrimony_tax")
    exclusion = AdministrativeDeadline.find_by!(structure: @semisto, key: "patrimony_tax", year: 0)
    assert_equal [ { "cle" => "patrimony_tax", "libelle" => "Taxe sur le patrimoine", "ligne_id" => exclusion.id } ], r["echeancier"]["ecartees"]
    assert_nil ligne(lire(exercice: @annee - 1), "patrimony_tax")

    ecrire(:delete, "/#{exclusion.id}?exercice=#{@annee}", {})
    assert_response :success
    assert ligne(lire, "patrimony_tax")
  end

  test "une échéance propre : ajoutée, cochée, remise à faire, modifiée, supprimée ; refusée sans titre" do
    connecter(@membre)
    r = ecrire(:post, "", { structure_id: @semisto.id, key: "custom", year: @annee, title: "", due_on: "" })
    assert_response :unprocessable_content
    assert_equal "invalid", r.dig("error", "code")
    assert r.dig("error", "champs", "title").present?
    assert r.dig("error", "champs", "due_on").present?

    r = ecrire(:post, "", { structure_id: @semisto.id, key: "custom", year: @annee, title: "Déposer les statuts modifiés", due_on: "#{@annee}-05-15", notes: "Au greffe" })
    assert_response :created
    assert_equal "Échéance ajoutée.", r["message"]
    propre = AdministrativeDeadline.find_by!(structure: @semisto, key: "custom")
    l = echeances(r["echeancier"]).find { |x| x["id"] == "custom-#{propre.id}" }
    assert_equal [ "Déposer les statuts modifiés", "Au greffe", true, "#{@annee}-05-15" ], l.values_at("titre", "detail", "propre", "echeance")
    assert l["gestes"].values_at("fait", "modifier", "supprimer").all?

    r = ecrire(:patch, "/#{propre.id}", { status: "done", done_on: "#{@annee}-05-10" })
    assert_response :success
    assert_equal [ "done", @membre ], [ propre.reload.status, propre.done_by ]
    assert echeances(r["echeancier"]).find { |x| x["id"] == "custom-#{propre.id}" }["gestes"]["rouvrir"]

    ecrire(:patch, "/#{propre.id}", { status: "todo" })
    assert_equal [ "todo", nil ], [ propre.reload.status, propre.done_on ]

    ecrire(:patch, "/#{propre.id}", { title: "Statuts au greffe", due_on: "#{@annee}-06-01", key: "vat_return", year: 1999 })
    propre.reload
    assert_equal [ "Statuts au greffe", Date.new(@annee, 6, 1), "custom", @annee ], [ propre.title, propre.due_on, propre.key, propre.year ]

    r = ecrire(:delete, "/#{propre.id}", {})
    assert_equal "Échéance supprimée.", r["message"]
    assert_not AdministrativeDeadline.exists?(propre.id)
  end

  test "un état refusé par le modèle se dit en 422, rien n'est écrit" do
    connecter(@admin)
    r = ecrire(:post, "", { structure_id: @semisto.id, key: "client_listing", year: @annee, status: "todo" })
    assert_response :unprocessable_content
    assert r.dig("error", "messages").any?
    ecrire(:post, "", { structure_id: @semisto.id, key: "inventee", year: @annee, status: "done" })
    assert_response :unprocessable_content
    assert_not AdministrativeDeadline.exists?
  end

  test "l'échéancier figure dans la barre, en v2" do
    connecter(@admin)
    entree = lire["barre"]["groupes"].flat_map { |g| g["entrees"] }.find { |x| x["cle"] == "deadlines" }
    assert_match %r{\A/app/administration/deadlines\?}, entree["url"]
  end

  test "un exercice, un subside et le listing TVA s'ouvrent dans leur écran React" do
    fy = @hub.fiscal_years.create!(structure: @semisto, starts_on: Date.new(@annee, 1, 1), ends_on: Date.new(@annee, 12, 31))
    funder = @hub.contacts.create!(kind: "organisation", organisation_name: "Région wallonne (essai)")
    subsidy = @hub.subsidies.create!(structure: @semisto, funder: funder, title: "Biodiversité (essai)", status: "granted",
                                     granted_cents: 1_000_00, report_due_on: Date.new(@annee, 6, 30))
    connecter(@membre)
    e = lire

    exercice = Rack::Utils.parse_query(URI(ligne(e, "close_fiscal_year")["lien"]).query)
    assert_match %r{\A/app/administration/fiscal-years\?}, ligne(e, "close_fiscal_year")["lien"]
    assert_equal({ "record" => fy.id.to_s, "structure_id" => @semisto.id.to_s, "fiscal_year" => @annee.to_s }, exercice)
    %w[general_assembly accounts_filing].each do |cle|
      assert_equal ligne(e, "close_fiscal_year")["lien"], ligne(e, cle)["lien"], "#{cle} ouvre la fiche v2 de l'exercice"
    end

    s = ligne(e, "subsidy_report", "subsidy-#{subsidy.id}")
    assert_match %r{\A/app/administration/subsidies\?}, s["lien"]
    assert_equal({ "record" => subsidy.id.to_s, "structure_id" => @semisto.id.to_s, "fiscal_year" => @annee.to_s },
                 Rack::Utils.parse_query(URI(s["lien"]).query))

    assert_match %r{\A/app/administration/governance\?}, ligne(e, "ubo_confirmation")["lien"], "la gouvernance a son écran v2"
    assert_match %r{\A/app/administration/vat/listing\?}, ligne(e, "client_listing")["lien"], "le listing TVA a son écran React"
    assert_no_match %r{/administratio/}, ligne(e, "client_listing")["lien"]
  end
end
