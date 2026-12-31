require "test_helper"

# Boucle « emails utiles » (2026-09-27) — CE QUI T'ATTEND, EN TÊTE DU QUOTIDIEN.
#
# Michael : les pings/chats en attente sont « l'info en top priorité » de la
# notification quotidienne. Ce banc tient trois promesses :
#   · le bloc existe, il passe AVANT l'activité, et chaque ligne mène dans la
#     conversation (ISC-1, ISC-2) ;
#   · une discussion en attente suffit à faire partir le mail (ISC-3) ;
#   · la section des notifications ne se relit plus chaque matin à l'identique :
#     fraîches, sans les miennes, une par objet, les rappels d'un jour (ISC-4, ISC-5).
class DigestWaitingTest < ActionMailer::TestCase
  include ActionMailer::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @other_one = users(:two)
    [ @me, @other_one ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
  end

  test "un ping en attente, sans aucune activité la veille : le mail part, sujet et bloc en tête" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ])
    conv.ping_messages.create!(creator: @other_one, body: "Tu peux relire le devis de Barsy ?")

    digest = DailyDigest.new(user: @me)
    assert_empty digest.blocks, "aucune activité de projet la veille"
    refute digest.empty?, "un ping en attente suffit à faire partir le mail"

    mail = DigestMailer.daily(@me)
    assert_equal "My Semisto : 1 discussion t'attend", mail.subject
    body = mail.html_part.body.to_s
    assert_includes body, "Ce qui t&#39;attend"
    assert_includes body, "Tu peux relire le devis de Barsy ?"
    assert_includes body, Rails.application.routes.url_helpers.root_url(**ActionMailer::Base.default_url_options).chomp("/") + MessagingHub::Links.direct(conv)
    refute_includes body, "Dans tes projets", "sans activité, pas de section d'activité vide"
    assert_includes mail.text_part.body.to_s, "Tu peux relire le devis de Barsy ?"
  end

  test "un salon en attente passe AVANT l'activité de la veille, et le sujet dit les deux" do
    project = Project.create!(hub: @hub, name: "Jardins d'ici", kind: "circle", creator: @other_one)
    project.project_memberships.create!(user: @other_one)
    project.project_memberships.create!(user: @me).update_column(:created_at, 3.days.ago)
    channel = project.install_tool!(kind: "campfire", name: "Chat", creator: @other_one).root_recording
    board = project.install_tool!(kind: "message_board", name: "Annonces", creator: @other_one).root_recording
    Recording.compose!(bucket: project, creator: @other_one, parent: board, recordable: Message.new, title: "Programme d'automne")
             .record_event!(actor: @other_one, action: "created")
    yesterday_activity!
    channel.recordable.lines.create!(creator: @other_one, body: "On se voit jeudi pour la serre ?")

    mail = DigestMailer.daily(@me)
    assert_equal "My Semisto : 1 discussion t'attend · 1 nouveauté dans tes projets", mail.subject
    body = mail.html_part.body.to_s
    assert_operator body.index("On se voit jeudi pour la serre ?"), :<, body.index(ERB::Util.html_escape("Programme d'automne")),
      "ce qui attend une réponse passe avant ce qui s'est passé"
    assert_includes body, Rails.application.routes.url_helpers.root_url(**ActionMailer::Base.default_url_options).chomp("/") + MessagingHub::Links.room(channel)
  end

  test "rien en attente : le sujet reste celui de l'activité" do
    project = Project.create!(hub: @hub, name: "Ateliers", kind: "circle", creator: @other_one)
    project.project_memberships.create!(user: @me)
    board = project.install_tool!(kind: "message_board", name: "Annonces", creator: @other_one).root_recording
    Recording.compose!(bucket: project, creator: @other_one, parent: board, recordable: Message.new, title: "Programme")
             .record_event!(actor: @other_one, action: "created")
    yesterday_activity!

    assert_equal "My Semisto : 1 nouveauté dans tes projets", DigestMailer.daily(@me).subject
  end

  test "le job envoie le quotidien quand seul un ping attend" do
    @me.update!(daily_digest_enabled: true)
    PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ]).ping_messages.create!(creator: @other_one, body: "Dispo ?")

    assert_enqueued_emails 1 do
      DigestJob.perform_now
    end
  end

  test "les notifications : fraîches, sans les miennes, une par objet, un rappel ne vit qu'un jour" do
    project = Project.create!(hub: @hub, name: "Conseil", kind: "circle", creator: @other_one)
    project.project_memberships.create!(user: @me)
    board = project.install_tool!(kind: "message_board", name: "Annonces", creator: @other_one).root_recording
    compose = ->(title) { Recording.compose!(bucket: project, creator: @other_one, parent: board, recordable: Message.new, title: title) }
    ca = compose.("CA du 21 septembre")
    ag = compose.("Date de l'AG")
    archive = compose.("Archive")
    old = compose.("Vieux sujet")
    ca.record_event!(actor: @other_one, action: "created")
    yesterday_activity!

    notifier = ->(kind, rec, actor, age) {
      Notification.create!(recipient: @me, actor: actor, kind: kind, recording: rec, read_at: nil).tap { |n| n.update_column(:created_at, age.ago) }
    }
    notifier.("reminder", ca, @me, 2.hours)        # rappel du jour, dont je suis le créateur : GARDÉ, une fois
    notifier.("reminder", ca, @me, 3.hours)        # doublon du même rappel
    notifier.("reminder", ag, @other_one, 3.days)       # rappel d'avant-hier : périmé
    notifier.("vault_archive", archive, @me, 1.hour) # c'est moi qui l'ai fait : dehors
    notifier.("mention", ag, @other_one, 1.hour)        # adressée à moi : gardée
    notifier.("mention", old, @other_one, 10.days)    # plus d'une semaine : compteur seulement
    notifier.("chat", ag, @other_one, 1.hour)           # le salon est déjà en tête : dehors

    digest = DailyDigest.new(user: @me)
    guard = digest.unread_notifications.map { |n| [ n.kind, n.recording.title ] }
    assert_equal [ [ "reminder", "CA du 21 septembre" ], [ "mention", "Date de l'AG" ] ].sort, guard.sort
    assert_equal 1, digest.older_unread_count

    body = DigestMailer.daily(@me).html_part.body.to_s
    refute_includes body, "#{@me.full_name}</strong>", "un rappel ne nomme pas son acteur"
    assert_includes body, "et 1 autre notification"
  end

  private

  def yesterday_activity!
    eve = Time.zone.yesterday
    Event.update_all(created_at: Time.zone.local(eve.year, eve.month, eve.day, 12, 0))
  end
end
