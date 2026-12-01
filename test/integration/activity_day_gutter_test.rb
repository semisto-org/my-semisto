require "test_helper"
require "cgi"

# #1132 — LA COLONNE DE DATE SURVIT À LA FRONTIÈRE DE PAGE.
#
# `activity/_days` omet la pastille de date quand une journée est coupée par une
# frontière de tranche (`suite`) : deux fois « 2 septembre » se lirait comme deux
# journées, et le compte de personnes actives de la seconde tranche mentirait.
# L'omission était juste ; sa conséquence ne l'était pas. Sur écran large la
# section est une rangée à deux colonnes — la pastille à gauche, le résumé à
# droite — et retirer la pastille retirait la colonne : le premier bloc de la
# seconde tranche revenait se coller au bord gauche, seul désaligné de tout le
# fil. L'œil perd la colonne au moment précis où il en a le plus besoin, quand
# il fait défiler.
#
# Le remède est une GOUTTIÈRE : la même pastille, à la même date, rendue mais
# invisible (`visibility: hidden` + `aria-hidden`), donc exactement de la même
# largeur. Elle tient la colonne sans rien annoncer. En étroit (`< lg`) la
# pastille se lit AU-DESSUS du bloc et il n'y a pas de colonne à tenir : la
# gouttière y est absente du flux (`hidden`), sinon elle creuserait un vide de
# la hauteur d'une pastille au milieu du fil.
#
# Ce banc porte les DEUX écrans qui partagent le partial — `/activity` et le fil
# d'un projet — parce que l'AC exige un seul correctif pour les deux. La preuve
# GÉOMÉTRIQUE (le bloc est réellement à la même abscisse) est au navigateur,
# dans `test/system/activity_infinite_feed_test.rb` : le HTML ne sait pas ce que
# vaut une largeur.
class ActivityDayGutterTest < ActionDispatch::IntegrationTest
  PAGE = ActivityController::PAGE_LIMIT

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording

    # Une SEULE journée, plus d'événements que le plafond : la frontière de
    # tranche tombe donc forcément DANS cette journée — c'est le cas du défaut.
    base = Time.current.change(hour: 14)
    Event.insert_all(
      Array.new(PAGE + 30) do |i|
        moment = base - (i * 5).seconds
        { action: "created", actor_id: @user.id, bucket_id: @project.id,
          target_type: "Recording", target_id: @board.id, details: {},
          created_at: moment, updated_at: moment }
      end
    )
  end

  test "#1132 — sur `/activity`, la journée coupée garde sa colonne sans se redater" do
    get activity_feed_path
    assert_response :success
    assert_select "[data-testid=activity-day] [data-testid=date-chip]", 1,
      "la première tranche date sa journée une fois"
    assert_select "[data-testid=activity-day-gutter]", 0,
      "…et n'a aucune gouttière : sa pastille est bien là"

    get suite_url(response.body)
    assert_response :success
    assert_journee_coupee_alignee
  end

  test "#1132 — sur le fil d'un projet, le MÊME geste, sans correctif recopié" do
    get feed_project_activity_path(@project)
    assert_response :success
    assert_select "[data-testid=activity-day] [data-testid=date-chip]", 1

    get suite_url(response.body)
    assert_response :success
    assert_journee_coupee_alignee
  end

  # Le correctif vit dans le partial PARTAGÉ : les deux écrans rendent donc, pour
  # la même matière, exactement la même gouttière. Si quelqu'un recopiait le
  # geste dans l'un des deux, les deux fragments divergeraient et cette
  # comparaison rougirait avant l'écran.
  test "#1132 — les deux écrans rendent la même gouttière, au caractère près" do
    get activity_feed_path
    get suite_url(response.body)
    globale = css_select("[data-testid=activity-day-gutter]").first.to_html

    get feed_project_activity_path(@project)
    get suite_url(response.body)
    projet = css_select("[data-testid=activity-day-gutter]").first.to_html

    assert_equal globale, projet,
      "un seul partial, une seule gouttière — pas deux copies qui divergeront"
  end

  private

  # L'URL du cadre paresseux de la tranche suivante, telle que la page l'écrit.
  def suite_url(body)
    url = body[/src="([^"]*activity\/page[^"]*)"/, 1]
    assert url.present?, "la première tranche doit poser le cadre de la suite"
    CGI.unescapeHTML(url)
  end

  def assert_journee_coupee_alignee
    jours = css_select("[data-testid=activity-day]")
    assert_equal 1, jours.size, "la suite ne ramène que la fin de la même journée"

    assert_select "[data-testid=activity-day] [data-testid=date-chip]", 0,
      "la journée coupée ne se redate pas : une journée continue garde une seule mention de sa date"
    assert_select "[data-testid=activity-actors]", 0,
      "ni son compte de personnes actives, qui ne compterait que la part de cette tranche"

    gouttieres = css_select("[data-testid=activity-day-gutter]")
    assert_equal 1, gouttieres.size,
      "…mais la colonne de date, elle, reste tenue : sans gouttière, le bloc revient au bord gauche"
    gouttiere = gouttieres.first
    assert_equal "true", gouttiere["aria-hidden"],
      "la gouttière tient une largeur, elle ne dit rien — un lecteur d'écran ne doit pas l'entendre"
    assert_includes gouttiere["class"], "invisible",
      "elle occupe sa place sans se voir"
    assert_includes gouttiere["class"], "hidden",
      "…et disparaît du flux en étroit, où la pastille se lit au-dessus et non à gauche"
    assert_includes gouttiere["class"], "lg:block",
      "…pour ne reprendre sa place qu'à partir du seuil où la rangée passe à deux colonnes"
    assert_select "[data-testid=activity-day-gutter] [data-testid=date-chip-suite]", 1,
      "sa largeur est celle de la vraie pastille du jour — c'est la même, à la même date"
    assert_nil gouttiere.at_css("[data-testid=date-chip-suite]")["title"],
      "et sans infobulle : rien à survoler sur ce qui ne se voit pas"
  end
end
