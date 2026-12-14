require "test_helper"

# H4 (article 1159) — « jusqu'à 10 projets récemment visités, non étoilés ».
# L'accueil n'est pas un annuaire, c'est un plan de travail : dossiers, étoiles,
# puis LÀ OÙ L'ON ÉTAIT — dix au plus, du plus récent au plus ancien. Les
# jamais-visités se classent SOUS tout visité (par fraîcheur de création) : un
# projet créé hier par un collègue ne double pas celui où j'étais il y a une
# heure. Ce qui tombe reste à un geste : ⌘J, La totale.
class HomeRecentsTest < ActionDispatch::IntegrationTest
  include ActiveSupport::Testing::TimeHelpers

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "entrer dans un projet enregistre la visite, puis la rafraîchit sans dupliquer" do
    project = Project.create!(hub: @hub, name: "Verger", kind: "circle", access: "all_access", creator: @user)

    assert_difference "ProjectVisit.count", 1 do
      get project_path(project, ancienne: 1)
      assert_response :success
    end

    premiere = ProjectVisit.find_by!(user: @user, project: project).visited_at
    travel 10.minutes do
      assert_no_difference "ProjectVisit.count" do
        get project_path(project, ancienne: 1)
      end
    end
    assert_operator ProjectVisit.find_by!(user: @user, project: project).visited_at, :>, premiere
  end

  # L'adhésion est un objet de CONTRÔLE D'ACCÈS (`visible?` passe par
  # `project.members`). Une visite ne doit JAMAIS en créer une : un lecteur
  # `all_access` deviendrait membre — et garderait l'accès si le projet
  # repassait `invite_only`.
  test "visiter un projet ne crée jamais d'adhésion" do
    project = Project.create!(hub: @hub, name: "Prairie", kind: "circle", access: "all_access", creator: users(:two))

    assert_no_difference "ProjectMembership.count" do
      get project_path(project, ancienne: 1)
      assert_response :success
    end
  end

  test "l'accueil montre au plus dix projets, du plus récemment visité au plus ancien, sans les étoilés" do
    etoile = Project.create!(hub: @hub, name: "Etoile", kind: "circle", access: "all_access", creator: @user)
    ProjectMembership.find_or_create_by!(project: etoile, user: @user).update!(starred: true)
    # Visité à l'instant ET étoilé → il vit dans « Favoris », jamais dans « Récemment visités ».
    ProjectVisit.create!(user: @user, project: etoile, visited_at: 1.minute.ago)

    onze = 11.times.map { |i| Project.create!(hub: @hub, name: format("P%02d", i), kind: "circle", access: "all_access", creator: @user) }
    onze.each_with_index do |p, i|
      ProjectVisit.create!(user: @user, project: p, visited_at: (11 - i).hours.ago)
    end

    get root_path(ancienne: 1)
    assert_response :success

    assert_select "[data-testid=home-recents]", 1 do |(grille)|
      hrefs = css_select(grille, "a[href^='/projects/']").map { |a| a["href"] }
      attendu = onze.reverse.first(10).map { |p| project_path(p) }
      assert_equal attendu, hrefs, "l'ordre des cartes doit être la récence de visite, coupée à dix"
    end
  end

  # Le repli des jamais-visités : ils se classent SOUS tout visité, par
  # fraîcheur de création — jamais au-dessus (un COALESCE naïf inverserait).
  test "un projet jamais visité se classe sous les visités, quelle que soit sa fraîcheur" do
    visite = Project.create!(hub: @hub, name: "Visite hier", kind: "circle", access: "all_access", creator: @user)
    ProjectVisit.create!(user: @user, project: visite, visited_at: 1.day.ago)
    jamais = Project.create!(hub: @hub, name: "Cree a l'instant", kind: "circle", access: "all_access", creator: @user)

    get root_path(ancienne: 1)

    assert_select "[data-testid=home-recents]", 1 do |(grille)|
      hrefs = css_select(grille, "a[href^='/projects/']").map { |a| a["href"] }
      assert_operator hrefs.index(project_path(visite)), :<, hrefs.index(project_path(jamais)),
        "le visité d'hier passe avant le créé à l'instant"
    end
  end
end
