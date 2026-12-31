require "test_helper"

# #1261 — ISC-1312→1315, 1317, 1319. UNE SEULE VÉRITÉ DU « NON LU ».
#
# Michael, le 2026-09-16 : « je constate par exemple que les pings, en étant
# "cachés" dans la sidebar repliée, ne facilitent pas la visibilité de nouveaux
# messages. » Le trou n'était pas dans le tiroir, il était dans le SIGNAL :
#
#   1. un ping n'allumait AUCUNE pastille — il ne crée jamais de `Notification`
#      (ISC-66, décision maintenue), et la seule boule rouge de l'app comptait
#      les lignes `Notification` ;
#   2. le bouton Pings de la My Bar était muet, alors que le nombre de messages
#      non lus par conversation existait déjà, agrégé en une requête (#1056) ;
#   3. la pastille de la barre latérale elle-même ne s'allumait que sur les
#      notifications : trois pings non lus dans la rangée juste en dessous, et
#      le point au-dessus restait éteint.
#
# Ce banc garde la mesure (deux composantes, hub-scopée, nos messages exclus) et
# les trois surfaces qui la lisent.
class UnreadTallyTest < ActionDispatch::IntegrationTest
  include WebPushTestHelper

  setup do
    @hub = hubs(:wallonie)
    @elsewhere = hubs(:catalunya)
    @me = users(:one)
    @other_one = users(:two)
    [ @me, @other_one ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
      Membership.find_or_create_by!(user: u, hub: @elsewhere) { |m| m.role = "member" }
    end
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  # ── Le décor ───────────────────────────────────────────────────────────────

  def conversation(hub: @hub)
    PingConversation.one_on_one(hub: hub, users: [ @me, @other_one ])
  end

  def ping!(conv = conversation, author: @other_one, corps: "Tu as vu le devis ?")
    conv.ping_messages.create!(creator: author, body: corps)
    conv
  end

  def projet
    @projet ||= Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @me).tap do |p|
      [ @me, @other_one ].each { |u| p.project_memberships.find_or_create_by!(user: u) }
    end
  end

  def notifier!
    @recording ||= Recording.compose!(bucket: projet, creator: @other_one,
                                      recordable: MessageBoard.new, title: "Annonces")
    Notification.create!(recipient: @me, actor: @other_one, recording: @recording, kind: "comment")
  end

  def compteur(user = @me, hub = @hub) = UnreadTally.for(user, hub)

  # ── ISC-1312 — une seule mesure, deux composantes ──────────────────────────

  test "le compteur rend les notifications ET les pings, sans les confondre" do
    notifier!
    ping!
    ping!(conversation, corps: "Deuxième")

    tally = compteur
    assert_equal 1, tally.notifications
    assert_equal 2, tally.pings, "deux messages non lus, pas une conversation non lue"
    assert_equal 3, tally.total
    assert tally.any?
  end

  test "rien de non lu : le compteur est à zéro et ne s'allume pas" do
    assert_equal 0, compteur.total
    assert_not compteur.any?
  end

  test "nos PROPRES messages ne comptent jamais" do
    ping!(conversation, author: @me, corps: "C'est moi qui parle")

    assert_equal 0, compteur.pings
  end

  test "un ping LU ne compte plus" do
    conv = ping!
    assert_equal 1, compteur.pings
    conv.mark_read_for(@me)

    assert_equal 0, compteur.pings
  end

  test "une conversation ARCHIVÉE sort du compte" do
    conv = ping!
    assert_equal 1, compteur.pings
    conv.archive!

    assert_equal 0, compteur.pings, "une conversation retirée pour tout le monde n'attend plus personne"
  end

  # L'ANTI-FUITE. Un compteur est précisément le genre de code qui traverse les
  # hubs sans qu'on s'en aperçoive : la mesure n'a pas de page, donc pas d'écran
  # pour dire qu'elle s'est trompée d'endroit.
  test "ISC-195 — un ping non lu dans un AUTRE hub n'allume rien ici" do
    ping!(conversation(hub: @elsewhere))

    assert_equal 0, compteur(@me, @hub).pings, "la Wallonie compte un non-lu de Catalunya"
    assert_equal 1, compteur(@me, @elsewhere).pings, "prémisse : le non-lu existe bien, ailleurs"
  end

  test "ISC-195 — la boule de la My Bar suit le hub où l'on se trouve" do
    ping!(conversation(hub: @elsewhere))

    get root_path(ancienne: 1)
    assert_select "[data-testid=my-bar-pings-badge]", 0

    post switch_hub_path(@elsewhere)
    get root_path(ancienne: 1)
    assert_select "[data-testid=my-bar-pings-badge]", text: "1"
  end

  test "le non-lu de QUELQU'UN D'AUTRE n'est pas le nôtre" do
    ping!

    assert_equal 1, compteur(@me).pings
    assert_equal 0, compteur(@other_one).pings, "l'auteur n'a rien à lire de lui-même"
  end

  # LE PLAFOND DE LA BARRE N'EST PAS CELUI DE LA BOULE. `sidebar_pings` s'arrête
  # aux vingt conversations les plus récentes — c'est la rangée qu'on borne, pas
  # la mesure. La première écriture de cette issue réemployait cet agrégat
  # plafonné pour peindre la boule, si bien qu'au-delà de vingt conversations la
  # page rendue et la diffusion Turbo écrivaient deux nombres différents sur le
  # même bouton : celui de la barre, puis celui du total. Le rendu et la
  # diffusion lisent désormais le même `UnreadTally.for`.
  test "la boule compte AU-DELÀ des vingt conversations que la barre montre" do
    22.times do |i|
      conv = PingConversation.create!(hub: @hub, name: "Sujet #{i}")
      [ @me, @other_one ].each { |u| conv.ping_participants.create!(user: u) }
      conv.ping_messages.create!(creator: @other_one, body: "m#{i}")
    end

    assert_equal 22, compteur.pings, "la mesure ne connaît pas le plafond de la rangée"

    get root_path(ancienne: 1)
    # Le rendu de la page dirait « 20 » s'il lisait l'agrégat plafonné de la barre.
    assert_equal "22", css_select("[data-testid=my-bar-pings-badge]").sole.text
    assert_equal 22, UnreadTally.for(@me, @hub).pings,
      "…et la diffusion Turbo dit le même nombre, sans quoi la boule changerait toute seule"
  end

  # 2026-11-02 : un ping n'allume PLUS la cloche (Michael : « La petite
  # boule rouge sur "Messagerie" est suffisante. ») ───────────────────────────

  test "zéro notification, un ping non lu : la cloche reste éteinte, la boule Messagerie s'allume" do
    conv = ping!

    get root_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=notif-launcher-dot]", 0
    assert_select "[data-testid=my-bar-pings-badge]", text: "1"

    conv.mark_read_for(@me)
    get root_path(ancienne: 1)
    assert_select "[data-testid=notif-launcher-dot]", 0
    assert_select "[data-testid=my-bar-pings-badge]", 0
  end

  test "le lanceur reste SANS CHIFFRE — le nombre vit sur la My Bar" do
    3.times { |i| ping!(conversation, corps: "m#{i}") }

    get root_path(ancienne: 1)
    launcher = css_select("#notifications_launcher").sole
    assert_no_match(/\d/, launcher.text, "leur pastille d'en-tête ne porte pas de nombre (art. 1150)")
    assert_select "[data-testid=my-bar-pings-badge]", text: "3"
  end

  # ── ISC-1314 — la boule rouge de la My Bar ─────────────────────────────────

  test "zéro non-lu : aucune boule, et surtout pas un « 0 »" do
    get root_path(ancienne: 1)
    assert_select "[data-testid=my-bar-pings-badge]", 0
    assert_select "[data-testid=my-bar-pings]", 1
  end

  test "la boule porte le NOMBRE de messages, toutes conversations confondues" do
    ping!
    other_conv = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ])
    other_conv.update!(name: "Verger")
    other_conv.ping_messages.create!(creator: @other_one, body: "et ici aussi")

    get root_path(ancienne: 1)
    assert_select "[data-testid=my-bar-pings-badge]", text: "2"
  end

  test "au-delà de 99, la boule dit « 99+ »" do
    conv = conversation
    100.times { |i| conv.ping_messages.create!(creator: @other_one, body: "m#{i}") }

    get root_path(ancienne: 1)
    assert_select "[data-testid=my-bar-pings-badge]", text: "99+"
  end

  test "exactement 99 s'écrit encore en chiffres" do
    conv = conversation
    99.times { |i| conv.ping_messages.create!(creator: @other_one, body: "m#{i}") }

    get root_path(ancienne: 1)
    assert_select "[data-testid=my-bar-pings-badge]", text: "99"
  end

  test "le bouton DIT le nombre — sinon la boule est muette au lecteur d'écran" do
    ping!
    ping!(conversation, corps: "deux")
    ping!(conversation, corps: "trois")

    get root_path(ancienne: 1)
    expected = I18n.t("my_bar.pings_unread", count: 3)
    assert_select "[data-testid=my-bar-pings][aria-label=?]", expected
    assert_select "[data-testid=my-bar-pings][title=?]", expected
    # La boule elle-même est muette EXPRÈS : le nombre est déjà dit, avec son
    # unité, par le nom du bouton.
    assert_select "[data-testid=my-bar-pings-badge][aria-hidden=true]", 1
  end

  test "sans non-lu, le nom du bouton ne bouge pas d'un caractère" do
    get root_path(ancienne: 1)
    assert_select "[data-testid=my-bar-pings][aria-label=?]", I18n.t("ui.pings_2")
    assert_select "[data-testid=my-bar-pings][title=?]", I18n.t("ui.pings_2")
  end

  # La rangée déborde déjà à 390 px (#771, #1269) : la boule ne doit pas coûter
  # un pixel de plus. Ici on garde la CONSTRUCTION qui le garantit — la mesure à
  # l'écran est dans `test/system/unread_ball_test.rb`.
  test "la boule est hors flux, dans l'enveloppe de l'icône" do
    ping!

    get root_path(ancienne: 1)
    boule = css_select("[data-testid=my-bar-pings-badge]").sole
    assert_includes boule["class"], "absolute", "une boule dans le flux pousserait ses voisins"
    parent = boule.parent
    assert_includes parent["class"].to_s, "relative",
      "un `absolute` sans ancêtre positionné au plus près se cale sur autre chose"
    assert_equal 1, parent.css("svg").size, "la boule se pose sur l'icône, pas à côté d'elle"
  end

  test "le bouton garde son id stable — c'est l'adresse de la diffusion" do
    get root_path(ancienne: 1)
    assert_select "a#my_bar_pings[data-testid=my-bar-pings]", 1
  end

  # ── ISC-1315 — les deux pastilles disent la même chose ─────────────────────

  test "les quatre combinaisons : en-tête et barre latérale dans le même état" do
    # 1 — rien.
    get root_path(ancienne: 1)
    assert_equal 0, css_select("[data-testid=notif-launcher-dot]").size
    assert_equal 0, css_select("[data-testid=sidebar-pill-dot]").size

    # 2 — une notification seule.
    notification = notifier!
    get root_path(ancienne: 1)
    assert_equal 1, css_select("[data-testid=notif-launcher-dot]").size
    assert_equal 1, css_select("[data-testid=sidebar-pill-dot]").size

    # 3 : un ping seul : depuis le 2026-11-02, la boule « Messagerie » suffit.
    notification.mark_read!
    conv = ping!
    get root_path(ancienne: 1)
    assert_equal 0, css_select("[data-testid=notif-launcher-dot]").size,
      "un ping non lu n'allume plus la cloche"
    assert_equal 0, css_select("[data-testid=sidebar-pill-dot]").size,
      "…ni la pastille du panneau"

    # 4 — les deux.
    notification.mark_unread!
    get root_path(ancienne: 1)
    assert_equal 1, css_select("[data-testid=notif-launcher-dot]").size
    assert_equal 1, css_select("[data-testid=sidebar-pill-dot]").size

    # Retour au calme : tout lu, les deux s'éteignent ensemble.
    notification.mark_read!
    conv.mark_read_for(@me)
    get root_path(ancienne: 1)
    assert_equal 0, css_select("[data-testid=notif-launcher-dot]").size
    assert_equal 0, css_select("[data-testid=sidebar-pill-dot]").size
  end

  # ── ISC-1317 — ce que le silence change, et ce qu'il ne change pas ─────────

  test "« Chut… » : la boule s'allume, le push ne part pas" do
    @me.silence_notifications!
    @me.update!(web_push_enabled: true)

    pushes = capturing_pushes { ping! }

    assert_equal [], pushes.map { |p| p[:user] }, "le silence coupe l'INTERRUPTION"
    assert_equal 1, compteur.pings, "…il ne suspend pas le décompte"

    get root_path(ancienne: 1)
    assert_select "[data-testid=my-bar-pings-badge]", text: "1"
    assert_select "[data-testid=notif-launcher-dot]", 0
  end

  # ── ISC-1319 — rien en dur ─────────────────────────────────────────────────

  test "le libellé du bouton vient du catalogue FR, au pluriel juste" do
    assert I18n.exists?("my_bar.pings_unread", :fr)
    assert_equal "Messages (1 non lu)", I18n.t("my_bar.pings_unread", count: 1, locale: :fr)
    assert_equal "Messages (4 non lus)", I18n.t("my_bar.pings_unread", count: 4, locale: :fr)
  end
end
