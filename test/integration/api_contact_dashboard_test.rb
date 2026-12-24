require "test_helper"

# The figures of the CRM (Michael, 2026-12-24, lot 4): received, won and lost by
# month and pole, why they were lost, and the delay before the first contact.
class ApiContactDashboardTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    InterfaceGrant.find_or_create_by!(user: @me, hub: @hub, interface: "contacto") { |g| g.granted_by = @me }
    @academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0)
    @nursery = @hub.poles.create!(label: "Pépinière", canonical_key: "nursery", position: 1)
    @lea = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Exemple")
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)

  def came(on, status: "new", pole: @academy, reason: nil)
    at = Time.zone.parse(on)
    @hub.contact_requests.create!(contact: @lea, title: "Demande #{on}", pole: pole, status: status, loss_reason: reason,
                                  created_at: at, first_contact_at: (at + 3.days unless status == "new"))
  end

  def board(**params)
    get "/api/v1/my/contact-requests/dashboard", params: params
    json["contact_dashboard"]
  end

  test "counts a year by month and pole: the rate is read on what is decided, the delay on the first contact" do
    travel_to Time.zone.parse("2026-12-24 10:00") do
      came("2026-03-02 09:00", status: "won")
      came("2026-03-10 09:00", status: "lost", reason: "Prix")
      came("2026-04-01 09:00", status: "lost", reason: "prix ")
      came("2026-04-05 09:00", status: "first_contact", pole: @nursery)
      came("2026-05-01 09:00")
      came("2025-11-01 09:00", status: "won")
      d = board(year: 2026)
      assert_equal({ "received" => 5, "won" => 1, "lost" => 2, "dropped" => 0, "open" => 2 }, d["totals"].slice("received", "won", "lost", "dropped", "open"))
      assert_equal 33, d["totals"]["won_rate"]
      assert_equal 3, d["totals"]["median_days_to_first_contact"]
      assert_equal 1, d["totals"]["waiting_first_contact"]
      assert_equal [ 2, 2, 1 ], d["months"].values_at(2, 3, 4).map { _1["received"] }
      assert_equal [ "Academy", "Pépinière" ], d["by_pole"].map { _1.dig("pole", "label") }
      assert_equal [ { "reason" => "Prix", "count" => 2 } ], d["loss_reasons"]
      assert_equal [ 2026, 2025 ], d["years"]
      assert_equal 1, board(year: 2026, pole_id: @nursery.id)["totals"]["received"]
    end
  end

  test "the first call noted on a request sets the delay, even before its status moves" do
    request = came("2026-12-01 09:00")
    @lea.interactions.create!(kind: "call", occurred_at: Time.zone.parse("2026-12-05 10:00"), body: "Rappelée", contact_request: request, author: @me)
    assert_equal 4, request.reload.days_to_first_contact
  end

  test "the lens is needed" do
    InterfaceGrant.where(user: @me, interface: "contacto").delete_all
    get "/api/v1/my/contact-requests/dashboard"
    assert_response :forbidden
  end
end
