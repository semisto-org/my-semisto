require "test_helper"

# Les PANNEAUX de la barre du bas — leurs « trays », relevés le 2026-08-01 sur le
# Basecamp de Michael.
#
# Chez eux « My Tasks » n'est pas un lien : c'est un `<button data-action="dialog#toggle">`
# qui ouvre un panneau ancré au-dessus de la barre, dont le contenu est une Turbo
# Frame chargée à la demande (`/my/navigation/assignment`). Le panneau porte un
# titre, un bouton « See all my tasks », et des lignes qui disent OÙ vit chaque
# élément (« Card Table: Ready in Cursus 2026-2027 »).
#
# Chez nous, ces quatre-là quittaient la page. C'est la différence entre jeter un
# œil et perdre sa place.
# #784 — « Mes tâches » a QUITTÉ cette famille : chez eux, son onglet n'ouvre pas
# un panneau de 320 px mais un overlay large qui porte l'écran complet. Les
# panneaux ancrés restent la règle pour ses quatre voisins, et ce banc les garde.
class MyBarTraysTest < ActionDispatch::IntegrationTest
  TRAYS = %w[events bookmarks notes].freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
  end

  test "les panneaux de la barre restent des panneaux, pas des liens" do
    get root_path(ancienne: 1)
    assert_response :success

    TRAYS.each do |key|
      assert_select "[data-testid=tray-#{key}]", 1, "le panneau « #{key} » manque à la barre"
      assert_select "[data-testid=tray-toggle-#{key}]", 1
      # Le contenu est une frame, chargée à l'ouverture par le contrôleur.
      assert_select "[data-testid=tray-#{key}] turbo-frame#tray-#{key}", 1
    end

    # Et surtout : ils ne NAVIGUENT plus. Un `a[href]` vers la page complète dans
    # la barre signerait le retour en arrière — c'est l'assertion qui distingue
    # les deux implémentations.
    barre = css_select("footer").first
    hrefs = barre.css("a").map { |a| a["href"] }
    [ calendar_path(view: "agenda"), my_bookmarks_path, my_notes_path ].each do |path|
      assert_not_includes hrefs, path,
        "« #{path} » est redevenu un lien de la barre : le panneau ancré est perdu"
    end
  end

  # #784 — l'onglet « Mes tâches » n'ouvre plus un panneau : il charge la POPUP
  # dans sa frame. Ce que ce banc garde, c'est qu'il ne NAVIGUE toujours pas.
  test "l'onglet des tâches ouvre la popup dans sa frame, sans quitter la page" do
    get root_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=tray-toggle-tasks][data-turbo-frame=?]", "my-tasks-popup"
    assert_select "turbo-frame#my-tasks-popup", 1
    assert_select "[data-testid=tray-tasks]", 0, "« Mes tâches » n'est plus un panneau ancré"
  end

  test "le panneau des événements s'arrête à sept jours, comme le leur" do
    schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    proche = Recording.compose!(bucket: @project, creator: @user, parent: schedule,
                                recordable: ScheduleEntry.new(starts_at: 2.days.from_now), title: "Atelier greffe")
    lointain = Recording.compose!(bucket: @project, creator: @user, parent: schedule,
                                  recordable: ScheduleEntry.new(starts_at: 40.days.from_now), title: "Chantier d'automne")
    [ proche, lointain ].each { |r| ScheduleEntryParticipant.create!(schedule_entry_id: r.recordable_id, user: @user) }

    get my_events_tray_path
    assert_response :success

    titres = css_select("[data-testid=tray-row]").map(&:text)
    assert titres.any? { |t| t.include?("Atelier greffe") }, "l'événement de la semaine doit être là"
    assert titres.none? { |t| t.include?("Chantier d'automne") },
      "leur panneau dit « No events in the next 7 days » — au-delà, c'est « Voir tout »"
  end

  test "un panneau vide le dit, il ne rend pas une liste vide" do
    get my_bookmarks_tray_path
    assert_response :success
    assert_select "[data-testid=tray-empty]", 1
    assert_select "[data-testid=tray-row]", 0
    # Le titre et « Voir tout » restent : un panneau vide reste un panneau.
    assert_select "[data-testid=tray-see-all]", 1
  end

  test "chaque panneau répond hors de tout layout" do
    # Une frame qui rapporterait l'en-tête et la barre du bas les empilerait dans
    # le panneau — et la barre du bas contiendrait alors une seconde barre du bas.
    [ my_events_tray_path, my_bookmarks_tray_path, my_notes_tray_path ].each do |path|
      get path
      assert_response :success
      assert_select "footer", 0, "#{path} rapporte le layout"
      assert_select "[data-testid=perma-toolbar]", 0
    end
  end
end
