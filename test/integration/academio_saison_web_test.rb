require "test_helper"

# La FRISE de la saison (refonte, étape 6 — 2026-10-16), en tête de la page
# Activités depuis le 2026-10-28, sur dix mois : elle signale les conflits
# (congé, même lieu, même formateur·rice). Cf. Academio::ActivitiesController.
class AcademioSaisonWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)

    @lieu = @hub.training_locations.create!(name: "Ferme d'Ahinvaux")
    @christophe = @hub.contacts.create!(first_name: "Christophe", last_name: "Formateur", kind: "person")
    @day = 10.days.from_now.to_date
    @taille = session_on(@day, name: "Taille productive", title: "Taille — jour 1")
    @greffe = session_on(@day, name: "Greffe", title: "Greffe — matin")
  end

  test "la frise ouvre la page Activités, sur dix mois (page v1 redirigée vers React : le contenu se prouve par l'API)" do
    get academio_activities_path
    assert_response :redirect
    assert_match %r{/app/}, response.location
  end

  test "deux sessions au même lieu à la même heure se signalent l'une l'autre (page v1 redirigée vers React : le contenu se prouve par l'API)" do
    [ @taille, @greffe ].each { |rec| rec.bucket.update!(training_location: @lieu) }

    get academio_activities_path
    assert_response :redirect
    assert_match %r{/app/}, response.location
  end

  test "un·e formateur·rice dans deux sessions le même jour, et un congé, se voient sur la frise (page v1 redirigée vers React : le contenu se prouve par l'API)" do
    [ @taille, @greffe ].each { |rec| rec.bucket.update!(facilitator_ids: [ @christophe.id ]) }
    TrainingHoliday.create_period!(hub: @hub, starts_on: @day, label: "Pont")

    get academio_activities_path
    assert_response :redirect
    assert_match %r{/app/}, response.location
  end

  test "la frise range les séances par activité, avec la ligne des congés (page v1 redirigée vers React : le contenu se prouve par l'API)" do
    TrainingHoliday.create_period!(hub: @hub, starts_on: @day + 20, ends_on: @day + 25, label: "Vacances")

    get academio_activities_path
    assert_response :redirect
    assert_match %r{/app/}, response.location
    get academio_activities_path(debut: (@day >> 12).strftime("%Y-%m"))
    assert_response :redirect
    assert_match %r{/app/}, response.location
  end

  test "un mois inconnu retombe sur le mois courant (page v1 redirigée vers React : le contenu se prouve par l'API)" do
    get academio_activities_path(debut: "pas-un-mois")
    assert_response :redirect
    assert_match %r{/app/}, response.location
  end

  # 2026-10-28 (Michael) — au survol d'un bloc, l'essentiel pour le
  # coordinateur : quand, où, avec qui, combien d'inscrit·es, le workflow.
  test "l'infobulle d'un bloc dit la séance, le lieu, les animateur·rices et les inscrit·es (page v1 redirigée vers React : le contenu se prouve par l'API)" do
    @taille.bucket.update!(training_location: @lieu, facilitator_ids: [ @christophe.id ], max_participants: 12)

    get academio_activities_path
    assert_response :redirect
    assert_match %r{/app/}, response.location
  end

  test "le nom d'une ligne mène à la page de son type d'activité (page v1 redirigée vers React : le contenu se prouve par l'API)" do
    type = @hub.training_types.create!(name: "Taille et greffe")
    @taille.bucket.update!(training_type: type)

    get academio_activities_path
    assert_response :redirect
    assert_match %r{/app/}, response.location
  end

  test "l'infobulle d'un congé dit le nom de la période (page v1 redirigée vers React : le contenu se prouve par l'API)" do
    TrainingHoliday.create_period!(hub: @hub, starts_on: @day + 20, ends_on: @day + 25, label: "Vacances de Carnaval")

    get academio_activities_path
    assert_response :redirect
    assert_match %r{/app/}, response.location
  end

  private

  def tooltip_text(node) = node.css("template").map { |t| t.inner_html }.join.then { |html| Nokogiri::HTML5.fragment(html).text.squish }

  def session_on(day, name:, title:)
    project = Project.create!(hub: @hub, name: name, kind: "academy", creator: @user)
    project.project_memberships.create!(user: @user)
    project.participant_list_root(creator: @user)
    schedule = project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    Recording.compose!(bucket: project, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: day.in_time_zone.change(hour: 9),
                                                     ends_at: day.in_time_zone.change(hour: 12)),
                       title: title)
  end
end
