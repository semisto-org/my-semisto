require "test_helper"

# Terranova says what was written on a map of the hub's team: whom we warn, and how.
class TerranovaAlertsTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper
  include ActionMailer::TestHelper

  KEY = "thl_exemple".freeze
  PATH = "/api/v1/terranova/alerts".freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    TerranovaLink.create!(hub: @hub, key: KEY, team_name: "Semisto Wallonie", connected_by: @user)
  end

  def person(email = @user.email_address, **more) = { id: 7, email: email, mentioned: false, phone: false, emails: true }.merge(more)

  def tell(*people, key: KEY, at: Time.current.to_i, side: nil)
    body = { side: side, map: { id: 12, name: "Le verger" }, message: { id: 40, parent_id: 38, author: "Zoé", excerpt: "La mare déborde" }, people: people }.to_json
    mark = OpenSSL::HMAC.hexdigest("SHA256", OpenSSL::Digest::SHA256.hexdigest(key), "#{at}.#{body}")
    post PATH, params: body, headers: { "CONTENT_TYPE" => "application/json", "X-Terranova-Signature" => "t=#{at},v1=#{mark}" }
  end

  def taken = JSON.parse(response.body)["taken"]

  # What the devices would ring with.
  def rung
    calls = []
    keep = [ WebPushService.method(:configured?), WebPushService.method(:deliver) ]
    WebPushService.define_singleton_method(:configured?) { true }
    WebPushService.define_singleton_method(:deliver) { |**said| calls << said }
    yield
    calls
  ensure
    WebPushService.define_singleton_method(:configured?, keep[0])
    WebPushService.define_singleton_method(:deliver, keep[1])
  end

  def device! = @user.push_subscriptions.create!(endpoint: "https://push.exemple.org/1", p256dh_key: "a", auth_key: "b")

  test "refuses what the hub's key did not sign, or signed long ago" do
    tell person, key: "thl_autre"
    assert_response :unauthorized
    tell person, at: 10.minutes.ago.to_i
    assert_response :unauthorized
    post PATH, params: "{}", headers: { "CONTENT_TYPE" => "application/json" }
    assert_response :unauthorized
  end

  test "takes those who proved the address, and moves their Messagerie" do
    assert_broadcast_on(Messagerie::Diffusion.personnel(@user, @hub), { type: "map", id: 12 }) do
      tell person(@user.email_address.upcase), person("inconnue@exemple.org", id: 8)
    end
    assert_response :success
    assert_equal [ 7 ], taken

    @user.update_columns(email_unproven: true)
    tell person
    assert_empty taken
  end

  test "rings on their devices, on the message in its thread" do
    device!
    said = rung { tell person(mentioned: true) }.sole
    assert_equal [ @user, "Le verger", "Zoé · La mare déborde" ], said.values_at(:user, :title, :body)
    assert_equal "/app/messagerie/maps/12/thread/38?hub=#{@hub.id}&message=40", said[:path]
    assert_enqueued_emails 0
  end

  test "stays quiet when Terranova's app rings, or during « Chut »" do
    device!
    assert_empty(rung { tell person(phone: true) })
    @user.silence_notifications!
    assert_empty(rung { tell person(mentioned: true) })
    assert_equal [ 7 ], taken
  end

  test "writes to someone called by name whom no device can reach" do
    assert_enqueued_emails(0) { tell person }
    assert_enqueued_emails(0) { tell person(mentioned: true, emails: false) }
    perform_enqueued_jobs { tell person(mentioned: true) }
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ @user.email_address ], mail.to
    assert_equal "Zoé t'a cité·e sur « Le verger »", mail.subject
    assert_includes mail.text_part.decoded, "/app/messagerie/maps/12/thread/38"
  end

  test "says that it was said with the client, and opens that side" do
    device!
    said = rung { tell person(mentioned: true), side: "client" }.sole
    assert_equal "Le verger · avec le client", said[:title]
    assert_equal "/app/messagerie/maps/12/client/thread/38?hub=#{@hub.id}&message=40", said[:path]
    @user.push_subscriptions.destroy_all
    perform_enqueued_jobs { tell person(mentioned: true), side: "client" }
    text = ActionMailer::Base.deliveries.last.text_part.decoded
    assert_includes text, "Le client lit cette conversation"
    assert_includes text, "/app/messagerie/maps/12/client/thread/38"
  end
end
