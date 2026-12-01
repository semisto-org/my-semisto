require "test_helper"

# Nurserio (P.3) — LA FEATURE : la vue « Préparation ». Picking list consolidée,
# agrégation EXACTE par espèce × contenant sur plusieurs commandes en préparation.
class NurserioPreparationTest < ActionDispatch::IntegrationTest
  include NurserioTestHelper

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "nurserio", hub: @hub)
    @site = create_site(hub: @hub, name: "Pépinière des 4 Sources")
    @date = Date.current + 3
    @g9 = create_container(hub: @hub, name: "Godet 9", short_name: "G9")
    @c13 = create_container(hub: @hub, name: "Conteneur 1.3", short_name: "C1.3")
    @amel = create_species(latin: "Amelanchier canadensis")
    @cory = create_species(latin: "Corylus avellana")
    @batch_amel = create_batch(hub: @hub, site: @site, species: @amel, container: @g9, available: 100)
    @batch_cory = create_batch(hub: @hub, site: @site, species: @cory, container: @c13, available: 100)
  end

  test "agrégation exacte espèce × contenant sur plusieurs commandes" do
    a = processing_order("Client A")
    add_line(a, @batch_amel, quantity: 12)
    add_line(a, @batch_cory, quantity: 3)
    b = processing_order("Client B")
    add_line(b, @batch_amel, quantity: 8) # même espèce × contenant que A

    get nurserio_preparation_path(site_id: @site.id, on: @date.to_s)
    assert_response :success
    assert_select "[data-testid=picking-list]"
    assert_select "[data-testid=picking-group]", count: 2       # 2 combinaisons espèce × contenant
    assert_select "[data-testid=picking-breakdown]", count: 3   # A×2 lignes + B×1
    assert_match "× 20", response.body                          # 12 + 8 consolidés
  end

  test "les commandes Nouvelles du périmètre sont signalées à traiter d'abord" do
    n = create_order(hub: @hub, site: @site, status: "new", desired_pickup_on: @date, customer_name: "À traiter")
    add_line(n, @batch_amel, quantity: 4)
    get nurserio_preparation_path(site_id: @site.id, on: @date.to_s)
    assert_select "[data-testid=preparation-new-first]"
    assert_match n.order_number, response.body
  end

  test "date par défaut = prochaine date de retrait avec des commandes" do
    o = processing_order("Client")
    add_line(o, @batch_amel, quantity: 2)
    get nurserio_preparation_path(site_id: @site.id) # sans on → défaut
    assert_response :success
    assert_select "[data-testid=picking-group]", count: 1
  end

  test "la feuille porte l'en-tête site + date" do
    o = processing_order("Client")
    add_line(o, @batch_amel, quantity: 2)
    get nurserio_preparation_path(site_id: @site.id, on: @date.to_s)
    assert_select "[data-testid=preparation-sheet-header]", text: /Pépinière des 4 Sources/
  end

  private

  def processing_order(name)
    create_order(hub: @hub, site: @site, status: "processing", desired_pickup_on: @date, customer_name: name)
  end
end
