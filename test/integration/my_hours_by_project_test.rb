require "test_helper"

# « Mes heures » par projet — demande Michael du 2026-10-23. L'écran sert surtout
# aux designers freelance : ils doivent voir d'un coup d'œil le temps passé sur
# chaque projet, dont les heures facturables et hors forfait client, avec un lien
# vers le Reporting du projet. Le bloc « Facturé vs bénévole » reste.
class MyHoursByProjectTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:two) # simple membre du hub, comme un freelance
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @worksite = projet("Jardin d'Erpent", kind: "design")
    @other_one = projet("Verger de Namur", kind: "design")
  end

  def projet(name, kind:, access: "invite_only")
    p = Project.create!(hub: @hub, name: name, kind: kind, creator: users(:one), access: access,
                        time_tracking_enabled: true)
    p.project_memberships.find_or_create_by!(user: @user)
    p
  end

  def heure(project, hours:, billable:, beyond_package: false)
    Recording.compose!(bucket: project, creator: @user, parent: nil,
                       recordable: Timesheet.new(user: @user, hours: hours, billable: billable,
                                                 beyond_package: beyond_package, worked_on: Date.current),
                       title: "temps")
  end

  def ligne(project) = css_select("[data-testid=mes-heures-projet][data-project-id='#{project.id}']").sole

  test "une ligne par projet : total, dans le forfait, hors forfait, bénévole" do
    heure(@worksite, hours: 6, billable: true)
    heure(@worksite, hours: 2, billable: true, beyond_package: true)
    heure(@worksite, hours: 1.5, billable: false)
    heure(@other_one, hours: 3, billable: true)

    get my_timesheets_path(ancienne: 1)
    assert_response :success

    assert_select "[data-testid=mes-heures-projet]", 2
    erpent = ligne(@worksite)
    assert_equal "9,5 h", erpent.at_css("[data-testid=projet-total]").text.strip
    assert_equal "6 h", erpent.at_css("[data-testid=projet-dans-forfait]").text.strip
    assert_equal "2 h", erpent.at_css("[data-testid=projet-hors-forfait]").text.strip
    assert_equal "1,5 h", erpent.at_css("[data-testid=projet-benevole]").text.strip

    # Le plus gros chantier d'abord.
    assert_equal @worksite.id.to_s, css_select("[data-testid=mes-heures-projet]").first["data-project-id"]
    # Le pied totalise, et le bloc « Facturé vs bénévole » est toujours là.
    assert_match "12,5 h", css_select("[data-testid=mes-heures-total]").sole.text
    assert_select "[data-testid=timesheet-ratio]"
    assert_select "[data-testid=timesheet-row]", 4
  end

  test "chaque projet mène à son Reporting, que le freelance peut ouvrir" do
    heure(@worksite, hours: 4, billable: true)

    get my_timesheets_path(ancienne: 1)
    assert_equal project_reporting_path(@worksite), ligne(@worksite).at_css("[data-testid=projet-reporting]")["href"]

    get project_reporting_path(@worksite, ancienne: 1)
    assert_response :success
  end

  test "le Reporting ne s'ouvre plus sur une session Academy dont on n'est pas" do
    session = Project.create!(hub: @hub, name: "CFC", kind: "academy", creator: users(:one), access: "invite_only")

    get project_reporting_path(session, ancienne: 1)
    assert_response :not_found
  end

  test "pas de lien vers un Reporting qui refuserait la porte" do
    # Un gabarit garde ses heures dans la requête, mais `readable_in_hub` ne
    # l'ouvre à personne : la ligne reste, le lien non.
    template = projet("Gabarit design", kind: "design")
    heure(template, hours: 2, billable: false)
    template.update_columns(is_template: true)

    get my_timesheets_path(ancienne: 1)
    assert_empty ligne(template).css("[data-testid=projet-reporting]")
  end

  test "sans heure, pas de tableau par projet" do
    get my_timesheets_path(ancienne: 1)
    assert_select "[data-testid=mes-heures-par-projet]", 0
    assert_select "[data-testid=ratio-empty]"
  end
end
