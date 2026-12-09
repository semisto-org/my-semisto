require "test_helper"

# Vitesse (2026-10-19) — CE QUE CHAQUE PAGE NE PAIE PLUS.
#
# Mesuré sur un hub chargé (120 projets, 7 000 lignes de chat, 600
# notifications) : chaque page coûtait 500 à 700 ms et pesait ~1 Mo, et ce
# n'était presque jamais la page elle-même. C'était le cadre autour d'elle :
# le panneau des notifications rendu caché à chaque navigation, une requête
# d'avatar par visage, les questions du cadre posées deux fois, un filtre de
# projets fait en Ruby. Ces tests tiennent les quatre corrections : une
# régression ici ne se voit pas à l'œil, elle se voit au chronomètre.
class VitesseDesPagesTest < ActionDispatch::IntegrationTest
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

  test "le panneau des notifications n'est plus rendu sur chaque page : un frame le charge à l'ouverture" do
    3.times { Notification.create!(recipient: @moi, actor: @autre, recording: @message, kind: "comment", hub: @hub) }

    get drafts_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=notifications-sidebar] turbo-frame#notifications_sidebar_corps[loading=lazy][src=?]",
      panneau_notifications_path, 1
    assert_select "[data-testid=notif-item]", 0, "aucune ligne de notification dans la page elle-même"

    get panneau_notifications_path
    assert_response :success
    assert_select "turbo-frame#notifications_sidebar_corps [data-testid=notif-item]", 3
    assert_select "header", 0, "le corps seul, sans gabarit"
  end

  test "le nombre de requêtes d'une page ne grandit plus avec les notifications ni les visages" do
    get drafts_path(ancienne: 1) # chauffe (caches de schéma, session)
    avant = requetes_de { get drafts_path(ancienne: 1) }

    40.times { Notification.create!(recipient: @moi, actor: @autre, recording: @message, kind: "comment", hub: @hub) }
    5.times do |i|
      u = User.create!(email_address: "visage#{i}@vitesse.invalid", password: "password")
      Membership.create!(user: u, hub: @hub)
      @projet.project_memberships.create!(user: u)
    end
    apres = requetes_de { get drafts_path(ancienne: 1) }

    assert_equal avant, apres, "une page légère paie le même nombre de requêtes, quel que soit le volume autour"
  end

  test "le menu de saut d'un membre non admin ne charge pas les membres projet par projet" do
    membre = @autre
    Membership.find_or_create_by!(user: membre, hub: @hub).update_column(:role, "member")
    8.times { |i| Project.create!(hub: @hub, name: "Invité #{i}", kind: "circle", creator: @moi) }
    sign_in_as membre
    post switch_hub_path(@hub)

    get drafts_path(ancienne: 1)
    requetes = requetes_sql { get drafts_path(ancienne: 1) }
    assert_empty requetes.grep(/FROM "users" INNER JOIN "project_memberships"/),
      "la visibilité se lit en SQL (`accessible_to`), pas en chargeant les membres de chaque projet"
  end

  test "le cadre pose ses questions une fois, même rendu deux fois (barre et tiroir)" do
    get drafts_path(ancienne: 1)
    requetes = requetes_sql { get drafts_path(ancienne: 1) }
    assert_operator requetes.grep(/\ASELECT [^(]*FROM "interface_grants"/).size, :<=, 1,
      "les droits d'app se lisent en une requête, pas une par app ni par rendu du cadre"
  end

  # Tour 2 (2026-10-20) — trois pages qui posaient encore leur question
  # projet par projet : l'Activité filtrait la visibilité en Ruby (une requête
  # de membres par projet), les Rapports lisaient la dernière aiguille de
  # chaque projet à part. Le nombre de requêtes ne grandit plus avec le hub.
  test "l'Activité, les Rapports et les Archives coûtent autant de requêtes avec 3 ou 15 projets" do
    pages = [ activity_feed_path, reports_path, "/api/v1/my/project_archives" ]
    pages.each { |p| get p }
    avant = pages.to_h { |p| [ p, requetes_de { get p } ] }

    12.times do |i|
      projet = Project.create!(hub: @hub, name: "Volume #{i}", kind: "circle", creator: @moi)
      projet.needle_updates.create!(person: @moi, status: "on_track")
    end
    apres = pages.to_h { |p| [ p, requetes_de { get p } ] }

    pages.each do |p|
      assert_operator apres[p], :<=, avant[p] + 2, "#{p} : #{avant[p]} requêtes avec peu de projets, #{apres[p]} avec 12 de plus"
    end
  end

  private

  # Le cache de requêtes survit d'une requête à l'autre dans un test
  # transactionnel (même connexion) : sans ce vidage, une page rejouée ne
  # compterait plus rien.
  def requetes_sql
    ActiveRecord::Base.connection.clear_query_cache
    requetes = []
    abonnement = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      requetes << payload[:sql] unless payload[:name] == "SCHEMA" || payload[:cached]
    end
    yield
    requetes
  ensure
    ActiveSupport::Notifications.unsubscribe(abonnement)
  end

  def requetes_de(&) = requetes_sql(&).size
end
