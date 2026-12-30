require "test_helper"

# v2 : les Volontaires d'Administratif (`/api/v1/my/administration/volunteers`),
# pour l'écran React `/app/administration/volunteers`. La liste est celle de la
# v1 (`VolontariatAnnuel`), la visibilité aussi (un membre ne voit que sa
# ligne), les plafonds légaux sont tenus par le modèle comme en v1, et les
# forfaits ne s'enregistrent et ne se retirent que par un admin du hub.
class ApiMyAdministratifVolontairesTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @membre = users(:two)
    [ @admin, @membre ].each { |u| InterfaceGrant.create!(user: u, interface: "administratio", hub: @hub) }
    Membership.find_by!(user: @admin, hub: @hub).update!(role: "admin")
    Membership.find_by!(user: @membre, hub: @hub).update_column(:role, "member")
    # Une année au barème (`BaremeVolontariat::FORFAITS`) : 44,02 € par jour, 1 760,83 € par an.
    @annee = 2026
    [ [ @admin, 2_100 ], [ @membre, 50 ] ].each do |user, km|
      claim = @hub.mileage_claims.create!(user: user, kilometers: km, period: "x")
      claim.update_columns(status: "paid", paid_on: Date.new(@annee, 2, 1))
    end
  end

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def lire(params = {})
    get "/api/v1/my/administration/volunteers", params: { fiscal_year: @annee }.merge(params)
    assert_response :success
    JSON.parse(response.body)["administratif_volontaires"]
  end

  def personne(cle)
    get "/api/v1/my/administration/volunteers/person", params: { key: cle, fiscal_year: @annee }
    JSON.parse(response.body)
  end

  def forfait(attrs)
    post "/api/v1/my/administration/volunteers/allowances", params: { on: "#{@annee}-03-01", days: 1 }.merge(attrs), as: :json, headers: ORIGINE
    JSON.parse(response.body)
  end

  test "sans la lentille administratio, rien" do
    InterfaceGrant.where(user: @membre).destroy_all
    connecter(@membre)
    get "/api/v1/my/administration/volunteers"
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  test "la liste et le barème sont ceux de la v1 ; un membre ne voit que sa ligne" do
    connecter(@admin)
    v = lire
    liste = VolontariatAnnuel.new(@hub, @annee)
    assert_equal liste.rows.map(&:key), v["lignes"].map { |l| l["cle"] }
    assert_equal [ liste.rows.size, liste.total_cents ], v["totaux"].values_at("personnes", "montant_cents")
    assert_equal 2_150, v["totaux"]["km"]
    assert_equal({ "jour_cents" => 4402, "an_cents" => 176_083, "an_majore_cents" => 323_391, "velo" => "0.37" }, v["bareme"]["forfait"])
    assert_equal 2_000, v["bareme"]["km_cumul_max"]
    assert_equal 4, v["obligations"].size
    assert_equal "volunteers", v["colonnes"]["table"]
    admin = v["lignes"].find { |l| l["cle"] == "user-#{@admin.id}" }
    assert_equal [ "km" ], admin["controles"].map { |c| c["cle"] }, "plus de 2 000 km : plus de forfait cette année"
    assert v["gestes"]["ajouter"]
    assert_includes v["formulaire"]["membres"].map { |m| m["id"] }, @membre.id
    assert_equal 4402, v["formulaire"]["jour_cents"]
    assert_equal @annee, v["contexte"]["exercice"]

    connecter(@membre)
    v = lire
    assert_equal [ "user-#{@membre.id}" ], v["lignes"].map { |l| l["cle"] }
    assert_not v["gestes"]["ajouter"]
    assert_nil v["formulaire"]
  end

  test "la fiche d'une personne : ses défraiements ; hors de sa vue, 404" do
    connecter(@admin)
    a = @hub.volunteer_allowances.create!(user: @membre, on: Date.new(@annee, 3, 1), days: 1, amount_euros: "40,00", purpose: "Plantation", created_by: @admin)
    f = personne("user-#{@membre.id}")["volontaire"]
    assert_equal [ @membre.full_name, @annee ], f.values_at("nom", "annee")
    assert_equal [ 2, 4000 ], [ f["paiements"].size, f["faits"]["forfait_cents"] ]
    p = f["paiements"].find { |x| x["regime"] == "forfait" }
    assert_equal [ a.id, true, "Plantation", 1, 4000 ], p.values_at("forfait_id", "retirable", "objet", "jours", "montant_cents")
    km = f["paiements"].find { |x| x["regime"] == "km" }
    assert_equal [ 50, false ], km.values_at("km", "retirable")

    personne("ext-inconnu")
    assert_response :not_found

    connecter(@membre)
    assert_equal false, personne("user-#{@membre.id}")["volontaire"]["paiements"].find { |x| x["regime"] == "forfait" }["retirable"]
    personne("user-#{@admin.id}")
    assert_response :not_found
  end

  test "un forfait : enregistré dans le barème, avec sa dépense ; retiré tant qu'il n'est pas payé" do
    connecter(@admin)
    r = forfait(user_id: @membre.id, amount_euros: "40,00", purpose: " Plantation ")
    assert_response :created
    a = VolunteerAllowance.find(r["forfait"]["id"])
    assert_equal [ 4000, "Plantation", @admin, "user-#{@membre.id}" ], [ a.amount_cents, a.purpose, a.created_by, r["forfait"]["cle"] ]
    assert_equal "ready_for_payment", a.expense.status
    assert_equal "Défraiement enregistré, sa dépense est prête au paiement.", r["message"]

    delete "/api/v1/my/administration/volunteers/allowances/#{a.id}", headers: ORIGINE
    assert_response :success
    assert_not VolunteerAllowance.exists?(a.id)

    b = @hub.volunteer_allowances.create!(user: @membre, on: Date.new(@annee, 4, 1), days: 1, amount_euros: "20", created_by: @admin)
    b.expense.update_columns(status: "paid")
    delete "/api/v1/my/administration/volunteers/allowances/#{b.id}", headers: ORIGINE
    assert_response :unprocessable_content
    assert_equal "allowance_paid", JSON.parse(response.body).dig("error", "code")
    assert VolunteerAllowance.exists?(b.id)
  end

  test "les plafonds légaux, exactement comme en v1 : par jour, par an, majoré, cumul avec les km" do
    connecter(@admin)
    r = forfait(volunteer_name: "Camille Exemple", amount_euros: "44,03")
    assert_response :unprocessable_content
    assert_match(/plafond journalier \(44,02 € pour ces jours\)/, r.dig("error", "champs", "amount_cents").first)

    assert_difference -> { VolunteerAllowance.count } do
      forfait(volunteer_name: "Camille Exemple", amount_euros: "88,04", days: 2)
    end
    @hub.volunteer_allowances.create!(volunteer_name: "Camille Exemple", on: Date.new(@annee, 5, 1), days: 40, amount_euros: "1 672,79", created_by: @admin)
    r = forfait(volunteer_name: "Camille Exemple", amount_euros: "0,01", on: "#{@annee}-06-01")
    assert_response :unprocessable_content
    assert_match(/au-delà du plafond de 1 760,83 €/, r.dig("error", "champs", "amount_cents").first)
    assert_difference -> { VolunteerAllowance.count } do
      forfait(volunteer_name: "Camille Exemple", amount_euros: "0,01", on: "#{@annee}-06-01", special_category: true)
    end

    r = forfait(user_id: @admin.id, amount_euros: "10")
    assert_response :unprocessable_content
    assert_match(/2100 km de frais réels/, r.dig("error", "messages").join)

    r = forfait(amount_euros: "10")
    assert_match(/Choisis un membre ou écris le nom du volontaire/, r.dig("error", "messages").join)
  end

  test "un montant qui ne se lit pas est refusé, jamais arrondi" do
    connecter(@admin)
    %w[44,025 abc].each do |saisie|
      r = forfait(volunteer_name: "Camille Exemple", amount_euros: saisie)
      assert_response :unprocessable_content
      assert r.dig("error", "champs", "amount_euros").present?, saisie
    end
    assert_equal 0, VolunteerAllowance.count
    assert_equal 4402, VolunteerAllowance.new(amount_euros: "44,02").amount_cents
    assert_equal 176_083, VolunteerAllowance.new(amount_euros: "1 760,83").amount_cents
  end

  test "écrire est réservé aux admins du hub ; rien hors du hub" do
    a = @hub.volunteer_allowances.create!(user: @membre, on: Date.new(@annee, 3, 1), days: 1, amount_euros: "10", created_by: @admin)
    connecter(@membre)
    forfait(user_id: @membre.id, amount_euros: "10")
    assert_response :forbidden
    assert_equal "forbidden", JSON.parse(response.body).dig("error", "code")
    delete "/api/v1/my/administration/volunteers/allowances/#{a.id}", headers: ORIGINE
    assert_response :forbidden

    connecter(@admin)
    autre_hub = hubs(:catalunya)
    forfait(volunteer_name: "X", amount_euros: "10", structure_id: structures(:catalunya_default).id)
    assert_response :not_found
    etranger = User.joins(:memberships).where(memberships: { hub_id: autre_hub.id }).where.not(id: @hub.users.select(:id)).first
    if etranger
      forfait(user_id: etranger.id, amount_euros: "10")
      assert_response :not_found
    end
    ailleurs = autre_hub.volunteer_allowances.create!(volunteer_name: "Ailleurs", on: Date.new(@annee, 3, 1), days: 1, amount_euros: "10")
    delete "/api/v1/my/administration/volunteers/allowances/#{ailleurs.id}", headers: ORIGINE
    assert_response :not_found
    assert VolunteerAllowance.exists?(ailleurs.id)
  end

  test "Volontaires figure dans la barre, en v2" do
    connecter(@admin)
    entree = lire["barre"]["groupes"].flat_map { |g| g["entrees"] }.find { |x| x["cle"] == "volunteers" }
    assert_match %r{\A/app/administration/volunteers\?}, entree["url"]
  end

  test "un exercice clôturé : ni forfait enregistré, ni forfait retiré, et le refus le dit" do
    passe = @annee - 1
    a = @hub.volunteer_allowances.create!(user: @membre, on: Date.new(passe, 3, 1), days: 1, amount_euros: "10", created_by: @admin)
    @hub.fiscal_years.create!(structure: Structure.default_for(@hub), starts_on: Date.new(passe, 1, 1), ends_on: Date.new(passe, 12, 31))
        .update_column(:status, "closed")
    connecter(@admin)
    assert_no_difference -> { VolunteerAllowance.count } do
      r = forfait(volunteer_name: "Camille Exemple", amount_euros: "10", on: "#{passe}-06-01")
      assert_response :unprocessable_content
      assert_equal "fiscal_year_closed", r.dig("error", "code")
      assert_match(/clôturé/, r.dig("error", "messages").join)
    end
    delete "/api/v1/my/administration/volunteers/allowances/#{a.id}", headers: ORIGINE
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", response.parsed_body.dig("error", "code")
    assert VolunteerAllowance.exists?(a.id)
    assert Expense.exists?(a.expense_id)
  end

  test "une personne extérieure est la même par son e-mail, sans égard à la casse" do
    connecter(@admin)
    forfait(volunteer_name: "Annie Exemple", volunteer_email: "ANNIE@exemple.org", amount_euros: "1 700", days: 40)
    assert_response :created
    assert_equal "annie@exemple.org", VolunteerAllowance.last.volunteer_email
    r = forfait(volunteer_name: "A. Exemple", volunteer_email: "annie@exemple.org", amount_euros: "100", days: 3, on: "#{@annee}-04-01")
    assert_response :unprocessable_content
    assert_match(/au-delà du plafond de 1 760,83 €/, r.dig("error", "champs", "amount_cents").first)
    @hub.volunteer_allowances.create!(volunteer_name: "Annie Exemple", volunteer_email: "Annie@Exemple.org", on: Date.new(@annee, 5, 1), days: 1, amount_euros: "10")
    assert_equal [ "ext-annie@exemple.org" ], lire["lignes"].map { |l| l["cle"] }.grep(/annie/)
  end
end
