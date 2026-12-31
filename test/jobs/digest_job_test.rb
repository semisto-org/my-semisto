require "test_helper"

class DigestJobTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @author = users(:two)
    @recipient = users(:one)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @author)
    @project.project_memberships.find_or_create_by!(user: @recipient)
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @author).root_recording
    message = Recording.compose!(bucket: @project, creator: @author, parent: board, recordable: Message.new, title: "Sujet")
    message.record_event!(actor: @author, action: "created")
    # creates an unread "mention" notification for @recipient
    message.comment!(creator: @author, body: "<div>@one coucou</div>", mentioned: [ @recipient ])
  end

  # #803 — le déclencheur, c'est l'ACTIVITÉ de la veille. Il l'était si peu
  # jusqu'ici que ce test passait sur une activité du JOUR MÊME et une notification
  # non lue : deux choses dont le résumé de la veille ne parle pas.
  test "the digest job enqueues a mail when there was activity yesterday" do
    @recipient.update!(daily_digest_enabled: true) # digest coupé par défaut (2026-07-23)
    yesterday_activity!

    assert_enqueued_emails 1 do
      DigestJob.perform_now
    end
  end

  test "the digest job goes out even when every notification has been read" do
    @recipient.update!(daily_digest_enabled: true)
    Notification.where(recipient: @recipient).update_all(read_at: Time.current)
    yesterday_activity!

    assert_empty Notification.unread.where(recipient: @recipient)
    assert_enqueued_emails 1 do
      DigestJob.perform_now
    end
  end

  test "no activity yesterday, no mail — an unread notification is not enough" do
    @recipient.update!(daily_digest_enabled: true)

    assert Notification.unread.where(recipient: @recipient).exists?, "l'activité, elle, est d'aujourd'hui"
    assert_enqueued_emails 0 do
      DigestJob.perform_now
    end
  end

  private

  def yesterday_activity!
    eve = Time.zone.yesterday
    Event.update_all(created_at: Time.zone.local(eve.year, eve.month, eve.day, 12, 0))
  end
end
