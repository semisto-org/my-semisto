require "test_helper"

# Le calcul du prix d'une activité Academy (2026-11-04, Michael et Mohammad) :
# le modèle de coûts du type, le calcul de la session qu'il pré-remplit, et
# « Appliquer ce prix » qui remplit le tarif de base. Écran et API.
class PriceEstimateWebTest < ActionDispatch::IntegrationTest
  LINES = {
    "0" => { kind: "trainer", per: "session", label: "Animation", quantity: "2", unit_euros: "300" },
    "1" => { kind: "venue", per: "session", label: "Lieu", quantity: "1", unit_euros: "150" },
    "2" => { kind: "mileage", per: "session", label: "Déplacements", quantity: "120", unit_euros: "0.47" },
    "3" => { kind: "meals", per: "participant", label: "Repas", quantity: "1", unit_euros: "15" },
    "4" => { kind: "material", per: "participant", label: "Matériel", quantity: "1", unit_euros: "5" }
  }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.find_or_create_by!(user: @user, interface: "academio", hub: @hub) { |g| g.granted_by = @user }
    @type = @hub.training_types.create!(name: "Taille douce")
    @activity = Project.create!(hub: @hub, name: "Taille douce de mars", kind: "academy", creator: @user, training_type: @type)
    @activity.project_memberships.create!(user: @user)
    @activity.participant_list_root(creator: @user)
  end

  test "le modèle de coûts du type s'enregistre depuis sa fiche" do
    get edit_academio_type_path(@type)
    assert_response :success
    assert_select "[data-testid=type-cost-model] [data-testid=price-apply]", 0
    assert_select "[data-testid=type-cost-model] [data-per] [data-testid=price-line]", PriceEstimate::PRESETS.size

    patch academio_type_cost_model_path(@type), params: { price_estimate: { participants: "12", margin_percent: "30", lines: LINES } }
    assert_redirected_to edit_academio_type_path(@type, anchor: "price-calculator")
    model = @type.reload.cost_model
    assert_equal 12, model["participants"]
    assert_equal 5, model["lines"].size
    assert_equal 15_000, PriceEstimate.for_type(@type).price_incl_vat_cents
  end

  test "la page de l'activité mène au modèle de coûts, avec son prix" do
    get academio_activity_path(@type)
    assert_select "[data-testid=activity-cost-model][href=?]", edit_academio_type_path(@type, retour: "activite", anchor: "price-calculator")
    @type.save_cost_model!(participants: 12, margin_percent: 30, lines: LINES)
    get academio_activity_path(@type)
    assert_select "[data-testid=activity-cost-model]", text: /150,00/
    get edit_academio_type_path(@type)
    assert_select "[data-testid=jump-cost-model][href=?]", "#price-calculator"
  end

  test "la session part du modèle de son type, l'enregistre, applique le prix, puis repart du modèle" do
    @type.save_cost_model!(participants: 12, margin_percent: 30, lines: LINES)

    get edit_project_training_path(@activity)
    assert_response :success
    assert_select "[data-testid=session-price-calculator]" do
      assert_select "[data-testid=price-source]", text: /Taille douce/
      assert_select "[data-testid=price-incl]", text: /150,00/
      assert_select "[data-testid=price-break-even]", text: /8 inscrit·es/
      assert_select "[data-testid=price-common-pot]", 0, "sans date, aucune règle de pot commun ne s'applique encore"
    end
    assert @activity.reload.price_estimate.blank?

    patch project_training_price_estimate_path(@activity),
          params: { price_estimate: { participants: "10", margin_percent: "30", lines: LINES }, apply: "1" }
    assert_redirected_to edit_project_training_path(@activity, anchor: "price-calculator")
    @activity.reload
    assert_equal 10, @activity.price_estimate["participants"]
    assert_equal @activity.price_estimate_view.price_incl_vat_cents, @activity.base_tariff.price_cents
    assert_equal 21, @activity.vat_rate
    follow_redirect!
    assert_select "[data-testid=price-source]", text: /propre à cette session/
    assert_select "[data-testid=price-reset]"

    delete project_training_price_estimate_path(@activity)
    assert @activity.reload.price_estimate.blank?
    assert_equal "type", @activity.price_estimate_view.source
  end

  test "le prix pratiqué : le prix conseillé reste, le seuil suit, « Appliquer » le prend (2026-11-11)" do
    patch project_training_price_estimate_path(@activity),
          params: { price_estimate: { participants: "12", margin_percent: "30", practiced_price_euros: "180", lines: LINES } }
    follow_redirect!
    assert_select "[data-testid=session-price-calculator]" do
      assert_select "[data-testid=price-incl]", text: /150,00/
      assert_select "[data-testid=price-practiced-incl]", text: /180,00/
      assert_select "[data-testid=price-break-even-hint]", text: /prix pratiqué/
      assert_select "input[data-testid=price-practiced][value='180']"
    end
    post apply_project_training_price_estimate_path(@activity)
    assert_equal 18_000, @activity.reload.base_tariff.price_cents
  end

  test "sans coûts, appliquer ne touche pas au prix" do
    post apply_project_training_price_estimate_path(@activity)
    assert_redirected_to edit_project_training_path(@activity, anchor: "price-calculator")
    assert_equal I18n.t("price_estimate.flash.incomplete"), flash[:alert]
    assert_nil @activity.reload.base_tariff
  end

  test "un non-membre d'une session sur invitation ne voit ni n'écrit son calcul" do
    sign_in_as users(:two)
    post switch_hub_path(@hub)
    patch project_training_price_estimate_path(@activity), params: { price_estimate: { participants: "5", lines: LINES } }
    assert_response :not_found
    assert @activity.reload.price_estimate.blank?
  end

  test "API : lire, écrire, appliquer le calcul de la session ; lire et écrire le modèle du type" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "prix", scopes: %w[projecto academio])
    auth = { "Authorization" => "Bearer #{token.raw_token}" }

    patch "/api/v1/academio/types/#{@type.id}/cost_model", params: { participants: 12, margin_percent: 30, lines: LINES.values }, headers: auth, as: :json
    assert_response :success
    assert_equal 15_000, JSON.parse(response.body).dig("cost_model", "price_incl_vat_cents")
    get "/api/v1/academio/types/#{@type.id}/cost_model", headers: auth
    assert_equal 8, JSON.parse(response.body).dig("cost_model", "break_even_participants")

    get "/api/v1/projects/#{@activity.id}/training/price_estimate", headers: auth
    assert_response :success
    assert_equal "type", JSON.parse(response.body).dig("price_estimate", "source")

    patch "/api/v1/projects/#{@activity.id}/training/price_estimate", headers: auth, as: :json,
          params: { participants: 12, margin_percent: 30, lines: LINES.values + [ { kind: "lodging", per: "participant", quantity: 1, unit_cents: 3500 } ] }
    assert_response :success
    body = JSON.parse(response.body)["price_estimate"]
    assert_equal "session", body["source"]
    assert_equal 21_000, body["price_incl_vat_cents"]
    assert_equal 7, body["break_even_participants"]

    post "/api/v1/projects/#{@activity.id}/training/price_estimate/apply", headers: auth
    assert_response :success
    assert_equal 21_000, JSON.parse(response.body).dig("applied", "price_cents")
    assert_equal 21_000, @activity.reload.base_tariff.price_cents

    delete "/api/v1/projects/#{@activity.id}/training/price_estimate", headers: auth
    assert_equal "type", JSON.parse(response.body).dig("price_estimate", "source")
  end

  test "« Ajouter une activité » : TVA à 21 % et prix du modèle de coûts par défaut" do
    @type.save_cost_model!(participants: 12, margin_percent: 30, lines: LINES)
    get new_academio_activity_path(training_type_id: @type.id)
    assert_response :success
    assert_select "input[name='session[vat_rate]'][value=?]", "21"
    assert_select "[data-testid=new-session-price][value=?]", "150"
    assert_select "[data-testid=new-session-seats][value=?]", "12"
  end
end
