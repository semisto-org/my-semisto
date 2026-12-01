require "test_helper"

# 2026-11-16 (Michael : « d'abord vide, quelques secondes, puis tout apparaît
# d'un coup ») : la Messagerie rend d'abord les dernières lignes d'un fil, puis
# va chercher les précédentes dans un cadre, page après page. Ce banc garde le
# découpage, le trait « Nouveaux messages » toujours visible, les en-têtes de
# jour jamais doublés, l'historique entier atteignable, et l'accès.
class MessagerieOlderTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    sign_in_as @moi
    post switch_hub_path(@hub)

    projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @autre)
    projet.project_memberships.create!(user: @autre)
    projet.project_memberships.create!(user: @moi)
    @salon = projet.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording
  end

  def poser_lignes(n, debut: 10.days.ago.beginning_of_day, pas: 1.hour)
    n.times.map { |i| @salon.recordable.lines.create!(creator: @autre, body: "ligne #{i}", created_at: debut + i * pas) }
  end

  def lignes = css_select("[data-testid=campfire-line]")
  def cadre_plus_ancien = css_select("turbo-frame[data-testid=messagerie-older]").first

  test "le salon arrive avec ses 30 dernières lignes, et un cadre va chercher les 70 d'avant tout de suite" do
    tout = poser_lignes(130)
    get messagerie_salon_path(@salon)
    assert_response :success

    assert_equal 30, lignes.size
    assert_includes response.body, "ligne 129"
    assert_not_includes response.body, "ligne 99<"
    cadre = cadre_plus_ancien
    assert cadre, "le cadre des lignes plus anciennes est là"
    assert_equal "eager", cadre["loading"]
    assert_equal "_top", cadre["target"]
    assert_equal messaging_channel_older_path(@salon, before: tout[100].id), cadre["src"]

    get cadre["src"]
    assert_response :success
    assert_select "turbo-frame##{cadre["id"]}"
    assert_equal 70, lignes.size
    suivant = cadre_plus_ancien
    assert_equal "lazy", suivant["loading"], "au-delà, on charge en remontant"

    get suivant["src"]
    assert_equal 30, lignes.size
    assert_includes response.body, "ligne 0<"
    assert_nil cadre_plus_ancien, "le début du fil : plus rien à chercher"
  end

  test "un petit salon arrive en entier, sans cadre" do
    poser_lignes(12)
    get messagerie_salon_path(@salon)
    assert_equal 12, lignes.size
    assert_nil cadre_plus_ancien
  end

  test "le trait « Nouveaux messages » reste visible même quand il est plus haut que 30 lignes" do
    poser_lignes(100, debut: 2.days.ago)
    lu = @salon.recordable.lines.order(:created_at).offset(49).first
    CampfireRead.touch_read(user: @moi, campfire: @salon.recordable, at: lu.created_at)

    get messagerie_salon_path(@salon)
    assert_select "[data-testid=ping-unread-divider]", 1
    assert_equal 55, lignes.size, "les 50 non lues, et quelques lignes de contexte au-dessus"
  end

  test "un jour coupé entre deux pages n'a qu'un en-tête, au-dessus de sa plus ancienne ligne" do
    # 130 lignes toutes les 10 minutes : la coupure tombe au milieu d'un jour.
    poser_lignes(130, debut: 3.days.ago.beginning_of_day + 1.hour, pas: 10.minutes)
    get messagerie_salon_path(@salon)
    premiere_page = css_select("[data-testid=chat-day-divider]").map { |h| h.text.squish }
    get cadre_plus_ancien["src"]
    deuxieme_page = css_select("[data-testid=chat-day-divider]").map { |h| h.text.squish }
    get cadre_plus_ancien["src"]
    troisieme_page = css_select("[data-testid=chat-day-divider]").map { |h| h.text.squish }

    jours = premiere_page + deuxieme_page + troisieme_page
    assert_equal jours.uniq, jours, "aucun en-tête de jour en double"
    assert_equal @salon.recordable.lines.map { |l| l.created_at.to_date }.uniq.size, jours.size
  end

  test "un ping arrive aussi en deux temps" do
    conversation = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    50.times { |i| conversation.ping_messages.create!(creator: @autre, body: "ping #{i}", created_at: 5.days.ago + i.hours) }
    conversation.mark_read_for(@moi)

    get messagerie_ping_path(conversation)
    assert_response :success
    assert_select "[data-testid=ping-message]", 30
    get cadre_plus_ancien["src"]
    assert_response :success
    assert_select "[data-testid=ping-message]", 20
    assert_nil cadre_plus_ancien
  end

  test "les lignes plus anciennes suivent les règles d'accès du fil" do
    tout = poser_lignes(40)
    tiers = User.create!(email_address: "tiers@demo.invalid", first_name: "Tiers", last_name: "Exemple", kind: "human", password: "password")
    Membership.create!(user: tiers, hub: @hub, role: "member")
    conversation = PingConversation.one_on_one(hub: @hub, users: [ @autre, tiers ])
    message = conversation.ping_messages.create!(creator: @autre, body: "privé")

    get messaging_ping_older_path(conversation, before: message.id)
    assert_response :not_found

    autre_salon = Project.create!(hub: @hub, name: "Secret", kind: "circle", creator: @autre, access: "invite_only")
                         .install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording
    get messaging_channel_older_path(autre_salon, before: tout.last.id)
    assert_response :not_found
  end
end
