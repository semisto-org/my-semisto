require "test_helper"

# Weekly Academy 2026-12-16 : chaque nouvelle inscription prévient l'équipe
# Academy (lentille academio) qui peut ouvrir la session, dans « Pour toi » et
# par push. Personne d'autre : une session est fermée au reste du hub.
class NewRegistrationAlertTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @admin = users(:one) # admin du hub : ouvre toutes les sessions
    @member = users(:two) # simple membre
    @hub = hubs(:wallonie)
    @activity = Project.create!(hub: @hub, name: "Focus forêt comestible", kind: "academy",
      registration_mode: "open", academy_status: "planned", creator: @admin)
    @activity.project_memberships.create!(user: @admin)
    @list_rec = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @admin).root_recording
    @cat = Recording.compose!(bucket: @activity, creator: @admin, parent: @list_rec,
      recordable: ParticipantCategory.new(label: "Adulte", price_cents: 12000, deposit_cents: 3000)).recordable
    @token = @list_rec.recordable.ensure_registration_token!
    InterfaceGrant.create!(user: @admin, hub: @hub, interface: "academio")
  end

  def s_inscrire(name: "Alice Martin", email: "alice@exemple.org")
    perform_enqueued_jobs(only: NewRegistrationAlertJob) do
      post public_inscription_path(@token), params: { participant: {
        contact_name: name, email: email, phone: "0470 12 34 56", terms: "1",
        participant_category_id: @cat.id, payment_type: "full"
      } }
    end
  end

  test "une inscription publique notifie l'équipe Academy qui ouvre la session" do
    assert_difference -> { Notification.where(recipient: @admin, kind: "registration").count }, 1 do
      s_inscrire
    end
    notif = Notification.where(recipient: @admin, kind: "registration").last
    assert_nil notif.actor
    assert_equal "Alice MARTIN", notif.recording.title
    assert_equal @hub.id, notif.hub_id

    ligne = NotificationsPersonnelles.new(@admin).as_json[:du_nouveau].find { _1[:kind] == "registration" }
    assert ligne, "la ligne arrive dans « Du nouveau »"
    assert_equal "Nouvelle inscription :", ligne[:phrase]
    assert_equal [], ligne[:acteurs]
    assert_equal "Focus forêt comestible", ligne[:project]
  end

  test "pas de lentille Academy, ou une session qu'on ne peut pas ouvrir : rien" do
    # La lentille sans accès à la session (simple membre, pas dans le projet).
    InterfaceGrant.create!(user: @member, hub: @hub, interface: "academio")
    s_inscrire
    assert_equal 0, Notification.where(recipient: @member, kind: "registration").count

    # Membre de la session : elle l'apprend.
    @activity.project_memberships.create!(user: @member)
    s_inscrire(name: "Bob Durand", email: "bob@exemple.org")
    assert_equal 1, Notification.where(recipient: @member, kind: "registration").count
  end

  test "le push nomme la personne et la session, et mène à la session" do
    envois = []
    stub_singleton(WebPushService, :deliver, ->(**kw) { envois << kw; :sent }) do
      s_inscrire
    end
    push = envois.find { _1[:user] == @admin }
    assert push, "un push part vers l'équipe"
    assert_equal "Nouvelle inscription · Alice MARTIN · Focus forêt comestible", push[:body]
    assert_match %r{\A/ouvrir/recording/\d+\z}, push[:path]
  end

  test "la case « Quoi » coupe ces notifications, et n'est montrée qu'à l'équipe Academy" do
    assert_includes @admin.mutable_notification_kinds, "registration"
    assert_not_includes @member.mutable_notification_kinds, "registration"

    @admin.keep_notification_kinds!(%w[mention comment assignment checkin todo_completed])
    @admin.save!
    s_inscrire
    assert_equal 0, Notification.where(recipient: @admin, kind: "registration").count

    # Enregistrer l'écran d'une personne sans la case ne touche pas à son état.
    @member.update!(muted_notification_kinds: %w[registration])
    @member.keep_notification_kinds!(%w[mention])
    assert_includes @member.muted_notification_kinds, "registration"
    assert_includes @member.muted_notification_kinds, "comment"
  end
end
