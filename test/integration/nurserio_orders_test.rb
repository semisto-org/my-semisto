require "test_helper"

# Nurserio (P.3) — app interne pépinière : garde d'accès (grant), la file (filtres,
# tri par date de retrait, recherche, badges) et les transitions via l'UI, dont la
# réservation partielle rendue visible.
class NurserioOrdersTest < ActionDispatch::IntegrationTest
  include NurserioTestHelper

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "nurserio", hub: @hub)
    @site = create_site(hub: @hub, name: "Pépinière des 4 Sources")
  end

  test "sans grant nurserio → refus (redirigé hors de l'app)" do
    InterfaceGrant.where(user: @user, interface: "nurserio").destroy_all
    get nurserio_orders_path
    assert_redirected_to root_path
  end

  test "la file rend l'en-tête, les compteurs et le tableau" do
    order = create_order(hub: @hub, site: @site, desired_pickup_on: Date.current)
    add_line(order, create_batch(hub: @hub, site: @site, available: 5), quantity: 2)
    get nurserio_orders_path
    assert_response :success
    assert_select "[data-testid=status-filter]"
    assert_select "[data-testid=nurserio-tab-orders][aria-current=page]"
    assert_match order.order_number, response.body
  end

  test "défaut = Nouvelles ; le filtre par statut masque les autres" do
    new_order = create_order(hub: @hub, site: @site, customer_name: "Nouvelle Cliente")
    prep = create_order(hub: @hub, site: @site, customer_name: "En Prépa", status: "processing")
    get nurserio_orders_path # défaut new
    assert_match "Nouvelle Cliente", response.body
    assert_no_match "En Prépa", response.body
    get nurserio_orders_path(status: "processing")
    assert_match "En Prépa", response.body
    assert_no_match "Nouvelle Cliente", response.body
    get nurserio_orders_path(status: "all")
    assert_match "Nouvelle Cliente", response.body
    assert_match "En Prépa", response.body
  end

  test "tri par date de retrait puis created_at" do
    late  = create_order(hub: @hub, site: @site, customer_name: "Tardive", desired_pickup_on: Date.current + 10)
    soon  = create_order(hub: @hub, site: @site, customer_name: "Proche", desired_pickup_on: Date.current + 1)
    get nurserio_orders_path(status: "all")
    assert_operator response.body.index("Proche"), :<, response.body.index("Tardive")
  end

  test "recherche par n° et par nom de client" do
    alice = create_order(hub: @hub, site: @site, customer_name: "Alice Martin", status: "new")
    _bob  = create_order(hub: @hub, site: @site, customer_name: "Bob Durand", status: "new")
    get nurserio_orders_path(q: "Alice")
    assert_match "Alice Martin", response.body
    assert_no_match "Bob Durand", response.body
    get nurserio_orders_path(q: alice.order_number)
    assert_match "Alice Martin", response.body
  end

  test "filtre par site de retrait" do
    other_site = create_site(hub: @hub, name: "Autre pépinière")
    here  = create_order(hub: @hub, site: @site, customer_name: "Ici")
    _away = create_order(hub: @hub, site: other_site, customer_name: "Ailleurs")
    get nurserio_orders_path(status: "all", site_id: @site.id)
    assert_match "Ici", response.body
    assert_no_match "Ailleurs", response.body
  end

  test "badge Multi quand une commande a des lignes multi-sites" do
    other_site = create_site(hub: @hub, name: "Deuxième site")
    order = create_order(hub: @hub, site: @site, status: "new")
    add_line(order, create_batch(hub: @hub, site: @site, available: 5), quantity: 1)
    add_line(order, create_batch(hub: @hub, site: other_site, available: 5), quantity: 1)
    get nurserio_orders_path
    assert_select "[data-testid=multi-badge]"
  end

  test "Traiter réserve le stock (new → processing)" do
    order = create_order(hub: @hub, site: @site, status: "new")
    batch = create_batch(hub: @hub, site: @site, available: 10)
    add_line(order, batch, quantity: 3)
    post process_order_nurserio_order_path(order)
    assert_redirected_to nurserio_order_path(order)
    assert_equal "processing", order.reload.status
    assert_equal 7, batch.reload.available_quantity
    assert_equal 3, batch.reserved_quantity
  end

  test "réservation partielle : bandeau explicite au détail (jamais silencieux)" do
    order = create_order(hub: @hub, site: @site, status: "new")
    batch = create_batch(hub: @hub, site: @site, available: 2)
    add_line(order, batch, quantity: 5) # 5 demandés, 2 dispo → non servable
    post process_order_nurserio_order_path(order)
    assert_equal "processing", order.reload.status
    assert_equal 0, order.order_lines.first.reserved_quantity
    get nurserio_order_path(order)
    assert_response :success
    assert_select "[data-testid=unservable-banner]"
    assert_select "[data-testid=unservable-line]", count: 1
    assert_match "demandé 5", response.body
  end

  test "cycle complet des transitions via l'UI" do
    order = create_order(hub: @hub, site: @site, status: "new")
    add_line(order, create_batch(hub: @hub, site: @site, available: 10), quantity: 2)
    post process_order_nurserio_order_path(order)
    assert_equal "processing", order.reload.status
    post ready_nurserio_order_path(order)
    assert_equal "ready", order.reload.status
    post pick_up_nurserio_order_path(order)
    assert_equal "picked_up", order.reload.status
  end

  test "Annuler libère le stock réservé" do
    order = create_order(hub: @hub, site: @site, status: "new")
    batch = create_batch(hub: @hub, site: @site, available: 10)
    add_line(order, batch, quantity: 4)
    post process_order_nurserio_order_path(order)
    assert_equal 6, batch.reload.available_quantity
    post cancel_nurserio_order_path(order)
    assert_equal "cancelled", order.reload.status
    assert_equal 10, batch.reload.available_quantity
    assert_equal 0, batch.reserved_quantity
  end

  test "isolation hub : commande d'un autre hub → 404" do
    other = create_order(hub: hubs(:catalunya), site: create_site(hub: hubs(:catalunya)))
    get nurserio_order_path(other)
    assert_response :not_found
  end
end
