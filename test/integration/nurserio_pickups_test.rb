require "test_helper"

# Nurserio (P.3) — MODE « jour de retrait » : les commandes prêtes du jour (et en
# retard) pour un site, et le tap « Retirée » qui clôt la commande.
class NurserioPickupsTest < ActionDispatch::IntegrationTest
  include NurserioTestHelper

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "nurserio", hub: @hub)
    @site = create_site(hub: @hub, name: "Pépinière des 4 Sources")
  end

  test "liste les commandes prêtes du jour et celles en retard" do
    today = ready_order("Client du jour", Date.current)
    late  = ready_order("Client en retard", Date.current - 2)
    _future = ready_order("Client plus tard", Date.current + 5)
    get nurserio_pickups_path(site_id: @site.id)
    assert_response :success
    assert_match today.customer_name, response.body
    assert_match late.customer_name, response.body
    assert_no_match "Client plus tard", response.body
    assert_select "[data-testid=overdue-badge]" # la commande en retard est signalée
  end

  test "le tap « Retirée » clôt la commande et revient au jour de retrait" do
    order = ready_order("Client", Date.current)
    post pick_up_nurserio_order_path(order, return_to: "retraits", site_id: @site.id, on: Date.current)
    assert_redirected_to nurserio_pickups_path(site_id: @site.id, on: Date.current)
    assert_equal "picked_up", order.reload.status
  end

  private

  def ready_order(name, pickup_on)
    order = create_order(hub: @hub, site: @site, status: "ready", customer_name: name, desired_pickup_on: pickup_on)
    add_line(order, create_batch(hub: @hub, site: @site, available: 5), quantity: 2)
    order
  end
end
