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
    @auteur = users(:two)
  end

  test "le résumé porte l'activité de la veille, projets étoilés en tête" do
    ateliers = projet_avec_activite("Ateliers", "Programme d'automne")
    zonage   = projet_avec_activite("Zonage du verger", "Rotation 2027", starred: true)
    hier!

    assert_empty Notification.unread.where(recipient: @user), "le mail doit partir SANS notification non lue"

    mail = DigestMailer.daily(@user)
    corps = mail.html_part ? mail.html_part.body.to_s : mail.body.to_s

    assert_equal [ @user.email_address ], mail.to
    # Le corps est du HTML : l'apostrophe y est échappée, on compare donc au même
    # échappement plutôt qu'à la chaîne nue.
    assert_includes corps, ERB::Util.html_escape("Programme d'automne")
    assert_includes corps, "Rotation 2027"
    assert_operator corps.index(zonage.name), :<, corps.index(ateliers.name),
      "le projet étoilé passe devant l'alphabet — sinon « Ateliers » ouvrirait le résumé"
  end

  test "aucune activité la veille : aucun mail, même avec des notifications non lues" do
    projet = projet_avec_activite("Cercle IT", "Migration du serveur") # activité d'AUJOURD'HUI
    Notification.create!(recipient: @user, actor: @auteur, kind: "mention",
                         recording: projet.recordings.first, read_at: nil)

    assert DailyDigest.new(user: @user).empty?
    assert_nil DigestMailer.daily(@user).subject
  end

  test "a line about an email leads to its conversation, only with the Mail lens" do
    projet_avec_activite("Ateliers", "Programme d'automne")
    hier!
    mailbox = Mailbox.create!(hub: @hub, email_address: "wallonie@exemple.org", name: "Wallonie", color: "plum", status: "active", refresh_token: "1//fake")
    conversation = mailbox.conversations.create!(gmail_thread_id: "t", subject: "La cour de la maison")
    Notification.create!(recipient: @user, actor: @auteur, kind: "mention", hub: @hub, mail_conversation: conversation)
    assert_not_includes DigestMailer.daily(@user).to_s, "La cour de la maison"

    InterfaceGrant.create!(user: @user, hub: @hub, interface: "mail", granted_by: @user)
    parts = DigestMailer.daily(@user).parts.map { |part| part.decoded.force_encoding("UTF-8") }
    assert(parts.all? { |part| part.include?("La cour de la maison") })
    assert(parts.any? { |part| part.include?("/ouvrir/mail/#{conversation.id}") })
  end

  test "le sujet compte les nouveautés de mes projets, pas les notifications" do
    projet_avec_activite("Ateliers", "Programme d'automne")
    hier!

    # Un message posté, c'est UN objet qui a bougé.
    assert_equal 1, DailyDigest.new(user: @user).touched_count
    assert_equal "My Semisto : 1 nouveauté dans tes projets", DigestMailer.daily(@user).subject
  end

  test "membre de deux hubs : un seul mail, un bloc par hub nommé" do
    projet_avec_activite("Ateliers", "Programme d'automne")
    projet_avec_activite("Vergers", "Taille d'hiver", hub: hubs(:catalunya))
    hier!

    mail = DigestMailer.daily(@user)
    corps = mail.html_part ? mail.html_part.body.to_s : mail.body.to_s
    assert_includes corps, hubs(:wallonie).name
    assert_includes corps, hubs(:catalunya).name
  end

  test "l'activité d'un projet fermé dont on n'est pas membre reste dehors" do
    prive = Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle",
                            creator: @auteur, access: "invite_only")
    board = prive.install_tool!(kind: "message_board", name: "Annonces", creator: @auteur).root_recording
    Recording.compose!(bucket: prive, creator: @auteur, parent: board, recordable: Message.new, title: "Secret")
           .record_event!(actor: @auteur, action: "created")
    hier!

    # `users(:two)` est simple membre du hub : il ne voit pas le projet fermé.
    assert DailyDigest.new(user: @auteur).empty?
  end

  private

  # Un projet, un message — donc de l'activité — et l'appartenance de @user.
  def projet_avec_activite(nom, titre, starred: false, hub: @hub)
    projet = Project.create!(hub: hub, name: nom, kind: "circle", creator: @auteur)
    projet.project_memberships.find_or_create_by!(user: @user) { |m| m.starred = starred }
    board = projet.install_tool!(kind: "message_board", name: "Annonces", creator: @auteur).root_recording
    message = Recording.compose!(bucket: projet, creator: @auteur, parent: board, recordable: Message.new, title: titre)
    message.record_event!(actor: @auteur, action: "created")
    projet
  end

  # Toute l'activité déjà produite bascule à HIER, midi — l'heure évite les bords
  # de journée et les sauts d'heure d'été, qui feraient tomber un `1.day.ago` nu
  # dans l'avant-veille une fois par an.
  def hier!
    veille = Time.zone.yesterday
    Event.update_all(created_at: Time.zone.local(veille.year, veille.month, veille.day, 12, 0))
  end
end
