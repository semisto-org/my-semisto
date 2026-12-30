require "test_helper"

# Digest quotidien coupé par défaut (2026-07-23) : seuls les utilisateurs avec
# daily_digest_enabled reçoivent l'email.
class DigestJobScopeTest < ActiveJob::TestCase
  # #803 — la porte est le FLAG, et le contenu est l'activité de la veille : les
  # deux personnes de ce test voient la même chose bouger, seul le flag les sépare.
  test "n'envoie qu'aux utilisateurs avec le flag" do
    on  = users(:one).tap { |u| u.update!(daily_digest_enabled: true) }
    off = users(:two).tap { |u| u.update!(daily_digest_enabled: false) }

    # Boucle « emails utiles » (2026-09-27) — le résumé ne lit plus les gestes
    # de son lecteur ni les projets dont il n'est pas membre : l'auteur est donc
    # une TROISIÈME personne, et les deux lecteurs sont membres du projet.
    author = User.create!(email_address: "camille-scope@example.org", password: "password123")
    project = Project.create!(hub: hubs(:wallonie), name: "Cercle IT", kind: "circle", creator: author,
                             access: "all_access")
    [ on, off ].each { |u| project.project_memberships.create!(user: u) }
    board = project.install_tool!(kind: "message_board", name: "Annonces", creator: author).root_recording
    Recording.compose!(bucket: project, creator: author, parent: board, recordable: Message.new, title: "Sujet")
             .record_event!(actor: author, action: "created")
    eve = Time.zone.yesterday
    Event.update_all(created_at: Time.zone.local(eve.year, eve.month, eve.day, 12, 0))

    assert_not DailyDigest.new(user: off).empty?, "le contenu existe pour les deux — seul le flag tranche"
    assert_enqueued_jobs 1, only: ActionMailer::MailDeliveryJob do
      DigestJob.perform_now
    end
  end
end
