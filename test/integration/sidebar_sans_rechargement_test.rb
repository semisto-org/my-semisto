require "test_helper"

# ISC-1350→1356 (#1274) — « PLUS AUCUN RECHARGEMENT DE PAGE », côté serveur.
#
# Michael, 2026-09-17 : « Quand on marque une notification "lue", la page
# complète est rechargée, ce qui n'est pas user-friendly. » Toutes les actions de
# la sidebar étaient des `button_to` dont le contrôleur répondait par
# `redirect_back` : Turbo suivait la redirection, re-rendait toute la page,
# refermait le panneau (son état ouvert est côté client) et affichait un flash
# pour un geste dont le résultat aurait dû se voir sur place.
#
# Ce banc tient les DEUX moitiés du contrat, parce qu'une seule ne prouverait
# rien : le flux `turbo_stream` existe ET vise les bonnes cibles, et le chemin
# HTML (sans JS, et pour les autres appelants du même contrôleur) redirige
# encore. Le banc système, lui, prouve l'absence de `turbo:load`.
class SidebarSansRechargementTest < ActionDispatch::IntegrationTest
  TURBO = { "Accept" => "text/vnd.turbo-stream.html" }.freeze

  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    @projet = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @moi)
    board = @projet.install_tool!(kind: "message_board", name: "Annonces", creator: @moi)
    @message = Recording.compose!(bucket: @projet, creator: @moi, parent: board.root_recording,
                                  recordable: Message.new, title: "Point météo")
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def notifier(kind: "comment", lue: false)
    Notification.create!(recipient: @moi, actor: @autre, recording: @message,
                         kind: kind, hub: @hub, read_at: (Time.current if lue))
  end

  # ── ISC-1350 — marquer lue / non lue ───────────────────────────────────────

  test "ISC-1350 — marquer lue éteint la pastille de la sidebar sur place" do
    n = notifier
    patch notification_path(n), params: { read: "1" }, headers: TURBO

    assert_response :success
    assert_select "turbo-stream[action=replace][target=sidebar_pill]", 1,
      "la pastille d'en-tête a une adresse, et son point rouge s'éteint sans rechargement"
    assert_select "turbo-stream[action=replace][target=notif_new_for_you_header]", 1,
      "« Tout marquer lu » s'en va avec la dernière non-lue"
    assert_select "turbo-stream[action=replace][target=sidebar_pill] [data-testid=sidebar-pill-dot]", 0,
      "plus rien de non lu : le point ne se rend pas"
  end

  test "ISC-1350 — le chemin HTML redirige encore (sans JS, rien ne change)" do
    n = notifier
    patch notification_path(n), params: { read: "1" }, headers: { "Accept" => "text/html" }

    assert_response :redirect
    assert n.reload.read?
  end

  # `format.turbo_stream` AVANT `format.html` : une requête Turbo accepte les
  # deux, c'est l'ORDRE du `respond_to` qui tranche. Le piège est mesuré sur ce
  # projet et cette assertion est ce qui l'empêche de revenir.
  test "ISC-1350 — l'ordre du respond_to tranche pour une requête Turbo complète" do
    n = notifier
    patch notification_path(n), params: { read: "1" },
          headers: { "Accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml" }

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
  end

  # ── ISC-1351 — tout marquer lu ─────────────────────────────────────────────

  test "ISC-1351 — « Tout marquer lu » vide les listes et range les lignes sans rechargement" do
    trois = 3.times.map { notifier }

    post read_all_notifications_path, headers: TURBO

    assert_response :success
    assert_select "turbo-stream[action=remove][targets=?]",
      ".notif-new-for-you-list [data-testid=notif-group]", 1,
      "on VIDE les deux listes (page « Hey ! » et sidebar) au lieu de les remplacer : " \
      "un replace par sélecteur donnerait le même id aux deux copies"
    assert_select "turbo-stream[action=prepend][targets='.notif-previous-list']", 3,
      "chaque ligne lue rejoint « Précédentes »"
    assert_select "turbo-stream[action=replace][target=notif_new_for_you_header]", 1
    assert_select "turbo-stream[action=replace][target=sidebar_pill]", 1
    assert trois.all? { |n| n.reload.read? }
  end

  test "ISC-1351 — les lignes rangées arrivent dans l'ordre, la plus récente en tête" do
    vieille = notifier
    vieille.update_columns(created_at: 3.days.ago)
    recente = notifier

    post read_all_notifications_path, headers: TURBO

    corps = response.body
    assert corps.index(dom_id(vieille)) < corps.index(dom_id(recente)),
      "chaque ligne part en `prepend` : la DERNIÈRE posée finit en tête, " \
      "donc la plus récente doit être écrite en dernier"
  end

  test "ISC-1351 — le chemin HTML redirige encore" do
    notifier
    post read_all_notifications_path, headers: { "Accept" => "text/html" }
    assert_redirected_to notifications_path
  end

  # ── ISC-1352 — « Remonter » a été supprimé le 2026-11-16 ─────────────────

  # ── ISC-1353 — stop notifications, Chut… ───────────────────────────────────

  test "ISC-1353 — « Couper les notifications » confirme sur la ligne, qui reste" do
    n = notifier
    @message.subscribe!(@moi)

    delete subscription_path(@message, notification_id: n.id), headers: TURBO

    assert_response :success
    assert_select "turbo-stream[action=replace][target=?]", "notif_confirmation_#{n.id}", 1
    assert_select "turbo-stream[action=remove]", 0,
      "ce qu'on a reçu, on l'a reçu : la ligne ne bouge pas"
    assert_not @message.subscriptions.exists?(user: @moi)
  end

  test "ISC-1353 — la cloche d'une page d'enregistrement garde sa redirection" do
    @message.subscribe!(@moi)
    delete subscription_path(@message), headers: TURBO
    assert_response :redirect
  end

  test "ISC-1353 — « Chut… » ne remplace que le pied de la sidebar" do
    post notifications_silence_path(depuis: "sidebar"), headers: TURBO

    assert_response :success
    assert_select "turbo-stream[action=replace][target=notif_footer]", 1
    assert_select "turbo-stream [data-testid=notif-unsilence]", 1, "le pied montre l'état inverse"
    # #794 — « Alertes en pause » dit l'ÉTAT ; c'est la phrase qui dit ce qui
    # distingue « différer » de « supprimer », et elle voyage donc avec le flux.
    # `assert_select` sur le NŒUD et non `assert_includes` sur le corps :
    # l'apostrophe est échappée en `&#39;` dans le HTML, et comparer des chaînes
    # échappées est le meilleur moyen d'écrire un test qui ment.
    assert_select "turbo-stream[action=replace][target=shell_messages]", 1
    assert_select "turbo-stream[target=shell_messages] [data-controller~=toast]",
      text: I18n.t("flash.notifications.silenced")
    assert @moi.reload.notifications_silenced?

    delete notifications_silence_path(depuis: "sidebar"), headers: TURBO
    assert_select "turbo-stream[action=replace][target=notif_footer]", 1
    assert_select "turbo-stream [data-testid=notif-silence]", 1
    assert_not @moi.reload.notifications_silenced?
  end

  test "ISC-1353 — « Compte et réglages » poste le même geste et garde sa redirection" do
    post notifications_silence_path, headers: TURBO
    assert_response :redirect
  end

  # ── ISC-1355 — une seule ligne, deux surfaces ──────────────────────────────

  test "ISC-1355 — depuis « Hey ! », les mêmes flux visent des cibles présentes" do
    n = notifier
    get notifications_path
    assert_response :success
    # Les cibles par SÉLECTEUR existent des deux côtés : la page, ici, et le
    # corps de la sidebar du shell — chargé à l'ouverture depuis la Vitesse
    # (2026-10-19), d'où la seconde requête.
    assert_select "ul.notif-new-for-you-list", 1
    assert_select "ul.notif-previous-list", 1
    # La page ne porte pas les cibles par ID : elles sont à la sidebar seule.
    assert_select "ul#notif_new_for_you_list", 0
    assert_select "ul#notif_previous_list", 0
    get panneau_notifications_path
    assert_select "ul.notif-new-for-you-list", 1
    assert_select "ul.notif-previous-list", 1
    # Et les cibles par ID, celles de la diffusion, sont uniques.
    assert_select "ul#notif_new_for_you_list", 1
    assert_select "ul#notif_previous_list", 1

    patch notification_path(n), params: { read: "1" }, headers: TURBO
    assert_select "turbo-stream[action=prepend][targets='.notif-previous-list'] [data-testid=notif-item]", 1
  end

  # ── ISC-1347/1348 — ce que dit la ligne ────────────────────────────────────

  test "ISC-1347 — chaque ligne porte la tuile de sa famille" do
    notifier(kind: "comment")
    notifier(kind: "reminder")
    notifier(kind: "document")

    get panneau_notifications_path
    familles = css_select("[data-testid=notif-tile]").map { |t| t["data-famille"] }
    assert_includes familles, "discussion"
    assert_includes familles, "agenda"
    assert_includes familles, "docs"
    assert_equal 3, familles.uniq.size, "trois familles distinctes, trois tuiles distinctes"
  end

  test "ISC-1348 — le filet de non-lu remplace le point, et la ligne dit son heure" do
    notifier

    get panneau_notifications_path
    assert_select "[data-testid=notif-item] [data-testid=notif-unread]", 1
    # `assert_select` et non `assert_match` sur le corps : l'apostrophe est
    # échappée en `&#39;` dans le HTML, et comparer des chaînes échappées est le
    # meilleur moyen d'écrire un test qui ment dans les deux sens.
    assert_select "[data-testid=notif-item] [data-testid=notif-meta]", { count: 1, text: /#{Regexp.escape(I18n.t('ui.notif_time_now'))}/ },
      "une notification de l'instant se lit « à l'instant », pas « 21 sep 14:32 »"
  end

  test "ISC-1349 — le ✕ vit SUR la ligne, le ••• garde « marquer non lue »" do
    notifier

    get panneau_notifications_path
    # Le ✕ est un BOUTON (jamais un lien préchargeable — #872) et il n'est pas
    # dans le panneau du •••.
    assert_select "[data-testid=notif-item] form[action=?] [data-testid=notif-mark-read]",
      notification_path(Notification.where(recipient: @moi).last), 1
    assert_select "[data-testid=overflow-panel] [data-testid=notif-mark-read]", 0,
      "l'action la plus fréquente ne coûte plus un geste de plus que la référence (art. 1150)"
    assert_select "[data-testid=overflow-panel] [data-testid=notif-mark-unread]", 0,
      "…et sur une ligne NON LUE, « marquer non lue » n'a rien à faire dans le •••"
  end

  test "ISC-1349 — sur une ligne LUE, le ••• porte « marquer non lue » et pas de ✕" do
    notifier(lue: true)

    get panneau_notifications_path
    assert_select "[data-testid=notif-item] [data-testid=notif-mark-unread]", 1
    assert_select "[data-testid=notif-item] [data-testid=notif-mark-read]", 0
  end

  # ── ISC-1356 — un seul jeu de libellés ─────────────────────────────────────

  test "ISC-1356 — le hash `labels` a disparu des trois appelants" do
    [ "app/views/shared/_notifications_sidebar.html.erb",
      "app/views/notifications/index.html.erb",
      "app/views/shared/_notification_item.html.erb" ].each do |chemin|
      source = File.read(Rails.root.join(chemin))
      assert_no_match(/labels\[/, source, "#{chemin} lit encore un hash de libellés parallèle")
      assert_no_match(/labels: /, source, "#{chemin} passe encore un hash de libellés")
    end
  end

  test "ISC-1356 — les kinds sans clé i18n rendaient de l'anglais ; plus maintenant" do
    notifier(kind: "cloud_link")

    get panneau_notifications_path
    assert_match I18n.t("notifications.kinds.cloud_link"), response.body
    assert_no_match(/Cloud link/, response.body,
      "le repli `humanize` rendait « Cloud link » en pleine interface française")
  end

  private

  def dom_id(record) = ActionView::RecordIdentifier.dom_id(record)
end
