require "test_helper"

# Ouvrir un canal de la Messagerie (Michael, 2026-10-28 : « il faut parfois
# 1 seconde pour que la page s'ouvre »). Mesuré sur 100 lignes : 522 requêtes
# et 870 Ko de HTML, dont 560 Ko pour les menus ··· des lignes. Ce banc garde
# les deux remèdes : un nombre de requêtes qui ne grandit plus avec les lignes,
# et le menu ··· servi à la demande.
class MessagerieOuvertureRapideTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub).update_column(:role, "member")
    end
    sign_in_as @moi
    post switch_hub_path(@hub)

    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @autre)
    [ @moi, @autre ].each { |u| @projet.project_memberships.create!(user: u) }
    @salon = @projet.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording
  end

  def lignes(n)
    n.times do |i|
      ligne = @salon.recordable.lines.create!(creator: i.even? ? @moi : @autre,
                                              rich_body: "<div>Message <strong>#{i}</strong> https://exemple.org/#{i} et https://autre.org/#{i}</div>")
      ligne.boost!(booster: @autre, content: "🙌") if i % 3 == 0
    end
  end

  def requetes
    ActiveRecord::Base.connection.clear_query_cache
    n = 0
    compter = ->(*, p) { n += 1 unless p[:name] == "SCHEMA" || p[:cached] }
    ActiveSupport::Notifications.subscribed(compter, "sql.active_record") { yield }
    n
  end

  test "le nombre de requêtes ne dépend plus du nombre de lignes" do
    lignes(4)
    peu = requetes { get messagerie_salon_path(@salon) }
    lignes(26)
    beaucoup = requetes { get messagerie_salon_path(@salon) }

    assert_response :success
    assert_operator beaucoup - peu, :<=, 2, "#{peu} requêtes pour 4 lignes, #{beaucoup} pour 30"
  end

  test "le menu ··· d'une ligne n'est pas dans la page : il arrive à son ouverture" do
    lignes(2)
    get messagerie_salon_path(@salon)

    assert_select "[data-testid=campfire-line-menu]", 2
    assert_select "[data-testid=chat-boost-menu-emoji]", 0
    assert_select "[data-testid=campfire-line-menu] turbo-frame[loading=lazy][target=_top]", 2
    ligne = @salon.recordable.lines.order(:id).first

    get menu_campfire_campfire_line_path(@salon, ligne)

    assert_response :success
    assert_select "turbo-frame##{ActionView::RecordIdentifier.dom_id(ligne, :menu)}" do
      assert_select "[data-testid=chat-boost-menu-emoji]", Boost::QUICK_MENU.size
      assert_select "[data-testid=campfire-line-thread]"
      assert_select "[data-testid=campfire-line-edit-form]" # ma ligne : je peux la modifier
    end
  end

  test "le menu d'une ligne d'autrui ne propose ni modification ni suppression" do
    ligne = @salon.recordable.lines.create!(creator: @autre, body: "Bonjour")

    get menu_campfire_campfire_line_path(@salon, ligne)

    assert_select "[data-testid=chat-boost-menu-emoji]", Boost::QUICK_MENU.size
    assert_select "[data-testid=campfire-line-edit-form]", 0
    assert_select "[data-testid=campfire-line-delete]", 0
  end

  test "le menu suit les droits de lecture du salon lui-même" do
    salon, ligne = Current.set(session: nil) do
      ailleurs = Project.create!(hub: @hub, name: "Privé", kind: "circle", access: "invite_only", creator: @autre)
      ailleurs.project_memberships.create!(user: @autre)
      s = ailleurs.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording
      [ s, s.recordable.lines.create!(creator: @autre, body: "secret") ]
    end

    get messagerie_salon_path(salon)
    attendu = response.status
    get menu_campfire_campfire_line_path(salon, ligne)

    assert_equal attendu, response.status
    Membership.find_by(user: @moi, hub: @hub).destroy!
    get menu_campfire_campfire_line_path(salon, ligne)
    assert_includes [ 302, 403, 404 ], response.status
  end

  test "l'écran du salon hors Messagerie garde son menu dans la page" do
    lignes(1)
    get messagerie_salon_path(@salon)

    assert_select "[data-testid=chat-boost-menu-emoji]", Boost::QUICK_MENU.size
  end
end
