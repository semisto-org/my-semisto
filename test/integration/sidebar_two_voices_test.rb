require "test_helper"

# ISC-902 → ISC-904 (#1037) — LA BARRE LATÉRALE : fond blanc, fil à deux voix,
# « Il y a du nouveau ! 👋 ».
#
# Trois retours d'usage de Michael, tenus ici au niveau du BALISAGE — ce qu'un
# navigateur affichera est prouvé au banc système
# (`notifications_sidebar_two_voices_test`), les couleurs elles-mêmes le sont par
# le calcul (`SidebarSurfacesContrastTest`).
class SidebarTwoVoicesTest < ActionDispatch::IntegrationTest
  setup do
    @moi   = users(:one)
    @autre = users(:two)
    @hub   = hubs(:wallonie)
    Membership.find_or_create_by!(user: @moi, hub: @hub).update!(role: "admin")
    Membership.find_or_create_by!(user: @autre, hub: @hub).update_column(:role, "member")
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  # ── ISC-902 — le fond ──────────────────────────────────────────────────────

  test "le panneau de la barre latérale est blanc, et plus de la teinte du canvas" do
    get root_path
    assert_response :success

    panneau = css_select("[data-testid=notifications-sidebar]").first
    assert panneau, "la barre latérale est rendue sur toutes les pages internes"

    classes = panneau["class"].split
    assert_includes classes, "bg-white", "le panneau prend un fond blanc franc"
    assert_not_includes classes, "bg-canvas",
      "le panneau ne peut plus porter la teinte EXACTE de la page qu'il recouvre"

    # Ce qui le sépare de la page ne doit pas partir avec sa teinte : le filet de
    # gauche, l'ombre, la largeur.
    assert_includes classes, "border-l"
    assert_includes classes, "border-loam-200"
    assert_includes classes, "shadow-2xl"
    assert_includes classes, "max-w-[400px]"
    assert_includes classes, "w-full", "sous 400 px le panneau occupe l'écran"
  end

  test "aucune surface du panneau ne reste posée en transparence" do
    get root_path

    rendu = css_select("[data-testid=notifications-sidebar]").first.to_html
    assert_no_match(/bg-humus-50\/\d+/, rendu,
      "une teinte à 40 % ou 60 % composée sur du blanc ne se voit plus (1,02:1)")
    assert_no_match(/bg-canvas/, rendu,
      "plus aucune dalle grise au milieu d'un panneau blanc")
  end

  # ── ISC-903 — les deux voix ────────────────────────────────────────────────

  test "le fil du panneau distingue ce qu'on écrit de ce qu'on reçoit" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    recu   = conv.ping_messages.create!(creator: @autre, body: "Tu passes ce midi ?")
    envoye = conv.ping_messages.create!(creator: @moi, body: "Oui, vers 12 h 30.")

    get quick_reply_ping_path(conv)
    assert_response :success

    ligne_recue  = css_select("#sidebar_ping_message_#{recu.id}").first
    ligne_envoyee = css_select("#sidebar_ping_message_#{envoye.id}").first
    assert ligne_recue && ligne_envoyee, "les deux messages sont rendus"

    # Le CAMP. `data-mine` est le seul commutateur : tout le dessin en découle.
    assert_nil ligne_recue["data-mine"], "un message reçu reste à gauche"
    assert ligne_envoyee.attributes.key?("data-mine"), "son propre message passe à droite"

    # Les deux lignes portent la même mécanique de rattrapage temps réel.
    [ ligne_recue, ligne_envoyee ].each do |ligne|
      assert_includes ligne["class"].split, "tn-ping-line"
      assert_includes ligne["data-controller"].to_s.split, "own-message"
    end
    assert_equal @autre.id.to_s, ligne_recue["data-own-message-creator-id-value"]
    assert_equal @moi.id.to_s, ligne_envoyee["data-own-message-creator-id-value"]

    # La BULLE existe des deux côtés, bornée en largeur, et n'est plus l'aplat du
    # canvas : `bg-loam-50` était la teinte EXACTE de la page.
    bulles = css_select("[data-testid=sidebar-ping-bubble]")
    assert_equal 2, bulles.size
    bulles.each do |bulle|
      classes = bulle["class"].split
      assert_includes classes, "bg-loam-100"
      assert_not_includes classes, "bg-loam-50"
      assert_includes classes, "max-w-[78%]", "une bulle pleine largeur ne se range plus d'un côté"
    end

    # L'AVATAR de l'auteur, des deux côtés — le partial partagé le rend avec le
    # nom de la personne en `title`. Il se range à droite pour soi, par le CSS.
    assert_select "#sidebar_ping_message_#{recu.id} > span.flex-none > span[title=?]", @autre.display_name, 1
    assert_select "#sidebar_ping_message_#{envoye.id} > span.flex-none > span[title=?]", @moi.display_name, 1

    # Le NOM et l'HEURE. Les deux libellés d'auteur sont rendus — la diffusion
    # temps réel ne sait pas encore qui lira, c'est le CSS qui choisit.
    assert_select "#sidebar_ping_message_#{recu.id} .tn-ping-author", text: @autre.display_name
    assert_select "#sidebar_ping_message_#{envoye.id} .tn-ping-author-me", text: "Moi"
    assert_select "#sidebar_ping_message_#{recu.id} .tn-ping-meta", 1
    assert_select "#sidebar_ping_message_#{envoye.id} .tn-ping-meta", 1
  end

  test "la page pleine du ping range elle aussi les deux camps, sans rien perdre" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    recu   = conv.ping_messages.create!(creator: @autre, body: "On se voit demain ?")
    envoye = conv.ping_messages.create!(creator: @moi, body: "Ça marche.")
    recu.boost!(booster: @moi, content: "🙌")
    envoye.boost!(booster: @autre, content: "👍")

    get ping_path(conv)
    assert_response :success

    assert_nil css_select("##{recu.dom_id}").first["data-mine"]
    assert css_select("##{envoye.dom_id}").first.attributes.key?("data-mine")

    # LES TESTIDS SONT CONSERVÉS — c'est la condition posée par l'issue.
    assert_select "[data-testid=ping-message-bubble]", 2
    assert_select "[data-testid=ping-message-menu]", 2
    assert_select "[data-testid=ping-boost-chip]", 2

    # Et tout ce qui vit sur une bulle vit encore sur LES DEUX.
    [ recu, envoye ].each do |m|
      assert_select "##{m.dom_id} [data-testid=ping-message-bubble]", 1
      assert_select "##{m.dom_id} [data-testid=ping-message-menu]", 1
      assert_select "##{m.dom_id} [data-testid=ping-boosts]", 1
      assert_select "##{m.dom_id} [data-testid=ping-message-body]", 1
    end
    # L'édition et la suppression restent réservées à ses propres messages.
    assert_select "##{envoye.dom_id} [data-testid=ping-message-edit-form]", 1
    assert_select "##{recu.dom_id} [data-testid=ping-message-edit-form]", 0
  end

  # ISC-903 — « les séparateurs de jour existants sont conservés ». Ils vivent
  # dans le fil, entre les bulles : ranger les bulles à deux camps ne devait pas
  # les emporter.
  test "les séparateurs de jour et le trait des non-lus survivent au rangement" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    avant_hier = conv.ping_messages.create!(creator: @moi, body: "Je passe jeudi")
    avant_hier.update_columns(created_at: 2.days.ago, updated_at: 2.days.ago)
    conv.ping_messages.create!(creator: @autre, body: "Parfait")

    get ping_path(conv)
    assert_select "[data-testid=ping-day-divider]", 2, "un en-tête par journée du fil"

    # Le trait « nouveaux messages » du panneau, lui aussi entre deux bulles.
    conv.ping_participants.find_by(user: @moi).update!(last_read_at: 3.days.ago)
    get quick_reply_ping_path(conv)
    assert_select "[data-testid=ping-unread-divider]", 1
  end

  test "le lecteur est nommé dans la page, faute de quoi la diffusion ne peut pas se corriger" do
    get root_path
    assert_select "meta[name=current-user-id][content=?]", @moi.id.to_s, 1
  end

  # ── ISC-904 — le libellé ───────────────────────────────────────────────────

  test "le lanceur dit « Il y a du nouveau ! 👋 » quand il y a du nouveau" do
    board = Project.create!(hub: @hub, name: "Cercle", kind: "circle", creator: @moi)
      .install_tool!(kind: "message_board", name: "Annonces", creator: @moi).root_recording
    rec = Recording.compose!(bucket: board.bucket, creator: @autre, parent: board,
                             recordable: Message.new, title: "Point météo")
    Notification.create!(recipient: @moi, actor: @autre, recording: rec, kind: "comment")

    get root_path
    lanceur = css_select("[data-testid=notif-launcher]").first
    assert_equal "Il y a du nouveau", lanceur.text.strip
    assert_select "[data-testid=notif-launcher-dot]", 1, "le point rouge ne bouge pas"

    # Ni la clé, ni les testids, ni la route : seule la VALEUR a changé.
    assert_equal "notifications_launcher", lanceur["id"]
    assert_includes lanceur["data-controller"].to_s.split, "sidebar-launcher"
    assert_equal "sidebar-launcher#toggle", lanceur["data-action"]
  end

  test "« Hey! » reste le titre de l'écran des notifications — deux endroits, deux noms" do
    assert_equal "Hey!", I18n.t("ui.hey")
    assert_equal "Il y a du nouveau", I18n.t("ui.notif_nouveau")
  end
end
