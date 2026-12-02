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

  test "la frise ouvre la page Activités, sur dix mois" do
    get academio_activities_path
    assert_response :success
    assert_select "[data-testid=academio-frise]"
    assert_select "[data-testid=saison-frise-range]",
                  text: "#{I18n.l(Date.current.beginning_of_month, format: "%B %Y").capitalize} → #{I18n.l((Date.current.beginning_of_month >> 9), format: "%B %Y")}"
  end

  test "deux sessions au même lieu à la même heure se signalent l'une l'autre" do
    [ @taille, @greffe ].each { |rec| rec.bucket.update!(training_location: @lieu) }

    get academio_activities_path
    assert_select "[data-testid=saison-frise-block][data-conflict=true]", 2
    titres = css_select("[data-testid=saison-frise-block]").map { |b| tooltip_text(b) }
    assert titres.any? { |t| t.include?("Même lieu que Greffe") }
    assert titres.any? { |t| t.include?("Même lieu que Taille productive") }
  end

  test "un·e formateur·rice dans deux sessions le même jour, et un congé, se voient sur la frise" do
    [ @taille, @greffe ].each { |rec| rec.bucket.update!(facilitator_ids: [ @christophe.id ]) }
    TrainingHoliday.create_period!(hub: @hub, starts_on: @day, label: "Pont")

    get academio_activities_path
    titre = tooltip_text(css_select("[data-testid=saison-frise-block]").first)
    assert_match(/Même formateur·rice : #{Regexp.escape(@christophe.display_name)}/, titre)
    assert_match(/Congés scolaires : Pont/, titre)
  end

  test "la frise range les séances par activité, avec la ligne des congés" do
    TrainingHoliday.create_period!(hub: @hub, starts_on: @day + 20, ends_on: @day + 25, label: "Vacances")

    get academio_activities_path
    assert_response :success
    assert_select "[data-testid=saison-frise-row]", 2
    assert_select "[data-testid=saison-frise-row]", text: /Taille productive/
    assert_select "[data-testid=saison-frise-block]", 2
    assert_select "[data-testid=saison-frise-block][data-conflict=true]", 0
    assert_select "[data-testid=saison-frise-holiday]", 1

    get academio_activities_path(debut: (@day >> 12).strftime("%Y-%m"))
    assert_select "[data-testid=saison-frise] [data-testid=empty-state]"
  end

  test "un mois inconnu retombe sur le mois courant" do
    get academio_activities_path(debut: "pas-un-mois")
    assert_response :success
    assert_select "[data-testid=saison-frise-range]", text: /\A#{I18n.l(Date.current.beginning_of_month, format: "%B %Y").capitalize}/
  end

  # 2026-10-28 (Michael) — au survol d'un bloc, l'essentiel pour le
  # coordinateur : quand, où, avec qui, combien d'inscrit·es, le workflow.
  test "l'infobulle d'un bloc dit la séance, le lieu, les animateur·rices et les inscrit·es" do
    @taille.bucket.update!(training_location: @lieu, facilitator_ids: [ @christophe.id ], max_participants: 12)

    get academio_activities_path
    bloc = css_select("[data-testid=saison-frise-block]").find { |b| b.text.include?("Taille — jour 1") }
    assert_nil bloc["title"], "plus de title natif : il doublerait l'infobulle"
    texte = tooltip_text(bloc)
    assert_includes texte, "Taille productive"
    assert_includes texte, "Ferme d'Ahinvaux"
    assert_includes texte, @christophe.display_name
    assert_match %r{0\s*/\s*12}, texte
    assert_match(/9:00–12:00/, texte)
  end

  test "le nom d'une ligne mène à la page de son type d'activité" do
    type = @hub.training_types.create!(name: "Taille et greffe")
    @taille.bucket.update!(training_type: type)

    get academio_activities_path
    assert_select "a[data-testid=saison-frise-row-link][href=?]", academio_activity_path(type), text: "Taille et greffe"
    greffe = @greffe.bucket
    assert_select "a[data-testid=saison-frise-row-link][href=?]", "/app/academy/sessions/#{greffe.training_root.id}/apercu", text: "Greffe"
  end

  test "l'infobulle d'un congé dit le nom de la période" do
    TrainingHoliday.create_period!(hub: @hub, starts_on: @day + 20, ends_on: @day + 25, label: "Vacances de Carnaval")

    get academio_activities_path
    conge = css_select("[data-testid=saison-frise-holiday]").first
    assert_includes conge.css("[data-testid=saison-frise-holiday-tooltip]").text, "Vacances de Carnaval"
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
