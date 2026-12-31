require "test_helper"

# v2 : chaque geste du chat diffuse un signal JSON (`Messagerie::Diffusion`) : nouveaux messages, modifications,
# suppressions, réactions, réponses de fil, compteurs de la colonne, et
# « … écrit ». Le signal ne porte aucun contenu : le client relit avec ses droits.
class MessagerieDiffusionTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    memberships(:one_wallonie).update_column(:role, "member")
    @projet = Current.set(user: @autre, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @autre, access: "invite_only")
      [ @autre, @moi ].each { |u| p.project_memberships.create!(user: u) }
      p
    end
    @salon = Current.set(user: @autre, hub: @hub) { @projet.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording }
  end

  def flux_canal = Messagerie::Diffusion.conversation("canal", @salon.id)
  def signaux(stream) = broadcasts(stream).map { |b| JSON.parse(b) }

  def dire(text, auteur: @autre, **extra)
    Current.set(user: auteur, hub: @hub) { @salon.recordable.lines.create!(creator: auteur, body: text, **extra) }
  end

  test "un canal : nouveau message, modification, réaction, réponse de fil, suppression" do
    row = dire("Qui vient samedi ?")
    assert_equal [ { "type" => "message", "quoi" => "cree", "id" => row.id, "racine_id" => nil, "dans_le_flux" => true } ], signaux(flux_canal)
    clear_messages(flux_canal)

    Current.set(user: @autre, hub: @hub) { row.update!(body: "Qui vient dimanche ?") }
    assert_equal %w[modifie], signaux(flux_canal).map { _1["quoi"] }
    clear_messages(flux_canal)

    Current.set(user: @moi, hub: @hub) { row.boost!(booster: @moi, content: "👍") }
    assert_includes signaux(flux_canal).map { [ _1["quoi"], _1["id"] ] }, [ "modifie", row.id ]
    clear_messages(flux_canal)

    answer = dire("Moi", auteur: @moi, thread_parent: row, also_in_channel: false)
    s = signaux(flux_canal)
    assert_includes s, { "type" => "message", "quoi" => "cree", "id" => answer.id, "racine_id" => row.id, "dans_le_flux" => false }
    assert_includes s.map { [ _1["quoi"], _1["id"] ] }, [ "modifie", row.id ], "le résumé du fil sous la racine change"
    clear_messages(flux_canal)

    Current.set(user: @moi, hub: @hub) { answer.destroy! }
    assert_includes signaux(flux_canal).map { [ _1["quoi"], _1["id"] ] }, [ "retire", answer.id ]
  end

  test "un message direct : nouveau message, réaction posée et retirée" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    stream = Messagerie::Diffusion.conversation("direct", conv.id)
    m = Current.set(user: @autre, hub: @hub) { conv.ping_messages.create!(creator: @autre, body: "Tu as la clé ?") }
    assert_equal [ [ "cree", m.id ] ], signaux(stream).map { [ _1["quoi"], _1["id"] ] }
    clear_messages(stream)

    boost = Current.set(user: @moi, hub: @hub) { m.boost!(booster: @moi, content: "👍") }
    assert_equal [ [ "modifie", m.id ] ], signaux(stream).map { [ _1["quoi"], _1["id"] ] }
    clear_messages(stream)
    boost.destroy!
    assert_equal [ [ "modifie", m.id ] ], signaux(stream).map { [ _1["quoi"], _1["id"] ] }
  end

  test "la colonne : un nouveau message prévient les autres membres, pas l'auteur" do
    dire("Nouveau")
    assert_equal [ { "type" => "colonne" } ], signaux(Messagerie::Diffusion.personnel(@moi, @hub))
    assert_empty signaux(Messagerie::Diffusion.personnel(@autre, @hub))
  end

  test "« … écrit » dans un canal ; refusé pour une conversation d'autrui" do
    sign_in_as @moi
    post switch_hub_path(@hub)
    Rails.cache.clear
    Current.set(user: @autre, hub: @hub) { @salon.subscriptions.find_or_create_by!(user: @autre) } if @salon.respond_to?(:subscriptions)
    post "/api/v1/my/messaging/channels/#{@salon.id}/typing", headers: ORIGINE, as: :json
    assert_response :no_content
    assert_equal [ [ "ecrit", "canal", @salon.id ] ], signaux(Messagerie::Diffusion.personnel(@autre, @hub)).map { _1.values_at("type", "lieu", "id") }

    third_party = User.create!(email_address: "tiers-diffusion@exemple.org", password: "motdepasse-123", first_name: "Tiers", last_name: "Exemple")
    Membership.create!(user: third_party, hub: @hub, role: "member")
    conv = PingConversation.one_on_one(hub: @hub, users: [ @autre, third_party ])
    post "/api/v1/my/messaging/pings/#{conv.id}/typing", headers: ORIGINE, as: :json
    assert_response :not_found
  end

  test "« … écrit » : au plus une fois toutes les trois secondes par personne et par lieu" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    other_stream = Messagerie::Diffusion.personnel(@autre, @hub)
    before = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    2.times { Messagerie::Ecrit.signaler!(auteur: @moi, hub: @hub, lieu: "direct", id: conv.id, destinataires: conv.participants) }
    assert_equal 1, signaux(other_stream).size
    travel 4.seconds do
      Messagerie::Ecrit.signaler!(auteur: @moi, hub: @hub, lieu: "direct", id: conv.id, destinataires: conv.participants)
    end
    assert_equal 2, signaux(other_stream).size
  ensure
    Rails.cache = before
  end

  test "« … écrit » par l'API : au plus 30 signaux par minute et par personne, puis 429" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    Messagerie::Ecrit::Cadence.backend = ActiveSupport::Cache::MemoryStore.new
    sign_in_as @moi
    post switch_hub_path(@hub)
    30.times { post "/api/v1/my/messaging/pings/#{conv.id}/typing", headers: ORIGINE }
    assert_response :no_content
    post "/api/v1/my/messaging/channels/#{@salon.id}/typing", headers: ORIGINE
    assert_response :too_many_requests
    assert_equal "too_many_requests", JSON.parse(response.body).dig("error", "code")
    travel 61.seconds do
      post "/api/v1/my/messaging/pings/#{conv.id}/typing", headers: ORIGINE
      assert_response :no_content
    end
  ensure
    Messagerie::Ecrit::Cadence.backend = nil
  end

  test "une panne du cable ne casse pas l'écriture : elle est journalisée" do
    reports = []
    subscriber = Object.new
    subscriber.define_singleton_method(:report) { |error, **| reports << error }
    Rails.error.subscribe(subscriber)
    d = Messagerie::Diffusion.singleton_class
    d.alias_method :signaler_message_ok, :signaler_message
    d.define_method(:signaler_message) { |*| raise "cable injoignable" }
    row = nil
    row = dire("Malgré la panne")
    assert row.persisted?
    assert reports.any? { _1.message == "cable injoignable" }
  ensure
    Rails.error.unsubscribe(subscriber) if subscriber
    if d&.method_defined?(:signaler_message_ok)
      d.alias_method :signaler_message, :signaler_message_ok
      d.remove_method :signaler_message_ok
    end
  end
end
