require "test_helper"

# #1056 — ISC-945→947. LE JETON QUI DIT CE QU'IL ATTEND.
#
# Retour de Michael, 2026-09-02, capture à l'appui : « on voit qu'il y a 1 ping
# non lu. JE SUPPOSE que c'est celui avec un fond légèrement jaune. » Le mot qui
# compte est « je suppose ». Trois défauts se relayaient pour le forcer à
# déduire :
#
#   1. le marqueur de non-lu était à 1,06:1 contre le panneau — le plancher de
#      perceptibilité, mesuré par SidebarSurfacesContrastTest, qui monte avec ce
#      correctif et garde le nouveau seuil ;
#   2. le SEUL chiffre du jeton comptait les PARTICIPANTS — sur la capture, deux
#      jetons portaient « 2 » et « 8 » pendant qu'un seul ping était non lu, et
#      ce n'était aucun des deux. L'œil va au nombre ; le nombre parlait d'autre
#      chose ;
#   3. le compte de non-lus vivait dans une PHRASE sous la recherche. Une phrase
#      dit combien, jamais lequel.
#
# Ce banc garde les trois, et il garde aussi ce qui les rend tenables : le
# compte s'obtient en UNE requête pour toute la liste, pas une par ligne.
#
# 2026-10-05 — les pings ont quitté la rangée de jetons de la barre latérale
# pour la Messagerie (« Messages directs »). Les règles suivent, la surface
# change : une ligne de la liste au lieu d'un jeton.
class PingUnreadBadgeTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    @tiers = User.create!(email_address: "tiers1056@terranova.test",
                          password: "password-1056-tiers", full_name: "Tiers Témoin")
    Membership.find_or_create_by!(user: @tiers, hub: @hub) { |m| m.role = "member" }
    Membership.find_or_create_by!(user: @autre, hub: @hub) { |m| m.role = "member" }
    Membership.find_or_create_by!(user: @moi, hub: @hub).update!(role: "admin")

    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def jeton = css_select("[data-testid=messagerie-direct]").first.to_s

  # Un groupe de TROIS humains — pour que le compte de participants et le compte
  # de messages ne puissent jamais être confondus par coïncidence.
  def groupe_de_trois(nom: "Coordination verger")
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre, @tiers ])
    conv.update!(name: nom)
    conv
  end

  # ── ISC-945 — la phrase de compte a disparu ────────────────────────────────

  test "la phrase « N ping non lu » ne se rend plus, même avec du non-lu" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    conv.ping_messages.create!(creator: @autre, body: "Tu as vu le devis ?")

    get root_path
    assert_response :success
    assert_select "[data-testid=notif-pings-unread-count]", 0,
      "le compte ne vit plus dans une ligne de texte : il vit sur les jetons"
    assert_no_match(/ping non lu|pings non lus/, response.body)
  end

  test "la clé de la phrase retirée n'existe plus dans le catalogue" do
    assert_not I18n.exists?("ui.pings_unread_count", :fr),
      "une clé orpheline finit par être re-rendue par mégarde"
  end

  # ── ISC-946 — un seul nombre, et c'est celui des messages ──────────────────

  test "le compte d'une conversation non lue compte les MESSAGES, pas les participants" do
    conv = groupe_de_trois
    2.times { |i| conv.ping_messages.create!(creator: @autre, body: "Message #{i}") }
    assert_equal 3, conv.participants.count, "prémisse : trois participants, deux messages"

    get messagerie_path
    assert_select "[data-testid=messagerie-direct] [data-testid=messagerie-non-lus]", text: "2"
    assert_select "[data-testid=messagerie-direct] [data-testid=messagerie-non-lus]", 1
  end

  test "une conversation LUE reste calme : ni compte, ni nom en gras" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    conv.ping_messages.create!(creator: @autre, body: "Coucou")
    get messagerie_ping_path(conv) # ouvrir marque lu

    get messagerie_path
    assert_select "[data-testid=messagerie-direct] [data-testid=messagerie-non-lus]", 0
    assert_no_match(/font-bold/, jeton,
      "le contraste naît de la différence entre lignes — cinq lignes qui crient ne désignent rien")
  end

  test "le nom d'une conversation non lue passe en gras" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    conv.ping_messages.create!(creator: @autre, body: "Hé")

    get messagerie_path
    assert_match(/font-bold text-loam-900/, jeton)
  end

  test "le compte porte un libellé accessible qui dit ce que le chiffre compte" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    3.times { |i| conv.ping_messages.create!(creator: @autre, body: "m#{i}") }

    get messagerie_path
    assert_select "[data-testid=messagerie-direct] [data-testid=messagerie-non-lus][aria-label=?]",
      I18n.t("messagerie.non_lus", count: 3)
  end

  test "nos PROPRES messages ne se comptent pas comme non lus" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    conv.ping_messages.create!(creator: @moi, body: "C'est moi qui parle")

    get messagerie_path
    assert_select "[data-testid=messagerie-direct] [data-testid=messagerie-non-lus]", 0
  end

  test "seuls les messages postérieurs au seuil de lecture comptent" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    conv.ping_messages.create!(creator: @autre, body: "vieux", created_at: 2.days.ago)
    conv.ping_participants.find_by(user: @moi).update!(last_read_at: 1.day.ago)
    conv.ping_messages.create!(creator: @autre, body: "neuf")

    get messagerie_path
    assert_select "[data-testid=messagerie-direct] [data-testid=messagerie-non-lus]", text: "1"
  end

  # ── Le coût : agréger, pas boucler ─────────────────────────────────────────

  # On ne compte QUE les requêtes de pings : la page en déclenche d'autres
  # (avatars, appartenances) qui ne sont pas le sujet de cette issue et qui
  # feraient dire n'importe quoi à un total nu.
  def requetes_de_ping
    vues = []
    abonnement = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, charge|
      sql = charge[:sql].to_s
      vues << sql if sql.match?(/ping_messages|ping_participants/) && charge[:name] != "SCHEMA"
    end
    yield
    vues
  ensure
    ActiveSupport::Notifications.unsubscribe(abonnement)
  end

  test "le coût du non-lu ne croît pas avec le nombre de conversations" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    conv.ping_messages.create!(creator: @autre, body: "Un")
    get messagerie_path # rodage : le premier rendu charge des choses sans rapport
    une = requetes_de_ping { get messagerie_path }.size

    5.times do |i|
      autre = User.create!(email_address: "t#{i}-1056@terranova.test",
                           password: "password-1056-bis", full_name: "Témoin #{i}")
      Membership.create!(user: autre, hub: @hub, role: "member")
      c = PingConversation.one_on_one(hub: @hub, users: [ @moi, autre ])
      c.ping_messages.create!(creator: autre, body: "Message #{i}")
    end
    get messagerie_path
    assert_select "[data-testid=messagerie-direct]", 6, "prémisse : six conversations dans la liste"
    six = requetes_de_ping { get messagerie_path }.size

    assert_equal une, six,
      "six conversations coûtent autant qu'une : le non-lu est AGRÉGÉ, pas bouclé (#{une} → #{six})"
  end
end
