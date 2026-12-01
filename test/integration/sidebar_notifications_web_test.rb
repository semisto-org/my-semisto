require "test_helper"

# ISC-191→200 — Notifications sidebar (overlay « Pings + Notifications », article 1150).
# Server side + UI structure. Visual/animation polish is verified by Michael (Playwright);
# here we prove the server contract and the rendered structure (data-testid markers).
class SidebarNotificationsWebTest < ActionDispatch::IntegrationTest
  setup do
    @one = users(:one)        # admin in wallonie AND catalunya (multi-hub)
    @two = users(:two)        # member in wallonie
    @wallonie = hubs(:wallonie)
    @catalunya = hubs(:catalunya)

    @project = Project.create!(hub: @wallonie, name: "Cercle IT", kind: "circle", creator: @one)
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @one)
    @message = Recording.compose!(bucket: @project, creator: @one, parent: board.root_recording,
                                  recordable: Message.new, title: "Sujet wallon")

    sign_in_as @one
    post switch_hub_path(@wallonie)
  end

  # ISC-191 — the overlay panel is present on every internal page (rendered in the
  # layout). Toggling is client-side (Shift+S), so we assert the structural anchors
  # exist; the open/close animation is Michael's.
  test "ISC-191 — the sidebar overlay is rendered in the shell" do
    get root_path
    assert_response :success
    assert_select "[data-testid=notifications-sidebar]", 1, "the overlay panel itself"
    assert_select "[data-controller~=notifications-sidebar]", 1, "Stimulus controller wired"
  end

  # Le bouton flottant a été retiré le 2026-08-15 (doublon), et le 2026-08-17 les
  # notifications sont MONTÉES dans l'en-tête (parité Basecamp) : le lanceur de
  # droite ouvre la barre latérale, la barre du bas ne porte plus ce lien. Le test
  # épingle les deux retraits ET le nouveau chemin visible.
  test "le lanceur vit dans l'en-tête, ni bouton flottant ni lien de barre" do
    get root_path
    assert_response :success
    assert_select "[data-testid=notifications-opener]", 0, "le bouton flottant ne doit plus exister"
    assert_select "header [data-testid=notif-launcher]", 1, "le lanceur de l'en-tête est le chemin visible"
    assert_select "footer a[href=?]", notifications_path, 0, "la barre du bas ne double plus le lanceur"
  end

  # ISC-192 — the ordered sections + empty 'all caught up' message. Les pings
  # ont quitté le panneau pour la Messagerie le 2026-10-05.
  test "ISC-192 — two ordered sections render with an empty state" do
    get panneau_notifications_path
    assert_response :success
    assert_select "[data-testid=notif-section-pings]", 0, "les pings vivent dans la Messagerie"
    assert_select "[data-testid=notif-section-bubbled-up]", 0, "« Remonté » supprimé le 2026-11-16"
    assert_select "[data-testid=notif-section-new-for-you]", 1
    assert_select "[data-testid=notif-section-previous]", 1
    # Order: new-for-you, then previous.
    body = response.body
    i_new = body.index("data-testid=\"notif-section-new-for-you\"")
    i_prev = body.index("data-testid=\"notif-section-previous\"")
    assert i_new < i_prev, "New for you before Previous"
    # Empty 'all caught up' when nothing pushed.
    assert_select "[data-testid=notif-empty]", { minimum: 1 }, "empty 'all caught up' state"
  end

  test "le sélecteur liste les personnes pingables et vise le frame de conversation" do
    get composer_pings_path
    assert_response :success
    assert_select "turbo-frame#ping_composer" do
      assert_select "[data-testid=ping-composer-form][data-turbo-frame=ping_quick_reply]", 1
      assert_select "input[name='user_ids[]']", { minimum: 1 }
      assert_select "[data-testid=ping-composer-send]", 1
    end
  end

  test "« Pinguer ! » depuis la sidebar ouvre la conversation dans la sidebar" do
    post pings_path(from: "sidebar"), params: { user_ids: [ @two.id ] }
    conversation = PingConversation.order(:id).last
    assert_redirected_to quick_reply_ping_path(conversation)
    follow_redirect!
    assert_select "turbo-frame#ping_quick_reply [data-testid=sidebar-chat]", 1
    assert_select "[data-testid=sidebar-chat-back]", 1
    assert_select "[data-testid=quick-reply-open-full]", 1
  end

  # ISC-194 — anatomy of a notification: actor + title + meta (when · project · hub) +
  # unread marker. Clicking opens the full context (link to the recording's project).
  test "ISC-194 — a notification renders actor, title, meta and an unread marker" do
    @message.subscribe!(@one)
    @message.notify!(kind: "comment", actor: @two, recipients: [ @one ])

    get panneau_notifications_path
    assert_response :success
    assert_select "[data-testid=notif-item]", { minimum: 1 }
    assert_select "[data-testid=notif-item] [data-testid=notif-meta]", { minimum: 1 }, "meta line"
    assert_select "[data-testid=notif-item] [data-testid=notif-unread]", { minimum: 1 }, "unread dot/badge"
    assert_match @project.name, response.body
  end

  # 1150 — chaque ligne porte l'avatar de l'acteur + un ••• regroupant lu/non-lu + stop.
  test "1150 — une ligne de notif porte l'avatar de l'acteur et un ••• d'actions" do
    @message.subscribe!(@one)
    @message.notify!(kind: "comment", actor: @two, recipients: [ @one ])

    get panneau_notifications_path
    assert_response :success
    assert_select "[data-testid=notif-item] [data-testid=notif-avatar]", { minimum: 1 }, "avatar de l'acteur"
    assert_select "[data-testid=notif-item] [data-testid=overflow-trigger]", { minimum: 1 }, "••• d'actions"
    assert_select "[data-testid=notif-item] [data-testid=notif-mark-read]", { minimum: 1 }
    assert_select "[data-testid=notif-item] [data-testid=notif-stop]", { minimum: 1 }
  end

  # ISC-195 — multi-hub scoping: the hub is named on each line; no cross-hub leak.
  test "ISC-195 — the hub is named on each notification line and no cross-hub leak" do
    # Notification in wallonie (current hub)
    @message.subscribe!(@one)
    @message.notify!(kind: "comment", actor: @two, recipients: [ @one ])

    # A notification belonging to a recording in CATALUNYA must not appear while in wallonie.
    cat_project = Project.create!(hub: @catalunya, name: "Cercle Cat", kind: "circle", creator: @one)
    cat_board = cat_project.install_tool!(kind: "message_board", name: "Avisos", creator: @one)
    cat_msg = Recording.compose!(bucket: cat_project, creator: @one, parent: cat_board.root_recording,
                                 recordable: Message.new, title: "Tema catala")
    cat_msg.subscribe!(@one)
    cat_msg.notify!(kind: "comment", actor: @one, recipients: [ @one ])

    get panneau_notifications_path
    assert_response :success
    # 2026-11-16 — les notifications sont celles du hub courant : le hub
    # n'est plus écrit sur la ligne.
    assert_select "[data-testid=notif-hub]", 0
    assert_no_match(/Tema catala/, response.body, "catalunya notification must not leak into wallonie")
  end

  # ISC-196 — per-item management: mark read, mark unread, stop notifications, mark all read.
  test "ISC-196 — mark a single notification as read" do
    @message.subscribe!(@one)
    @message.notify!(kind: "comment", actor: @two, recipients: [ @one ])
    notif = Notification.where(recipient: @one).last

    patch notification_path(notif), params: { read: "1" }
    assert_response :redirect
    assert_not_nil notif.reload.read_at, "notification should be marked read"
  end

  test "ISC-196 — mark a read notification back to unread" do
    @message.subscribe!(@one)
    @message.notify!(kind: "comment", actor: @two, recipients: [ @one ])
    notif = Notification.where(recipient: @one).last
    notif.update!(read_at: Time.current)

    patch notification_path(notif), params: { read: "0" }
    assert_response :redirect
    assert_nil notif.reload.read_at, "notification should be back to unread"
  end

  test "ISC-196 — a user can only act on their own notifications (hub/owner isolation)" do
    @message.subscribe!(@two)
    @message.notify!(kind: "comment", actor: @one, recipients: [ @two ])
    others = Notification.where(recipient: @two).last

    # @one is signed in; acting on @two's notification must not succeed (404, not raise).
    patch notification_path(others), params: { read: "1" }
    assert_response :not_found
    assert_nil others.reload.read_at
  end

  test "ISC-196 — 'stop notifications' unsubscribes from the thread (reuses the spine)" do
    @message.subscribe!(@one)
    assert @message.subscribed?(@one)
    @message.notify!(kind: "comment", actor: @two, recipients: [ @one ])

    assert_difference -> { @message.subscriptions.where(user: @one).count }, -1 do
      delete subscription_path(@message)
    end
    assert_not @message.reload.subscribed?(@one), "stop notifications removes the subscription"
  end

  test "ISC-196 — 'Mark all as read' clears every unread notification" do
    @message.subscribe!(@one)
    @message.notify!(kind: "comment", actor: @two, recipients: [ @one ])
    assert_equal 1, Notification.where(recipient: @one, read_at: nil).count

    post read_all_notifications_path
    assert_response :redirect
    assert_equal 0, Notification.where(recipient: @one, read_at: nil).count
  end

  # ISC-197 — global silence ('Shhh…'): toggling silences the calm pipeline.
  test "ISC-197 — Shhh silences the user, and the calm pipeline skips them" do
    assert_not @one.reload.notifications_silenced?

    post notifications_silence_path
    assert_response :redirect
    assert @one.reload.notifications_silenced?, "Shhh sets the silenced state"

    # #794 — pendant le silence, la notification EXISTE (elle est différée, pas
    # perdue). Ce qui se tait, c'est l'alerte : ni push, ni ligne qui surgit.
    @message.subscribe!(@one)
    assert_difference -> { Notification.where(recipient: @one).count }, 1 do
      @message.notify!(kind: "comment", actor: @two, recipients: [ @one ])
    end
    assert Notification.where(recipient: @one).order(:created_at).last.unread?,
      "une notification reçue pendant le silence attend, non lue"
  end

  # #794 — et elle se retrouve à la levée du silence : c'est la promesse même de
  # « Chut… ». Avant, une après-midi de silence effaçait tout ce qui était arrivé.
  test "#794 — les notifications reçues pendant « Chut… » sont là à la levée" do
    @one.silence_notifications!
    @message.subscribe!(@one)
    @message.notify!(kind: "comment", actor: @two, recipients: [ @one ])

    delete notifications_silence_path
    assert_not @one.reload.notifications_silenced?

    get panneau_notifications_path
    assert_response :success
    assert_select "[data-testid=notif-section-new-for-you]"
    assert_includes Notification.where(recipient: @one, read_at: nil).pluck(:kind), "comment",
      "à la levée du silence, ce qui est arrivé pendant est là, non lu"
  end

  test "ISC-197 — un-silencing ('Silencing notifications' off) restores notifications" do
    @one.silence_notifications!
    assert @one.reload.notifications_silenced?

    delete notifications_silence_path
    assert_response :redirect
    assert_not @one.reload.notifications_silenced?

    @message.subscribe!(@one)
    assert_difference -> { Notification.where(recipient: @one).count }, 1 do
      @message.notify!(kind: "comment", actor: @two, recipients: [ @one ])
    end
  end

  # ISC-199 — free-text Filter… field at the bottom of the panel.
  test "ISC-199 — a free-text Filter field is present" do
    get root_path
    assert_response :success
    assert_select "[data-testid=notif-filter]", 1, "Filter… text field"
  end

  # ISC-200 — anti: only pushed items (pings / directed notifications / bubbled-up).
  # Ambient activity stays pull (it must NOT appear in the sidebar).
  test "ISC-200 — ambient activity is not pushed into the sidebar" do
    # An Event record on the project (ambient activity) — recorded via record_event!,
    # never via notify! → must not create a Notification, hence never in the sidebar.
    assert_no_difference -> { Notification.where(recipient: @one).count } do
      @message.record_event!(actor: @two, action: "commented", details: {})
    end
    get root_path
    assert_response :success
    # The sidebar's 'new for you' shows pushed notifications only — none here.
    assert_equal 0, Notification.where(recipient: @one, read_at: nil).count
  end

  # 1150 — parité d'agencement avec le golden : « Shhh… » est une rangée EN BAS
  # (après le Filter), pas dans l'en-tête ; et « Tout marquer lu » est dans la
  # section « New for you ».
  test "1150 — Shhh est sous le Filter et Mark-all-read est dans New for you" do
    @message.notify!(kind: "comment", actor: @two, recipients: [ @one ])
    get root_path
    assert_response :success

    # Shhh présent et positionné APRÈS le champ Filter dans le DOM (rangée du bas).
    assert_select "[data-testid=notif-silence]", 1
    body = response.body
    assert body.index('data-testid="notif-filter"') < body.index('data-testid="notif-silence"'),
           "« Shhh… » doit être rendu après le champ Filter (rangée du bas)"

    # « Tout marquer lu » dans la section New for you (pas dans l'en-tête) —
    # qui vit dans le corps de la sidebar, chargé à l'ouverture (Vitesse).
    get panneau_notifications_path
    assert_select "[data-testid=notif-section-new-for-you] [data-testid=notif-mark-all-read]", 1
  end

  # ISC-197 / art. 1131 — les raccourcis livrés ce soir sont DOCUMENTÉS dans le
  # panneau d'aide : un raccourci que personne ne peut découvrir n'existe pas.
  test "the shortcuts help lists Shift+Z (Shhh) and Shift+P (new ping)" do
    get root_path

    assert_response :success
    assert_select "[data-testid=kbd-help]" do
      assert_select "kbd", text: "Z"
      assert_select "kbd", text: "P"
    end
    assert_match I18n.t("ui.kbd_silence"), response.body
    assert_match I18n.t("ui.kbd_new_ping"), response.body
  end

  # Comparaison section par section avec leur sidebar (2026-08-01,
  # `/my/sidebar/readings`). Chez eux une ligne mène à CE dont elle parle, et son
  # ··· portait « Bubble up… » (supprimé le 2026-11-16).
  test "une ligne de la sidebar mène à l'élément, pas au projet qui l'héberge" do
    n = Notification.create!(recipient: @one, actor: @two, recording: @message, kind: "comment")

    get panneau_notifications_path
    assert_response :success

    # Depuis le 2026-08-17 la ligne passe par `open` — consommer, c'est lire :
    # la notification se marque LUE puis mène à CE dont elle parle.
    hrefs = css_select("turbo-frame#notifications_sidebar_corps [data-testid=notif-item] a").map { |a| a["href"] }
    assert_includes hrefs, open_notification_path(n)
    assert_not_includes hrefs, project_path(@project),
      "atterrir sur l'accueil du projet, c'est perdre l'endroit qu'on venait voir"

    get open_notification_path(n)
    assert_redirected_to message_path(@message)
    assert n.reload.read_at.present?, "la ligne consommée est marquée lue"
  end

  test "le ··· d'une ligne ne propose plus « Remonter… »" do
    Notification.create!(recipient: @one, actor: @two, recording: @message, kind: "comment")

    get panneau_notifications_path
    assert_select "[data-testid=notif-item] [data-testid=notif-bubble-preset]", 0
  end

  # Michael, 2026-11-16 — « Nouveautés pour toi » groupées PAR PROJET : le nom
  # du projet en tête de groupe, et un « Tout marquer lu » par projet.
  test "les nouveautés se groupent par projet, le projet en en-tête" do
    autre = Project.create!(hub: @wallonie, name: "Verger d'Erpent", kind: "circle", creator: @one)
    autre.project_memberships.create!(user: @one)
    board = autre.install_tool!(kind: "message_board", creator: @one).root_recording
    sujet = Recording.compose!(bucket: autre, creator: @two, parent: board, recordable: Message.new, title: "Taille d'hiver")
    Notification.create!(recipient: @one, actor: @two, recording: @message, kind: "comment")
    Notification.create!(recipient: @one, actor: @two, recording: sujet, kind: "comment")
    Notification.create!(recipient: @one, actor: @two, recording: @message, kind: "message")

    get panneau_notifications_path
    assert_response :success
    assert_select "[data-testid=notif-section-new-for-you] [data-testid=notif-group]", 2
    assert_select "##{Notification.group_dom_id(@project.id)} [data-testid=notif-item]", 2
    assert_select "##{Notification.group_dom_id(autre.id)} [data-testid=notif-group-project]", text: /Verger d'Erpent/
    assert_select "##{Notification.group_dom_id(autre.id)} [data-testid=notif-group-mark-read]", 1
    # Dans un groupe, la ligne ne répète pas le projet.
    assert_select "[data-testid=notif-section-new-for-you] [data-testid=notif-project]", 0
  end

  test "« Tout marquer lu » d'un projet ne lit que ce projet" do
    autre = Project.create!(hub: @wallonie, name: "Verger d'Erpent", kind: "circle", creator: @one)
    board = autre.install_tool!(kind: "message_board", creator: @one).root_recording
    sujet = Recording.compose!(bucket: autre, creator: @two, parent: board, recordable: Message.new, title: "Taille d'hiver")
    ici = Notification.create!(recipient: @one, actor: @two, recording: @message, kind: "comment")
    ailleurs = Notification.create!(recipient: @one, actor: @two, recording: sujet, kind: "comment")

    post read_all_notifications_path(group: @project.id), headers: { "Accept" => "text/vnd.turbo-stream.html" }
    assert_response :success
    assert ici.reload.read?, "le projet visé est lu"
    assert ailleurs.reload.unread?, "l'autre projet reste à lire"
    assert_select "turbo-stream[action=remove][targets=?]", ".#{Notification.group_dom_id(@project.id).tr('_', '-')}"
  end

  test "« Tout marquer lu » ne touche pas aux notifications d'un autre hub" do
    cat_project = Project.create!(hub: @catalunya, name: "Cercle Cat", kind: "circle", creator: @one)
    cat_board = cat_project.install_tool!(kind: "message_board", name: "Avisos", creator: @one)
    cat_msg = Recording.compose!(bucket: cat_project, creator: @one, parent: cat_board.root_recording,
                                 recordable: Message.new, title: "Tema catala")
    la_bas = Notification.create!(recipient: @one, actor: @two, recording: cat_msg, kind: "comment")
    ici = Notification.create!(recipient: @one, actor: @two, recording: @message, kind: "comment")

    post read_all_notifications_path
    assert ici.reload.read?
    assert la_bas.reload.unread?, "la Catalogne garde ses nouveautés pour quand on y passe"
  end

  test "la page « Hey ! » et la sidebar rendent la MÊME ligne" do
    # C'est la duplication qui avait laissé la sidebar en arrière : la page savait
    # mener à l'élément, la sidebar non. Une seule source, donc.
    page = File.read(Rails.root.join("app/views/notifications/index.html.erb"))
    assert_includes page, "shared/notification_item",
      "la page « Hey ! » doit rendre le partial partagé, pas sa propre copie de la ligne"
  end

  # Un panneau de ··· en position absolue est ROGNÉ par tout ancêtre qui ne
  # laisse pas déborder. La page « Hey ! » rendait ses lignes dans des sections
  # `overflow-hidden` (là pour les coins arrondis) : le bas du menu — « Remonter »
  # et « Couper les notifications » — était invisible ET inatteignable.
  #
  # Aucun test HTML ne mesure un rognage : celui-ci garde donc la CAUSE. Les deux
  # sections qui portent des lignes ne doivent pas rogner.
  test "les sections qui portent un ··· ne rognent pas son panneau" do
    source = File.read(Rails.root.join("app/views/notifications/index.html.erb"))
    lignes = source.lines.each_with_index.select { |l, _| l.include?("<section") }

    portant_un_menu = lignes.select do |ligne, i|
      # la section porte des lignes de notification si elle appelle notif_row
      # ou la liste groupée par projet (2026-11-16).
      suite = source.lines[i, 12].join
      suite.include?("notif_row.call") || suite.include?("shared/notif_new_for_you_list")
    end

    assert_equal 2, portant_un_menu.size, "deux sections portent les lignes (nouveautés + précédents)"
    portant_un_menu.each do |ligne, i|
      assert_not ligne.include?("overflow-hidden"),
        "ligne #{i + 1} : cette section porte un ··· et le rognerait — " \
        "les coins arrondis ne valent pas un menu inatteignable"
    end
  end
  # 2026-09-15 — marquer lu depuis la sidebar ne recharge PAS la page : Turbo
  # reçoit un flux qui retire la ligne partout où elle est rendue (sélecteur,
  # pas id — « Hey ! » la porte deux fois) et la range dans « Précédents ».
  test "marquer lu répond en turbo_stream : la ligne change de section sans rechargement" do
    @message.subscribe!(@one)
    @message.notify!(kind: "comment", actor: @two, recipients: [ @one ])
    notif = Notification.where(recipient: @one).last

    patch notification_path(notif), params: { read: "1" }, headers: { "Accept" => "text/vnd.turbo-stream.html" }
    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_select "turbo-stream[action=remove][targets='##{ActionView::RecordIdentifier.dom_id(notif)}']", 1
    assert_select "turbo-stream[action=prepend][targets='.notif-previous-list'] [data-testid=notif-item]", 1
    assert_select "turbo-stream[action=prepend][targets='.notif-previous-list'] [data-testid=notif-unread]", 0,
      "rangée dans « Précédents », la ligne n'a plus de pastille"
    assert_select "turbo-stream[action=replace][target=notifications_launcher]", 1, "le badge se met à jour dans la foulée"
    assert notif.reload.read?
  end

  test "marquer non lu répond en turbo_stream : la ligne remonte dans « Nouveau pour toi »" do
    @message.subscribe!(@one)
    @message.notify!(kind: "comment", actor: @two, recipients: [ @one ])
    notif = Notification.where(recipient: @one).last
    notif.update!(read_at: Time.current)

    patch notification_path(notif), params: { read: "0" }, headers: { "Accept" => "text/vnd.turbo-stream.html" }
    assert_response :success
    assert_select "turbo-stream[action=remove][targets='##{ActionView::RecordIdentifier.dom_id(notif)}']", 1
    assert_select "turbo-stream[action=prepend][targets='.notif-new-for-you-list'] [data-testid=notif-unread]", 1
    assert notif.reload.unread?
  end

  # Les listes que le flux cible existent TOUJOURS, même vides — sidebar et
  # page « Hey ! » — sinon un `prepend_all` n'aurait nulle part où poser la ligne.
  test "les listes cibles du flux existent même vides, dans la sidebar et sur « Hey ! »" do
    Notification.where(recipient: @one).delete_all
    # Vitesse (2026-10-19) — la sidebar charge son corps à part : on lit
    # chacune des deux surfaces à son adresse.
    get notifications_path
    assert_response :success
    assert_select "ul.notif-new-for-you-list", 1, "page « Hey ! »"
    assert_select "ul.notif-previous-list", 1, "page « Hey ! »"
    get panneau_notifications_path
    assert_response :success
    assert_select "ul.notif-new-for-you-list", 1, "corps de la sidebar"
    assert_select "ul.notif-previous-list", 1, "corps de la sidebar"
  end
end
