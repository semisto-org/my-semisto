require "test_helper"

# v2 : chaque geste du chat diffuse un signal JSON (`MessagingHub::Diffusion`) : nouveaux messages, modifications,
# suppressions, réactions, réponses de fil, compteurs de la colonne, et
# « … écrit ». Le signal ne porte aucun contenu : le client relit avec ses droits.
class MessagingBroadcastTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @other_one = users(:two)
    [ @me, @other_one ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    memberships(:one_wallonie).update_column(:role, "member")
    @projet = Current.set(user: @other_one, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @other_one, access: "invite_only")
      [ @other_one, @me ].each { |u| p.project_memberships.create!(user: u) }
      p
    end
    @channel = Current.set(user: @other_one, hub: @hub) { @projet.install_tool!(kind: "campfire", name: "Chat", creator: @other_one).root_recording }
  end

  def channel_stream = MessagingHub::Diffusion.conversation("canal", @channel.id)
  def signals(stream) = broadcasts(stream).map { |b| JSON.parse(b) }

  def say(text, auteur: @other_one, **extra)
    Current.set(user: auteur, hub: @hub) { @channel.recordable.lines.create!(creator: auteur, body: text, **extra) }
  end

  test "un canal : nouveau message, modification, réaction, réponse de fil, suppression" do
    row = say("Qui vient samedi ?")
    assert_equal [ { "type" => "message", "quoi" => "cree", "id" => row.id, "racine_id" => nil, "dans_le_flux" => true } ], signals(channel_stream)
    clear_messages(channel_stream)

    Current.set(user: @other_one, hub: @hub) { row.update!(body: "Qui vient dimanche ?") }
    assert_equal %w[modifie], signals(channel_stream).map { _1["quoi"] }
    clear_messages(channel_stream)

    Current.set(user: @me, hub: @hub) { row.boost!(booster: @me, content: "👍") }
    assert_includes signals(channel_stream).map { [ _1["quoi"], _1["id"] ] }, [ "modifie", row.id ]
    clear_messages(channel_stream)

    answer = say("Moi", auteur: @me, thread_parent: row, also_in_channel: false)
    s = signals(channel_stream)
    assert_includes s, { "type" => "message", "quoi" => "cree", "id" => answer.id, "racine_id" => row.id, "dans_le_flux" => false }
    assert_includes s.map { [ _1["quoi"], _1["id"] ] }, [ "modifie", row.id ], "le résumé du fil sous la racine change"
    clear_messages(channel_stream)

    Current.set(user: @me, hub: @hub) { answer.destroy! }
    assert_includes signals(channel_stream).map { [ _1["quoi"], _1["id"] ] }, [ "retire", answer.id ]
  end

  test "un message direct : nouveau message, réaction posée et retirée" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ])
    stream = MessagingHub::Diffusion.conversation("direct", conv.id)
    m = Current.set(user: @other_one, hub: @hub) { conv.ping_messages.create!(creator: @other_one, body: "Tu as la clé ?") }
    assert_equal [ [ "cree", m.id ] ], signals(stream).map { [ _1["quoi"], _1["id"] ] }
    clear_messages(stream)

    boost = Current.set(user: @me, hub: @hub) { m.boost!(booster: @me, content: "👍") }
    assert_equal [ [ "modifie", m.id ] ], signals(stream).map { [ _1["quoi"], _1["id"] ] }
    clear_messages(stream)
    boost.destroy!
    assert_equal [ [ "modifie", m.id ] ], signals(stream).map { [ _1["quoi"], _1["id"] ] }
  end

  test "la colonne : un nouveau message prévient les autres membres, pas l'auteur" do
    say("Nouveau")
    assert_equal [ { "type" => "colonne" } ], signals(MessagingHub::Diffusion.personal(@me, @hub))
    assert_empty signals(MessagingHub::Diffusion.personal(@other_one, @hub))
  end

  test "« … écrit » dans un canal ; refusé pour une conversation d'autrui" do
    sign_in_as @me
    post switch_hub_path(@hub)
    Rails.cache.clear
    Current.set(user: @other_one, hub: @hub) { @channel.subscriptions.find_or_create_by!(user: @other_one) } if @channel.respond_to?(:subscriptions)
    post "/api/v1/my/messaging/channels/#{@channel.id}/typing", headers: ORIGIN, as: :json
    assert_response :no_content
    assert_equal [ [ "ecrit", "canal", @channel.id ] ], signals(MessagingHub::Diffusion.personal(@other_one, @hub)).map { _1.values_at("type", "lieu", "id") }

    third_party = User.create!(email_address: "tiers-diffusion@exemple.org", password: "motdepasse-123", first_name: "Tiers", last_name: "Exemple")
    Membership.create!(user: third_party, hub: @hub, role: "member")
    conv = PingConversation.one_on_one(hub: @hub, users: [ @other_one, third_party ])
    post "/api/v1/my/messaging/pings/#{conv.id}/typing", headers: ORIGIN, as: :json
    assert_response :not_found
  end

  test "« … écrit » : au plus une fois toutes les trois secondes par personne et par lieu" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ])
    other_stream = MessagingHub::Diffusion.personal(@other_one, @hub)
    before = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    2.times { MessagingHub::WriteAction.report!(auteur: @me, hub: @hub, lieu: "direct", id: conv.id, destinataires: conv.participants) }
    assert_equal 1, signals(other_stream).size
    travel 4.seconds do
      MessagingHub::WriteAction.report!(auteur: @me, hub: @hub, lieu: "direct", id: conv.id, destinataires: conv.participants)
    end
    assert_equal 2, signals(other_stream).size
  ensure
    Rails.cache = before
  end

  test "« … écrit » par l'API : au plus 30 signaux par minute et par personne, puis 429" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ])
    MessagingHub::WriteAction::Cadence.backend = ActiveSupport::Cache::MemoryStore.new
    sign_in_as @me
    post switch_hub_path(@hub)
    30.times { post "/api/v1/my/messaging/pings/#{conv.id}/typing", headers: ORIGIN }
    assert_response :no_content
    post "/api/v1/my/messaging/channels/#{@channel.id}/typing", headers: ORIGIN
    assert_response :too_many_requests
    assert_equal "too_many_requests", JSON.parse(response.body).dig("error", "code")
    travel 61.seconds do
      post "/api/v1/my/messaging/pings/#{conv.id}/typing", headers: ORIGIN
      assert_response :no_content
    end
  ensure
    MessagingHub::WriteAction::Cadence.backend = nil
  end

  test "une panne du cable ne casse pas l'écriture : elle est journalisée" do
    reports = []
    subscriber = Object.new
    subscriber.define_singleton_method(:report) { |error, **| reports << error }
    Rails.error.subscribe(subscriber)
    d = MessagingHub::Diffusion.singleton_class
    d.alias_method :signaler_message_ok, :report_message
    d.define_method(:report_message) { |*| raise "cable injoignable" }
    row = nil
    row = say("Malgré la panne")
    assert row.persisted?
    assert reports.any? { _1.message == "cable injoignable" }
  ensure
    Rails.error.unsubscribe(subscriber) if subscriber
    if d&.method_defined?(:signaler_message_ok)
      d.alias_method :report_message, :signaler_message_ok
      d.remove_method :signaler_message_ok
    end
  end
end
