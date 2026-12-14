require "test_helper"

# « Mes heures » façon Airtable — demande Michael du 2026-10-24 : la liste brute
# devient une grille par mois, et chaque attribut d'une ligne s'édite depuis sa
# cellule (PATCH /my/timesheets/:id/field), sans passer par l'écran « Modifier ».
class MesHeuresEditionEnLigneTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @projet = Project.create!(hub: @hub, name: "Jardin d'Erpent", kind: "design", creator: users(:one),
                              time_tracking_enabled: true)
    @projet.project_memberships.find_or_create_by!(user: @user)
    @ligne = heure(hours: 3, billable: true, worked_on: Date.new(2026, 10, 2))
  end

  def heure(hours:, billable:, worked_on: Date.current, user: @user, beyond_package: false)
    Recording.compose!(bucket: @projet, creator: user, parent: nil, title: "temps",
                       recordable: Timesheet.new(user: user, hours: hours, billable: billable,
                                                 beyond_package: beyond_package, worked_on: worked_on))
  end

  def champ(recording, field, value)
    patch champ_my_timesheet_path(recording), params: { field: field, value: value, preset: "all" }, as: :turbo_stream
  end

  test "la liste se range par mois, avec le sous-total du mois" do
    heure(hours: 1.5, billable: false, worked_on: Date.new(2026, 10, 20))
    heure(hours: 4, billable: true, worked_on: Date.new(2026, 9, 12))

    get my_timesheets_path(ancienne: 1, preset: "all")
    assert_select "[data-testid=mes-heures-mois]", 2
    # 2026-10-28 — le sous-total vit SOUS le mois : facturable, Semos, km.
    assert_select "[data-testid=mes-heures-mois] tr:last-child[data-testid=mes-heures-mois-sous-total]", 2
    assert_equal [ "3 h facturables", "4 h facturables" ], css_select("[data-testid=mes-heures-mois-facturable]").map { |n| n.text.strip }
    assert_equal [ "1,5 h Semos", "0 h Semos" ], css_select("[data-testid=mes-heures-mois-semos]").map { |n| n.text.strip }
    assert_select "[data-testid=mes-heures-mois-km]", 2
    assert_match "Octobre 2026", css_select("[data-testid=mes-heures-mois]").first.text
    assert_select "[data-testid=timesheet-cell-hours][data-controller~=cellule]", 3
  end

  test "une seule colonne « Notes ou phase », actions visibles, sans titre ni total" do
    get my_timesheets_path(ancienne: 1, preset: "all")
    assert_select "#mes-heures-detail th", text: "Notes ou phase"
    assert_select "#mes-heures-detail th", text: "Phase", count: 0
    assert_select "[data-testid=timesheet-cell-phase]", 0
    assert_select "#mes-heures-detail h2", 0
    assert_no_match(/Détail des heures|cliquer sur une cellule/, response.body)
    assert_select "td.sticky [data-testid=timesheet-row-edit]", 1
  end

  test "la barre du projet le plus chargé prend toute la largeur" do
    autre = Project.create!(hub: @hub, name: "Autre chantier", kind: "design", creator: users(:one),
                            time_tracking_enabled: true)
    autre.project_memberships.find_or_create_by!(user: @user)
    Recording.compose!(bucket: autre, creator: @user, parent: nil, title: "temps",
                       recordable: Timesheet.new(user: @user, hours: 1, billable: true, worked_on: Date.new(2026, 10, 3)))
    get my_timesheets_path(ancienne: 1, preset: "all")
    largeurs = css_select("[data-testid=projet-barre]").map { |n| n["style"][/width: ([\d.]+)%/, 1].to_f }
    assert_equal 100.0, largeurs.max
    assert_operator largeurs.min, :<, 100.0
  end

  test "les heures s'éditent en ligne, virgule comprise, et le résumé suit" do
    champ(@ligne, "hours", "4,5")
    assert_response :success
    assert_in_delta 4.5, @ligne.recordable.reload.hours.to_f
    assert_match "4.5 h", @ligne.reload.title
    assert_match 'target="mes-heures-resume"', response.body
    assert_match 'target="mes-heures-detail"', response.body
    assert_match "cellule-enregistree", response.body
  end

  test "la nature s'écrit en trois valeurs" do
    champ(@ligne, "nature", "hors_forfait")
    sheet = @ligne.recordable.reload
    assert sheet.billable? && sheet.beyond_package?

    champ(@ligne, "nature", "benevole")
    sheet.reload
    assert_not sheet.billable?
    assert_not sheet.beyond_package?
  end

  test "date, note, phase et kilomètres" do
    champ(@ligne, "worked_on", "2026-09-30")
    champ(@ligne, "description", "Relevé de terrain")
    champ(@ligne, "phase", "Design")
    champ(@ligne, "kilometers", "42")
    sheet = @ligne.recordable.reload
    assert_equal Date.new(2026, 9, 30), sheet.worked_on
    assert_equal "Relevé de terrain", sheet.description
    assert_equal "Design", sheet.phase
    assert_equal 42, sheet.kilometers
  end

  test "une valeur refusée revient en 422, avec son message, sans rien écrire" do
    champ(@ligne, "hours", "0")
    assert_response :unprocessable_entity
    assert_match "Heures : doit être supérieur à 0", response.body
    assert_in_delta 3, @ligne.recordable.reload.hours.to_f
  end

  test "le projet et les champs hors liste ne s'éditent pas d'ici" do
    champ(@ligne, "user_id", users(:one).id)
    assert_response :unprocessable_entity
    assert_equal @user.id, @ligne.recordable.reload.user_id
  end

  test "les heures d'un autre ne s'éditent pas" do
    autre = heure(hours: 2, billable: true, user: users(:one))
    champ(autre, "hours", "9")
    assert_response :not_found
    assert_in_delta 2, autre.recordable.reload.hours.to_f
  end

  test "des kilomètres remboursés : la cellule est verrouillée, et le serveur les garde" do
    sheet = @ligne.recordable
    sheet.update_columns(kilometers: 12)
    claim = @hub.mileage_claims.create!(user: @user, kilometers: 12, period: "10/2026")
    sheet.update_columns(mileage_claim_id: claim.id)

    get my_timesheets_path(ancienne: 1, preset: "all")
    assert_select "[data-testid=timesheet-cell-km][data-verrouillee=true]"

    champ(@ligne, "kilometers", "99")
    assert_equal 12, sheet.reload.kilometers
  end
end
