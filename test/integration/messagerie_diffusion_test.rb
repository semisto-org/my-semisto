require "test_helper"

# v2 : chaque geste qui diffuse déjà du HTML Turbo pour la v1 diffuse aussi un
# signal JSON (`Messagerie::Diffusion`) : nouveaux messages, modifications,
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
  def signaux(flux) = broadcasts(flux).map { |b| JSON.parse(b) }

  def dire(texte, auteur: @autre, **extra)
    Current.set(user: auteur, hub: @hub) { @salon.recordable.lines.create!(creator: auteur, body: texte, **extra) }
  end

  test "un canal : nouveau message, modification, réaction, réponse de fil, suppression" do
    ligne = dire("Qui vient samedi ?")
    assert_equal [ { "type" => "message", "quoi" => "cree", "id" => ligne.id, "racine_id" => nil, "dans_le_flux" => true } ], signaux(flux_canal)
    clear_messages(flux_canal)

    Current.set(user: @autre, hub: @hub) { ligne.update!(body: "Qui vient dimanche ?") }
    assert_equal %w[modifie], signaux(flux_canal).map { _1["quoi"] }
    clear_messages(flux_canal)

    Current.set(user: @moi, hub: @hub) { ligne.boost!(booster: @moi, content: "👍") }
    assert_includes signaux(flux_canal).map { [ _1["quoi"], _1["id"] ] }, [ "modifie", ligne.id ]
    clear_messages(flux_canal)

    reponse = dire("Moi", auteur: @moi, thread_parent: ligne, also_in_channel: false)
    s = signaux(flux_canal)
    assert_includes s, { "type" => "message", "quoi" => "cree", "id" => reponse.id, "racine_id" => ligne.id, "dans_le_flux" => false }
    assert_includes s.map { [ _1["quoi"], _1["id"] ] }, [ "modifie", ligne.id ], "le résumé du fil sous la racine change"
    clear_messages(flux_canal)

    Current.set(user: @moi, hub: @hub) { reponse.destroy! }
    assert_includes signaux(flux_canal).map { [ _1["quoi"], _1["id"] ] }, [ "retire", reponse.id ]
  end

  test "un message direct : nouveau message, réaction posée et retirée" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    flux = Messagerie::Diffusion.conversation("direct", conv.id)
    m = Current.set(user: @autre, hub: @hub) { conv.ping_messages.create!(creator: @autre, body: "Tu as la clé ?") }
    assert_equal [ [ "cree", m.id ] ], signaux(flux).map { [ _1["quoi"], _1["id"] ] }
    clear_messages(flux)

    boost = Current.set(user: @moi, hub: @hub) { m.boost!(booster: @moi, content: "👍") }
    assert_equal [ [ "modifie", m.id ] ], signaux(flux).map { [ _1["quoi"], _1["id"] ] }
    clear_messages(flux)
    boost.destroy!
    assert_equal [ [ "modifie", m.id ] ], signaux(flux).map { [ _1["quoi"], _1["id"] ] }
  end

  test "la colonne : un nouveau message prévient les autres membres, pas l'auteur" do
    dire("Nouveau")
    assert_equal [ { "type" => "colonne" } ], signaux(Messagerie::Diffusion.personnel(@moi, @hub))
    assert_empty signaux(Messagerie::Diffusion.personnel(@autre, @hub))
  end

  # La cadence (une fois par trois secondes) tient au cache, nul en test : elle
  # est vérifiée à part, sur un cache mémoire.
  test "« … écrit » : v1 et v2 diffusent aux autres lecteurs" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    flux_autre = Messagerie::Diffusion.personnel(@autre, @hub)
    sign_in_as @moi
    post switch_hub_path(@hub)
    Rails.cache.clear

    post "/api/v1/my/messaging/pings/#{conv.id}/typing", headers: ORIGINE, as: :json
    assert_response :no_content
    assert_equal [ { "type" => "ecrit", "lieu" => "direct", "id" => conv.id, "qui" => { "id" => @moi.id, "name" => @moi.display_name } } ], signaux(flux_autre)
    assert_empty signaux(Messagerie::Diffusion.personnel(@moi, @hub)), "jamais à l'auteur"

    # La v1 annonce aussi dans la v2.
    Rails.cache.clear
    clear_messages(flux_autre)
    post messagerie_ping_ecrit_path(conv)
    assert_equal [ "ecrit" ], signaux(flux_autre).map { _1["type"] }
  end

  test "« … écrit » dans un canal ; refusé pour une conversation d'autrui" do
    sign_in_as @moi
    post switch_hub_path(@hub)
    Rails.cache.clear
    Current.set(user: @autre, hub: @hub) { @salon.subscriptions.find_or_create_by!(user: @autre) } if @salon.respond_to?(:subscriptions)
    post "/api/v1/my/messaging/channels/#{@salon.id}/typing", headers: ORIGINE, as: :json
    assert_response :no_content
    assert_equal [ [ "ecrit", "canal", @salon.id ] ], signaux(Messagerie::Diffusion.personnel(@autre, @hub)).map { _1.values_at("type", "lieu", "id") }

    tiers = User.create!(email_address: "tiers-diffusion@exemple.org", password: "motdepasse-123", first_name: "Tiers", last_name: "Exemple")
    Membership.create!(user: tiers, hub: @hub, role: "member")
    conv = PingConversation.one_on_one(hub: @hub, users: [ @autre, tiers ])
    post "/api/v1/my/messaging/pings/#{conv.id}/typing", headers: ORIGINE, as: :json
    assert_response :not_found
  end

  test "« … écrit » : au plus une fois toutes les trois secondes par personne et par lieu" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    flux_autre = Messagerie::Diffusion.personnel(@autre, @hub)
    avant = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    2.times { Messagerie::Ecrit.signaler!(auteur: @moi, hub: @hub, lieu: "direct", id: conv.id, destinataires: conv.participants) }
    assert_equal 1, signaux(flux_autre).size
    travel 4.seconds do
      Messagerie::Ecrit.signaler!(auteur: @moi, hub: @hub, lieu: "direct", id: conv.id, destinataires: conv.participants)
    end
    assert_equal 2, signaux(flux_autre).size
  ensure
    Rails.cache = avant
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

  test "une panne du cable ne casse ni l'écriture ni la v1 : elle est journalisée" do
    rapports = []
    abonne = Object.new
    abonne.define_singleton_method(:report) { |erreur, **| rapports << erreur }
    Rails.error.subscribe(abonne)
    d = Messagerie::Diffusion.singleton_class
    d.alias_method :signaler_message_ok, :signaler_message
    d.define_method(:signaler_message) { |*| raise "cable injoignable" }
    ligne = nil
    assert_turbo_stream_broadcasts(@salon.recordable) { ligne = dire("Malgré la panne") }
    assert ligne.persisted?
    assert rapports.any? { _1.message == "cable injoignable" }
  ensure
    Rails.error.unsubscribe(abonne) if abonne
    if d&.method_defined?(:signaler_message_ok)
      d.alias_method :signaler_message, :signaler_message_ok
      d.remove_method :signaler_message_ok
    end
  end
end
