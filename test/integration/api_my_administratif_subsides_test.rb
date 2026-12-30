require "test_helper"

# v2 (A23) : les Subsides d'Administratif (`/api/v1/my/administration/subsidies`),
# pour l'écran React `/app/administration/subsidies`. Les chiffres sont ceux de la
# v1 (`Subsidy`), la garde aussi (lentille administratio, rien hors du hub) ;
# le montant accordé se lit strictement ; tranches et dépenses se relient et se
# détachent, même dans un exercice clôturé (le lien est analytique).
class ApiMyAdministratifSubsidesTest < ActionDispatch::IntegrationTest
  URL = "/api/v1/my/administration/subsidies".freeze
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    sign_in_as @user
    post switch_hub_path(@hub)
    @structure = Structure.default_for(@hub)
    @an = Date.current.year
    @tranche = @hub.revenues.create!(name: "Tranche SPW", amount_excl_vat_cents: 3_000_00, vat_rate: "exempt", legal_rubric: "subsides",
                                     status: "received", date: Date.new(@an, 2, 1), received_at: Date.new(@an, 2, 1), structure: @structure)
    @depense = @hub.expenses.create!(name: "Plants subsidiés", amount_excl_vat_cents: 1_200_00, vat_rate: "6", status: "paid",
                                     invoice_date: Date.new(@an, 1, 15), structure: @structure)
  end

  def subside(attrs = {})
    @hub.subsidies.create!({ structure: @structure, title: "Haies #{@an}", funder_name: "SPW", status: "granted", granted_cents: 5_000_00,
                             period_starts_on: Date.new(@an, 1, 1), period_ends_on: Date.new(@an, 12, 31), report_due_on: Date.new(@an + 1, 3, 31) }.merge(attrs))
  end

  def ecrire(methode, chemin, params = {})
    public_send(methode, chemin, params: params, as: :json, headers: ORIGINE)
    response.parsed_body
  end

  test "sans la lentille administratio : 403, rien d'écrit" do
    s = subside
    InterfaceGrant.where(user: @user).destroy_all
    get URL
    assert_response :forbidden
    assert_equal "insufficient_scope", response.parsed_body.dig("error", "code")
    ecrire(:post, "#{URL}/#{s.id}/records", sorte: "installments", ids: [ @tranche.id ])
    assert_response :forbidden
    assert_nil @tranche.reload.subsidy_id
  end

  test "la liste : les chiffres de la v1, une seule structure, les subsides accordés en cours" do
    s = subside
    @tranche.update!(subsidy: s)
    @depense.update!(subsidy: s)
    subside(title: "Demande en cours", status: "requested", granted_cents: 1_000_00)
    get URL
    assert_response :success
    v = response.parsed_body["administratif_subsides"]
    assert_equal @structure.id, v.dig("contexte", "structure", "id"), "la structure par défaut du hub"
    ligne = v["lignes"].find { |l| l["id"] == s.id }
    assert_equal [ 5_000_00, 3_000_00, 2_000_00, 1_200_00, 3_800_00 ],
                 ligne.values_at("granted_cents", "received_cents", "to_receive_cents", "justified_cents", "to_justify_cents")
    assert_equal({ "cle" => "granted", "libelle" => "Accordé" }, ligne["status"])
    assert_equal "later", ligne.dig("report", "etat")
    assert_equal({ "granted_cents" => 5_000_00, "received_cents" => 3_000_00, "to_receive_cents" => 2_000_00 }, v["en_cours"])
    assert_equal [ 2, 6_000_00 ], v["totaux"].values_at("nombre", "granted_cents")
    assert_equal "subsidies", v.dig("colonnes", "table")
    assert_equal %w[requested granted refused closed], v.dig("options", "statuts").map { |o| o["cle"] }

    autre = @hub.structures.create!(name: "Asso Exemple")
    get URL, params: { structure_id: autre.id }
    assert_empty response.parsed_body.dig("administratif_subsides", "lignes")
    assert response.parsed_body.dig("administratif_subsides", "vide").present?
  end

  # Règle portée de la v1 (`administratio_tableau_subsides_test.rb`, totaux en pied) : le pied additionne
  # l'accordé de TOUS les subsides (7 000), le « reste à recevoir » ne compte que les accordés (5 000),
  # et le bandeau « en cours » ne compte que les accordés (5 000).
  test "les totaux du pied : accordé de tous, reste à recevoir des seuls subsides accordés" do
    subside(title: "Haies 2026")
    subside(title: "Vergers", granted_cents: 2_000_00, status: "requested")
    get URL
    v = response.parsed_body["administratif_subsides"]
    assert_equal [ 2, 7_000_00, 5_000_00 ], v["totaux"].values_at("nombre", "granted_cents", "to_receive_cents")
    assert_equal 5_000_00, v.dig("en_cours", "granted_cents")
  end

  test "la fiche : tranches, dépenses et candidats de la structure ; 404 hors du hub" do
    s = subside
    @tranche.update!(subsidy: s)
    get "#{URL}/#{s.id}"
    f = response.parsed_body["subside"]
    assert_equal [ [ @tranche.id, true, true ] ], f["installments"].map { |t| t.values_at("id", "recue", "rubrique_subsides") }
    assert_equal [], f["expenses"]
    assert_includes f.dig("candidats", "expenses").map { |d| d["id"] }, @depense.id
    assert_not_includes f.dig("candidats", "installments").map { |t| t["id"] }, @tranche.id

    ailleurs = hubs(:catalunya).subsidies.create!(structure: structures(:catalunya_default), title: "Ailleurs")
    get "#{URL}/#{ailleurs.id}"
    assert_response :not_found
  end

  test "créer, modifier, supprimer : le formulaire v1, le montant lu strictement" do
    r = ecrire(:post, URL, title: " Haies #{@an} ", funder_name: "SPW", status: "granted", granted_euros: "5 000,50",
                           period_starts_on: "#{@an}-01-01", period_ends_on: "#{@an}-12-31")
    assert_response :created
    s = Subsidy.find(r.dig("subside", "id"))
    assert_equal [ "Haies #{@an}", 5_000_50, @structure ], [ s.title, s.granted_cents, s.structure ]
    assert_equal "Subside enregistré.", r["message"]

    %w[12,345 abc].each do |saisie|
      r = ecrire(:patch, "#{URL}/#{s.id}", granted_euros: saisie)
      assert_response :unprocessable_content
      assert r.dig("error", "champs", "granted_euros").present?, saisie
    end
    assert_equal 5_000_50, s.reload.granted_cents

    r = ecrire(:patch, "#{URL}/#{s.id}", title: "", period_ends_on: "#{@an - 1}-01-01")
    assert_response :unprocessable_content
    assert_equal [ "L'intitulé doit être rempli(e)" ], r.dig("error", "champs", "title")
    assert_match(/après le début de la période/, r.dig("error", "champs", "period_ends_on").first)

    r = ecrire(:patch, "#{URL}/#{s.id}", status: "closed", reported_on: "#{@an}-11-30", notes: "Rapport envoyé")
    assert_response :success
    assert_equal [ "closed", "done" ], [ r.dig("subside", "status", "cle"), r.dig("subside", "report", "etat") ]

    @tranche.update!(subsidy: s)
    ecrire(:delete, "#{URL}/#{s.id}")
    assert_response :success
    assert_not Subsidy.exists?(s.id)
    assert_nil @tranche.reload.subsidy_id, "la tranche reste en compta, sans subside"
  end

  test "rien d'un autre hub : structure, bailleur, projet, pôle" do
    autre = hubs(:catalunya)
    ecrire(:post, URL, title: "X", structure_id: structures(:catalunya_default).id)
    assert_response :not_found
    contact = autre.contacts.create!(kind: "organisation", organisation_name: "Bailleur ailleurs")
    ecrire(:post, URL, title: "X", funder_id: contact.id)
    assert_response :not_found
    assert_equal 0, @hub.subsidies.count
  end

  test "une cellule : la liste blanche v1, le montant strict, la date ISO" do
    s = subside
    r = ecrire(:patch, "#{URL}/#{s.id}/field", field: "granted", value: "6 000")
    assert_response :success
    assert_equal 6_000_00, r.dig("ligne", "granted_cents")
    r = ecrire(:patch, "#{URL}/#{s.id}/field", field: "granted", value: "6,005")
    assert_response :unprocessable_content
    assert_equal "granted", r.dig("error", "field")
    assert_equal 6_000_00, s.reload.granted_cents
    ecrire(:patch, "#{URL}/#{s.id}/field", field: "report_due_on", value: "31/03/2027")
    assert_response :unprocessable_content
    r = ecrire(:patch, "#{URL}/#{s.id}/field", field: "status", value: "requested")
    assert_equal "requested", r.dig("ligne", "status", "cle")
    ecrire(:patch, "#{URL}/#{s.id}/field", field: "notes", value: "x")
    assert_response :unprocessable_content
  end

  test "relier et détacher des pièces, même d'un exercice clôturé (le lien est analytique, comme en v1)" do
    s = subside
    ailleurs = @hub.structures.create!(name: "Asso Exemple")
    autre = @hub.expenses.create!(name: "Autre structure", amount_excl_vat_cents: 100_00, vat_rate: "21", status: "paid",
                                  invoice_date: Date.new(@an, 1, 20), structure: ailleurs)
    r = ecrire(:post, "#{URL}/#{s.id}/records", sorte: "expenses", ids: [ @depense.id, autre.id ])
    assert_response :success
    assert_equal "1 pièce reliée au subside.", r["message"]
    assert_equal [ @depense.id ], r.dig("subside", "expenses").map { |d| d["id"] }
    assert_nil autre.reload.subsidy_id, "une pièce d'une autre structure ne se relie pas"
    ecrire(:post, "#{URL}/#{s.id}/records", sorte: "installments", ids: [ @tranche.id ])
    assert_equal s.id, @tranche.reload.subsidy_id

    r = ecrire(:delete, "#{URL}/#{s.id}/records/expenses/#{@depense.id}")
    assert_response :success
    assert_equal "Pièce détachée du subside.", r["message"]
    assert_nil @depense.reload.subsidy_id
    ecrire(:delete, "#{URL}/#{s.id}/records/expenses/#{@depense.id}")
    assert_response :not_found

    passe = @an - 1
    vieille = @hub.revenues.create!(name: "Tranche passée", amount_excl_vat_cents: 500_00, vat_rate: "exempt", legal_rubric: "subsides",
                                    status: "received", date: Date.new(passe, 6, 1), received_at: Date.new(passe, 6, 1), structure: @structure, subsidy: s)
    @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(passe, 1, 1), ends_on: Date.new(passe, 12, 31)).update_column(:status, "closed")
    ecrire(:delete, "#{URL}/#{s.id}/records/installments/#{vieille.id}")
    assert_response :success
    assert_nil vieille.reload.subsidy_id
    r = ecrire(:post, "#{URL}/#{s.id}/records", sorte: "installments", ids: [ vieille.id ])
    assert_equal [ "1 pièce reliée au subside.", [] ], r.values_at("message", "refus")
  end

  test "Subsides figure dans la barre, en v2" do
    get URL
    entree = response.parsed_body.dig("administratif_subsides", "barre", "groupes").flat_map { |g| g["entrees"] }.find { |x| x["cle"] == "subsidies" }
    assert_match %r{\A/app/administration/subsidies\?}, entree["url"]
  end
end
