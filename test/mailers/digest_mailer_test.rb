require "test_helper"

# #803 — le résumé quotidien dit CE QUI S'EST PASSÉ hier, pas ce qui traîne dans
# la cloche. Les tests d'ici tiennent les trois promesses de l'issue : le contenu
# (activité de la veille, par projet, étoilés en tête), le déclenchement (l'envoi
# ne dépend plus des notifications non lues) et le silence (aucune activité, aucun
# mail).
class DigestMailerTest < ActionMailer::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @author = users(:two)
  end

  test "le résumé porte l'activité de la veille, projets étoilés en tête" do
    workshops = project_with_activity("Ateliers", "Programme d'automne")
    zoning   = project_with_activity("Zonage du verger", "Rotation 2027", starred: true)
    yesterday_activity!

    assert_empty Notification.unread.where(recipient: @user), "le mail doit partir SANS notification non lue"

    mail = DigestMailer.daily(@user)
    body = mail.html_part ? mail.html_part.body.to_s : mail.body.to_s

    assert_equal [ @user.email_address ], mail.to
    # Le corps est du HTML : l'apostrophe y est échappée, on compare donc au même
    # échappement plutôt qu'à la chaîne nue.
    assert_includes body, ERB::Util.html_escape("Programme d'automne")
    assert_includes body, "Rotation 2027"
    assert_operator body.index(zoning.name), :<, body.index(workshops.name),
      "le projet étoilé passe devant l'alphabet — sinon « Ateliers » ouvrirait le résumé"
  end

  test "aucune activité la veille : aucun mail, même avec des notifications non lues" do
    project = project_with_activity("Cercle IT", "Migration du serveur") # activité d'AUJOURD'HUI
    Notification.create!(recipient: @user, actor: @author, kind: "mention",
                         recording: project.recordings.first, read_at: nil)

    assert DailyDigest.new(user: @user).empty?
    assert_nil DigestMailer.daily(@user).subject
  end

  test "a line about an email leads to its conversation, only with the Mail lens" do
    project_with_activity("Ateliers", "Programme d'automne")
    yesterday_activity!
    mailbox = Mailbox.create!(hub: @hub, email_address: "wallonie@exemple.org", name: "Wallonie", color: "plum", status: "active", refresh_token: "1//fake")
    conversation = mailbox.conversations.create!(gmail_thread_id: "t", subject: "La cour de la maison")
    Notification.create!(recipient: @user, actor: @author, kind: "mention", hub: @hub, mail_conversation: conversation)
    assert_not_includes DigestMailer.daily(@user).to_s, "La cour de la maison"

    InterfaceGrant.create!(user: @user, hub: @hub, interface: "mail", granted_by: @user)
    parts = DigestMailer.daily(@user).parts.map { |part| part.decoded.force_encoding("UTF-8") }
    assert(parts.all? { |part| part.include?("La cour de la maison") })
    assert(parts.any? { |part| part.include?("/open/mail/#{conversation.id}") })
  end

  test "le sujet compte les nouveautés de mes projets, pas les notifications" do
    project_with_activity("Ateliers", "Programme d'automne")
    yesterday_activity!

    # Un message posté, c'est UN objet qui a bougé.
    assert_equal 1, DailyDigest.new(user: @user).touched_count
    assert_equal "My Semisto : 1 nouveauté dans tes projets", DigestMailer.daily(@user).subject
  end

  test "membre de deux hubs : un seul mail, un bloc par hub nommé" do
    project_with_activity("Ateliers", "Programme d'automne")
    project_with_activity("Vergers", "Taille d'hiver", hub: hubs(:catalunya))
    yesterday_activity!

    mail = DigestMailer.daily(@user)
    body = mail.html_part ? mail.html_part.body.to_s : mail.body.to_s
    assert_includes body, hubs(:wallonie).name
    assert_includes body, hubs(:catalunya).name
  end

  test "l'activité d'un projet fermé dont on n'est pas membre reste dehors" do
    private = Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle",
                            creator: @author, access: "invite_only")
    board = private.install_tool!(kind: "message_board", name: "Annonces", creator: @author).root_recording
    Recording.compose!(bucket: private, creator: @author, parent: board, recordable: Message.new, title: "Secret")
           .record_event!(actor: @author, action: "created")
    yesterday_activity!

    # `users(:two)` est simple membre du hub : il ne voit pas le projet fermé.
    assert DailyDigest.new(user: @author).empty?
  end

  private

  # Un projet, un message — donc de l'activité — et l'appartenance de @user.
  def project_with_activity(name, title, starred: false, hub: @hub)
    project = Project.create!(hub: hub, name: name, kind: "circle", creator: @author)
    project.project_memberships.find_or_create_by!(user: @user) { |m| m.starred = starred }
    board = project.install_tool!(kind: "message_board", name: "Annonces", creator: @author).root_recording
    message = Recording.compose!(bucket: project, creator: @author, parent: board, recordable: Message.new, title: title)
    message.record_event!(actor: @author, action: "created")
    project
  end

  # Toute l'activité déjà produite bascule à HIER, midi — l'heure évite les bords
  # de journée et les sauts d'heure d'été, qui feraient tomber un `1.day.ago` nu
  # dans l'avant-veille une fois par an.
  def yesterday_activity!
    eve = Time.zone.yesterday
    Event.update_all(created_at: Time.zone.local(eve.year, eve.month, eve.day, 12, 0))
  end
end
