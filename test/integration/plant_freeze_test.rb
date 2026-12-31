require "test_helper"

# Refonte, étape 8 (Michael, 2026-10-18 : « On gèle la base de plantes ») — la
# base vit désormais dans Semisto Terranova. Ici : plus rien ne s'écrit, tout
# se lit encore, et chaque écran dit où elle est partie.
class PlantFreezeTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    grant!(@user, :planto, hub: @hub)
    @token = ApiToken.create!(user: @user, hub: nil, name: "planto", scopes: %w[planto])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
    @species = Plant::Species.create!(genus: Plant::Genus.create!(latin_name: "Asimina"), latin_name: "Asimina triloba")
  end

  test "la base est gelée" do
    assert Plant::FreezeSwitch.active?
  end

  test "l'API lit toujours, mais refuse toute écriture en donnant l'adresse de la base" do
    get "/api/v1/plant/species/#{@species.id}", headers: @auth
    assert_response :success

    patch "/api/v1/plant/species/#{@species.id}", params: { species: { latin_name: "Asimina autre" } }, headers: @auth, as: :json
    assert_response :forbidden
    error = JSON.parse(response.body)["error"]
    assert_equal "catalogue_gele", error["code"]
    assert_equal Plant::FreezeSwitch::DESIGNER_URL, error["designer_url"]
    assert_equal "Asimina triloba", @species.reload.latin_name

    post "/api/v1/plant/species", params: { species: { latin_name: "Nova specia" } }, headers: @auth, as: :json
    assert_response :forbidden
    assert_not Plant::Species.exists?(latin_name: "Nova specia")
  end

  test "Planto s'ouvre en lecture, avec le bandeau, et refuse l'édition même au grant planto" do
    sign_in_as @user
    post switch_hub_path(@hub)
    get planto_root_path
    assert_response :success
    assert_select "[data-testid=planto-gel] a[href=?]", Plant::FreezeSwitch::DESIGNER_URL

    get cell_planto_species_path(@species, field: "latin_name")
    assert_redirected_to planto_root_path
    assert_equal I18n.t("planto.gel.refus"), flash[:alert]
  end

  test "la base quitte le sélecteur et la barre du cadre ; son adresse reste" do
    sign_in_as @user
    post switch_hub_path(@hub)
    get root_path(ancienne: 1)
    assert_select "[data-testid=cadre-planto]", 0
    assert_select "[data-testid=cadre-database]", 0
    assert_not_includes Interface.accessible_for(@user), "planto"
    assert Interface.accessible?("planto", @user)
  end

  test "la base du portail porte le même bandeau" do
    member = members(:one_member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
    get "/my/database"
    assert_response :success
    assert_select "[data-testid=planto-gel]"
  end
end
