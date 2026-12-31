require "test_helper"

# 2026-10-22 — Administratif › Catégories : l'utilisateur d'Administratif (grant
# `administratio`, pas forcément admin du hub) gère les catégories de dépenses
# et recettes, à l'écran comme à l'API.
class AdministratioFinanceCategoriesTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @member = users(:two) # simple membre de Wallonie, pas admin
    grant!(@member, :administratio, hub: @hub)
    @auth = bearer(@member, %w[administratio])
  end

  def bearer(user, scopes)
    token = ApiToken.create!(user: user, hub: @hub, name: "categories-#{SecureRandom.hex(3)}", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  def sign_in_member
    sign_in_as @member
    post switch_hub_path(@hub)
  end

  def expense!(category)
    Current.set(user: @member) do
      @hub.expenses.create!(name: "Terreau", amount_excl_vat_euros: "100", vat_rate: "21",
                            status: "processing", invoice_date: Date.new(2026, 3, 2), category: category)
    end
  end

  test "un membre d'Administratif ajoute, renomme, archive et supprime une catégorie" do
    sign_in_member
    # La page est en React ; ajouter, renommer, archiver et supprimer restent des gestes v1.
    # Ce que l'écran montre (actives, archivées, hors liste) est prouvé par
    # `api_my_administration_settings_test.rb`.
    get administratio_finance_categories_path
    assert_redirected_to "/app/administration/categories"

    post administratio_finance_categories_path, params: { finance_category: { label: "Matériel", kind: "expense" } }
    category = @hub.finance_categories.find_by!(label: "Matériel")
    record = expense!("Matériel")

    patch administratio_finance_category_path(category), params: { finance_category: { label: "Outillage", kind: "expense" } }
    assert_redirected_to administratio_finance_categories_path
    assert_match "1 pièce a suivi", flash[:notice]
    assert_equal "Outillage", record.reload.category

    patch administratio_finance_category_path(category), params: { finance_category: { enabled: false } }
    assert_not category.reload.enabled?
    assert_redirected_to administratio_finance_categories_path

    # Utilisée : la suppression demande une catégorie de remplacement.
    delete administratio_finance_category_path(category)
    assert FinanceCategory.exists?(category.id)
    assert_match "pièce", flash[:alert]

    target = @hub.add_finance_category!(label: "Fournitures", kind: "expense")
    delete administratio_finance_category_path(category), params: { replace_with: target.id }
    assert_not FinanceCategory.exists?(category.id)
    assert_equal "Fournitures", record.reload.category
  end

  test "les libellés hors liste s'ajoutent à la liste ou se rattachent" do
    sign_in_member
    target = @hub.add_finance_category!(label: "Fournitures", kind: "expense")
    a = expense!("Petit matos")
    expense!("Graines")

    post merge_administratio_finance_categories_path, params: { from: "Petit matos", into: target.id }
    assert_equal "Fournitures", a.reload.category

    post administratio_finance_categories_path, params: { finance_category: { label: "Graines", kind: "expense" } }
    assert @hub.finance_categories.exists?(label: "Graines")
  end

  test "l'ordre se change avec les flèches" do
    sign_in_member
    a = @hub.add_finance_category!(label: "A")
    b = @hub.add_finance_category!(label: "B")
    patch move_administratio_finance_category_path(b, direction: "up")
    assert_equal %w[B A], @hub.finance_categories.ordered.pluck(:label)
    assert a.reload.position > b.reload.position
  end

  test "la barre d'Administratif mène aux catégories, et sans grant on n'y entre pas" do
    sign_in_member
    get administratio_deadlines_path(ancienne: 1) # une page v1 encore servie, avec la barre
    assert_select "[data-testid=administratio-tab-finance_categories]"
    get administratio_finance_categories_path
    assert_redirected_to "/app/administration/categories"

    InterfaceGrant.where(user: @member, interface: "administratio").delete_all
    get administratio_finance_categories_path
    assert_redirected_to root_path, "sans grant : le refus de la lentille, jamais l'écran React"
  end

  test "la tuile des Paramètres du hub mène à React avec le grant, et reste sur la v1 pour un admin sans grant" do
    admin = users(:one)
    InterfaceGrant.where(user: admin, interface: "administratio").delete_all
    sign_in_as admin
    post switch_hub_path(@hub)
    get "/hub_settings?ancienne=1"
    assert_select "a[data-testid=hub-settings-finance-categories-link][href=?]", hub_settings_finance_categories_path

    grant!(admin, :administratio, hub: @hub)
    get "/hub_settings?ancienne=1"
    assert_select "a[data-testid=hub-settings-finance-categories-link][href='/app/administration/categories']"
  end

  test "l'API : lister avec l'usage, renommer (les pièces suivent), déplacer, supprimer" do
    category = @hub.add_finance_category!(label: "Matériel", kind: "expense")
    other = @hub.add_finance_category!(label: "Fournitures", kind: "expense")
    record = expense!("Matériel")
    expense!("Hors liste")

    get "/api/v1/administratio/categories", headers: @auth
    assert_response :success
    body = response.parsed_body
    assert_equal 1, body["finance_categories"].find { |c| c["label"] == "Matériel" }["expenses_count"]
    assert_equal [ "Hors liste" ], body["unlisted"].map { |u| u["label"] }

    patch "/api/v1/administratio/categories/#{category.id}", headers: @auth, as: :json, params: { label: "Outillage" }
    assert_response :success
    assert_equal 1, response.parsed_body["moved"]
    assert_equal "Outillage", record.reload.category

    patch "/api/v1/administratio/categories/#{other.id}/move", headers: @auth, as: :json, params: { direction: "up" }
    assert_equal %w[Fournitures Outillage], @hub.finance_categories.ordered.pluck(:label)

    delete "/api/v1/administratio/categories/#{category.id}", headers: @auth
    assert_response :unprocessable_content

    delete "/api/v1/administratio/categories/#{category.id}", headers: @auth, params: { replace_with: other.id }
    assert_response :success
    assert_equal "deleted", response.parsed_body["result"]
    assert_equal "Fournitures", record.reload.category

    post "/api/v1/administratio/categories/merge", headers: @auth, as: :json, params: { from: "Hors liste", into: other.id }
    assert_equal 1, response.parsed_body["moved"]
  end

  test "l'API refuse un jeton sans le scope administratio" do
    get "/api/v1/administratio/categories", headers: bearer(@member, %w[projecto])
    assert_response :forbidden
  end
end
