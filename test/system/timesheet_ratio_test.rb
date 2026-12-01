require "application_system_test_case"

# #747 — le ratio au navigateur, aux deux largeurs demandées par la DoD :
# choisir une plage, lire le bloc, et le retrouver identique sur le profil.
class TimesheetRatioTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user, time_tracking_enabled: true)
    @project.project_memberships.find_or_create_by!(user: @user)
    heure(hours: 6, billable: true, rate_cents: 5_000)
    heure(hours: 2, billable: true)
    heure(hours: 2, billable: false)
    # Hors plage « ce mois-ci » : sert à prouver que le preset borne vraiment.
    heure(hours: 40, billable: false, worked_on: 3.months.ago.to_date)
    sign_in_as @user
  end

  def heure(hours:, billable:, worked_on: Date.current, rate_cents: nil)
    Recording.compose!(bucket: @project, creator: @user, parent: nil,
                       recordable: Timesheet.new(user: @user, hours: hours, billable: billable,
                                                 worked_on: worked_on, rate_cents: rate_cents),
                       title: "temps")
  end

  test "« Mes heures » : le bloc, et un preset qui borne pour de bon" do
    visit my_timesheets_path(preset: "month")
    assert_selector "[data-testid=timesheet-ratio]"
    assert_selector "[data-testid=ratio-share]", text: "80 % facturé"
    assert_selector "[data-testid=ratio-value]", text: /300/
    assert_selector "[data-testid=timesheet-row]", count: 3
    screenshot_responsive("747-mes-heures-ratio")

    # « Cette année » ramène les 40 h de bénévolat d'il y a trois mois : la part
    # facturée s'effondre. C'est la preuve que le preset agit sur le RATIO, pas
    # seulement sur la liste.
    js_click "[data-testid=range-preset-year]"
    assert_selector "[data-testid=timesheet-row]", count: 4
    assert_selector "[data-testid=ratio-share]", text: "16 % facturé"
  end

  test "les champs libres du/au l'emportent sur le preset" do
    visit my_timesheets_path(preset: "year")
    page.execute_script(<<~JS, 1.week.ago.to_date.to_s, Date.current.to_s)
      const [d, f] = [arguments[0], arguments[1]]
      document.querySelector("[data-testid=range-from]").value = d
      document.querySelector("[data-testid=range-to]").value = f
    JS
    js_submit "[data-testid=range-submit]"
    assert_selector "[data-testid=timesheet-row]", count: 3
    assert_selector "[data-testid=ratio-share]", text: "80 % facturé"
  end

  test "le profil porte le même bloc, sans qu'on l'ait cherché" do
    visit account_path
    assert_selector "[data-testid=account-timesheet-ratio]"
    assert_selector "[data-testid=ratio-share]"
    assert_selector "[data-testid=ratio-note] a", text: "Changer la plage de dates"
    screenshot_responsive("747-profil-ratio")
  end
end
