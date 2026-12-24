require "test_helper"
require_relative "../test_helpers/mail_space_test_helper"

# « Ma signature » (Michael, 2026-12-24): one per person and hub.
class MailSignaturesTest < ActionDispatch::IntegrationTest
  include MailSpaceTestHelper

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @colleague = users(:two)
    [ @me, @colleague ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
      grant_mail(u) unless InterfaceGrant.exists?(user: u, hub: @hub, interface: "mail")
    end
    enter @me
  end

  def enter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)
  def sign(body) = patch("/api/v1/mail/signature", params: { body: body }, headers: ORIGIN, as: :json)
  def signature_of(user) = get("/api/v1/mail").then { json["mail"]["people"].find { |p| p["id"] == user.id }["signature"] }

  test "starts from what is known of the person" do
    @me.member.update!(phone: "0470 00 00 00")
    Structure.default_for(@hub)&.update!(website: "https://www.exemple.org") || @hub.structures.create!(name: "Exemple", website: "https://www.exemple.org")
    get "/api/v1/mail/signature"
    assert_nil json["signature"]
    assert_equal "**#{@me.full_name}**\n0470 00 00 00\nhttps://www.exemple.org", json["suggestion"]
  end

  test "each one writes theirs, the team finds it under the emails it reads again" do
    sign "**Camille**\r\nCoordination\n\n"
    assert_response :ok
    assert_equal "**Camille**\nCoordination", json["signature"]
    sign "**Camille**\nAcademy"
    assert_equal 1, MailSignature.count

    enter @colleague
    assert_equal "**Camille**\nAcademy", signature_of(@me)
    assert_nil signature_of(@colleague)
    get "/api/v1/mail/signature"
    assert_nil json["signature"]
  end

  test "an empty one goes back to the first name, a long one is refused" do
    sign "Camille, Academy"
    sign "x" * 2001
    assert_response :unprocessable_content
    assert_equal "invalid_signature", json.dig("error", "code")
    assert_equal "Camille, Academy", signature_of(@me)
    sign " \n"
    assert_response :ok
    assert_nil json["signature"]
    assert_nil signature_of(@me)
  end

  test "it stays in its hub, and closed without the Mail lens" do
    MailSignature.create!(hub: hubs(:catalunya), user: @me, body: "Camille, Catalunya")
    assert_nil signature_of(@me)
    InterfaceGrant.where(user: @me, interface: "mail").delete_all
    sign "Camille"
    assert_response :forbidden
  end
end
