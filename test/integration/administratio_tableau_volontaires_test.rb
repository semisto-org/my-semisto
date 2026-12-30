require "test_helper"

# 2026-11-01 (Michael) — la liste nominative des volontaires « façon Airtable » :
# colonnes retenues par personne, kilomètres et montants en pied ; une personne
# s'ouvre dans le panneau latéral avec chacun de ses défraiements.
class AdministratioTableauVolontairesTest < ActionDispatch::IntegrationTest
  FRAME = { "Turbo-Frame" => "document_modal" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @year = Date.current.year
    @structure = Structure.default_for(@hub)
  end

  def forfait(nom, montant, jour)
    @hub.volunteer_allowances.create!(structure: @structure, volunteer_name: nom, on: Date.new(@year, 3, jour), days: 1, amount_cents: montant)
  end

  # L'écran est en React : la liste, ses totaux et le tiroir d'une personne se prouvent par
  # `api_my_administratif_volontaires_test.rb` (une ligne par personne, totaux, fiche).
  # Ici : le calcul du modèle derrière les totaux, et les colonnes retenues par personne.
  test "une rangée par personne, totaux du modèle, colonnes retenues" do
    forfait("Luc Exemple", 30_00, 1)
    forfait("Luc Exemple", 20_00, 2)
    forfait("Zoé Exemple", 25_00, 3)
    liste = VolontariatAnnuel.new(@hub, @year)
    assert_equal 2, liste.rows.size
    assert_equal 75_00, liste.total_cents
    get administratio_volunteers_path
    assert_redirected_to "/app/administration/volunteers?fiscal_year=#{@year}"

    patch administratio_table_columns_path("volunteers"), params: { order: %w[amount person], hidden: %w[person km] }, as: :json
    assert_response :no_content
    assert_equal %w[km], @user.reload.view_preference("administratio:columns:volunteers")["hidden"]
  end

  test "une personne s'ouvre dans le panneau ; hors panneau, la liste la rouvre, en React" do
    a = forfait("Luc Exemple", 30_00, 1)
    forfait("Luc Exemple", 20_00, 2)
    get administratio_volunteer_person_path(key: a.person_key), headers: FRAME
    assert_response :success
    assert_select "turbo-frame#document_modal [data-testid=volunteer-drawer] [data-testid=volunteer-facts]"
    assert_select "[data-testid=volunteer-payment]", 2

    get administratio_volunteer_person_path(key: a.person_key)
    assert_redirected_to administratio_volunteers_path(piece: a.person_key)
    follow_redirect!
    assert_redirected_to "/app/administration/volunteers?fiscal_year=#{@year}&person=#{CGI.escape(a.person_key)}"

    get administratio_volunteer_person_path(key: "user-0"), headers: FRAME
    assert_redirected_to administratio_volunteers_path
  end
end
