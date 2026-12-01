require "test_helper"

# ISC-44 — the "calm" notification engine: Shhh (mute) respected, boosts coalesced
# (batché 3 h) rather than pinged per-event.
class CalmNotificationsTest < ActiveSupport::TestCase
  include WebPushTestHelper # `capturing_pushes` — partagé avec les pings (ISC-66)

  setup do
    @hub = hubs(:wallonie)
    @author = users(:one)
    @subscriber = users(:two)
    @project = Project.create!(hub: @hub, name: "Calm", kind: "circle", creator: @author)
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @author)
    @message = Recording.compose!(bucket: @project, creator: @author, parent: board.root_recording,
                                  recordable: Message.new, title: "Sujet")
    @message.subscribe!(@subscriber)
    @subscriber.update!(boost_notifications: true) # opt-in aux notifs de boost (ISC-189)
  end

  test "Shhh: a muted actor's comment notification is suppressed" do
    @subscriber.mutes.create!(muted: @author)
    assert_no_difference -> { Notification.where(recipient: @subscriber).count } do
      @message.comment!(creator: @author, body: "coucou")
    end
  end

  test "a non-muted actor still notifies normally" do
    assert_difference -> { Notification.where(recipient: @subscriber, kind: "comment").count }, 1 do
      @message.comment!(creator: @author, body: "coucou")
    end
  end

  test "boosts are coalesced: at most one boost notification per 3h window" do
    assert_difference -> { Notification.where(recipient: @subscriber, kind: "boost").count }, 1 do
      @message.boost!(booster: @author, content: "👍")
      @message.boost!(booster: @author, content: "🎉") # within window → coalesced
    end
  end

  test "after the coalesce window a new boost notification is created" do
    @message.boost!(booster: @author, content: "👍")
    travel 4.hours do
      assert_difference -> { Notification.where(recipient: @subscriber, kind: "boost").count }, 1 do
        @message.boost!(booster: @author, content: "🔥")
      end
    end
  end

  # #794 — la ligne de partage entre « Chut… » et le mute, prouvée des deux côtés.
  # Shhh met en PAUSE (la notification naît, l'alerte se tait) ; le mute SUPPRIME
  # (« je ne veux plus rien de cette personne » n'est pas « pas maintenant »).
  test "#794 — pendant « Chut… » la notification est créée, mais aucun push ne part" do
    @subscriber.update!(web_push_enabled: true)
    @subscriber.silence_notifications!

    pushes = capturing_pushes do
      assert_difference -> { Notification.where(recipient: @subscriber, kind: "comment").count }, 1 do
        @message.comment!(creator: @author, body: "coucou")
      end
    end
    assert_empty pushes, "« Chut… » coupe le canal qui interrompt, comme les heures calmes"
    assert Notification.where(recipient: @subscriber, kind: "comment").order(:created_at).last.unread?
  end

  test "#794 — à la levée du silence, le push repart pour les notifications suivantes" do
    @subscriber.update!(web_push_enabled: true)
    @subscriber.silence_notifications!
    @message.comment!(creator: @author, body: "pendant le silence")

    @subscriber.unsilence_notifications!
    pushes = capturing_pushes do
      @message.comment!(creator: @author, body: "après le silence")
    end
    assert_includes pushed_users(pushes), @subscriber
    assert_equal 2, Notification.where(recipient: @subscriber, kind: "comment").count,
      "celle reçue pendant le silence est toujours là — elle a été différée, pas jetée"
  end

  test "#794 — le mute d'une personne reste une SUPPRESSION, et c'est délibéré" do
    @subscriber.silence_notifications! # même sous silence, le mute prime
    @subscriber.mutes.create!(muted: @author)
    assert_no_difference -> { Notification.where(recipient: @subscriber).count } do
      @message.comment!(creator: @author, body: "coucou")
    end
  end

  # Nommé « Shhh » à l'origine, mais c'est bien le MUTE qu'il exerce — et depuis
  # #794 les deux ne font plus la même chose. Le nom dit désormais ce qu'il teste.
  test "boost notifications also respect a muted actor" do
    @subscriber.mutes.create!(muted: @author)
    assert_no_difference -> { Notification.where(recipient: @subscriber, kind: "boost").count } do
      @message.boost!(booster: @author, content: "👍")
    end
  end

  # #108 (Work Can Wait) — the "Quoi/Comment/Quand" preferences applied at the
  # single notify! choke point.

  test "Quoi: a muted kind creates no in-app notification" do
    @subscriber.update!(muted_notification_kinds: [ "comment" ])
    assert_no_difference -> { Notification.where(recipient: @subscriber).count } do
      @message.comment!(creator: @author, body: "coucou")
    end
  end

  test "Comment: disabling web push still creates the in-app notification but sends no push" do
    @subscriber.update!(web_push_enabled: false)
    pushes = capturing_pushes do
      assert_difference -> { Notification.where(recipient: @subscriber, kind: "comment").count }, 1 do
        @message.comment!(creator: @author, body: "coucou")
      end
    end
    assert_empty pushes, "push must be suspended when web_push_enabled is false"
  end

  test "Quand: inside quiet hours the in-app notification is created but push is suspended" do
    @subscriber.update!(quiet_hours_enabled: true, timezone: "Brussels",
                        quiet_hours_start: "22:00", quiet_hours_end: "07:00")
    # 23:30 UTC == 00:30 Brussels → inside the quiet window.
    pushes = nil
    travel_to Time.utc(2026, 1, 1, 23, 30) do
      pushes = capturing_pushes do
        assert_difference -> { Notification.where(recipient: @subscriber, kind: "comment").count }, 1 do
          @message.comment!(creator: @author, body: "coucou")
        end
      end
    end
    assert_empty pushes, "push must be suspended during quiet hours"
  end

  test "push is sent normally outside quiet hours with web push on" do
    @subscriber.update!(web_push_enabled: true, quiet_hours_enabled: false)
    pushes = capturing_pushes do
      @message.comment!(creator: @author, body: "coucou")
    end
    assert_equal 1, pushes.size
  end

  # #132 — Portée restreinte : seuls @mentions/assignations directes passent ; le
  # reste (commentaires, boosts…) est tu, même in-app.
  test "Portée restreinte: un commentaire ambiant ne crée aucune notification" do
    @subscriber.update!(notification_scope: "mentions_only")
    assert_no_difference -> { Notification.where(recipient: @subscriber).count } do
      @message.comment!(creator: @author, body: "coucou")
    end
  end

  test "Portée restreinte: une @mention passe toujours" do
    @subscriber.update!(notification_scope: "mentions_only")
    assert_difference -> { Notification.where(recipient: @subscriber, kind: "mention").count }, 1 do
      @message.comment!(creator: @author, body: "hello", mentioned: [ @subscriber ])
    end
  end

  test "Portée 'tout': un commentaire ambiant notifie normalement" do
    @subscriber.update!(notification_scope: "all")
    assert_difference -> { Notification.where(recipient: @subscriber, kind: "comment").count }, 1 do
      @message.comment!(creator: @author, body: "coucou")
    end
  end

  # #132 — Jours travaillés : un jour non coché est calme toute la journée (push différé).
  test "Jours: un jour non travaillé suspend le push toute la journée" do
    # 2026-01-01 est un jeudi (wday 4). On ne coche PAS le jeudi.
    @subscriber.update!(quiet_hours_enabled: true, timezone: "Brussels",
                        quiet_hours_days: [ 1, 2, 3, 5, 6, 0 ]) # jeudi (4) exclu
    pushes = nil
    travel_to Time.utc(2026, 1, 1, 12, 0) do # midi, hors de toute fenêtre calme horaire
      pushes = capturing_pushes do
        assert_difference -> { Notification.where(recipient: @subscriber, kind: "comment").count }, 1 do
          @message.comment!(creator: @author, body: "coucou")
        end
      end
    end
    assert_empty pushes, "le push doit être suspendu un jour non travaillé"
  end

  test "Jours: un jour travaillé hors fenêtre horaire laisse passer le push" do
    @subscriber.update!(quiet_hours_enabled: true, timezone: "Brussels",
                        quiet_hours_days: [ 1, 2, 3, 4, 5, 6, 0 ], # jeudi inclus
                        quiet_hours_start: "22:00", quiet_hours_end: "07:00")
    pushes = nil
    travel_to Time.utc(2026, 1, 1, 12, 0) do # jeudi midi → hors fenêtre calme
      pushes = capturing_pushes do
        @message.comment!(creator: @author, body: "coucou")
      end
    end
    assert_equal 1, pushes.size
  end
end
