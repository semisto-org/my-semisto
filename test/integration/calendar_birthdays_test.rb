require "test_helper"

# 2026-10-28 (Michael) — la date d'anniversaire se saisit dans « Mon compte »
# (jour + mois) et s'affiche sur le calendrier global pour les membres actifs
# du hub (les humains qui y ont un accès). Rien ne passe d'un hub à l'autre.
class CalendarBirthdaysTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "Mon compte enregistre le jour et le mois de l'anniversaire" do
    get account_path
    assert_select "[data-testid=account-birthday] legend", "Date d'anniversaire"
    assert_select "[data-testid=account-birthday-month] option[value='2']", "Février"

    patch account_path, params: { user: { first_name: "Ada", birthday_day: "29", birthday_month: "2" } }
    assert_redirected_to account_path
    assert_equal [ 29, 2 ], @user.reload.then { |u| [ u.birthday_day, u.birthday_month ] }

    patch account_path, params: { user: { birthday_day: "", birthday_month: "" } }
    assert_redirected_to account_path
    assert_nil @user.reload.birthday_day
  end

  test "une date qui n'existe pas est refusée, et le dit" do
    patch account_path, params: { user: { birthday_day: "31", birthday_month: "4" } }
    assert_response :unprocessable_entity
    assert_select "[data-testid=account-birthday-error]"
    assert_nil @user.reload.birthday_day
  end

  test "le calendrier montre les anniversaires des membres actifs du hub, et seulement eux" do
    jour = Date.current.beginning_of_month + 9
    @user.update!(first_name: "Ada", birthday_day: jour.day, birthday_month: jour.month)
    autre_hub = User.create!(email_address: "catalan@example.com", password: "secret-123456", first_name: "Jordi",
                             birthday_day: jour.day, birthday_month: jour.month)
    Membership.create!(user: autre_hub, hub: hubs(:catalunya), role: "member")
    sans_acces = User.create!(email_address: "ancien@example.com", password: "secret-123456", first_name: "Ancien",
                              birthday_day: jour.day, birthday_month: jour.month)

    get calendar_path(month: jour.strftime("%Y-%m"), view: "calendar")
    assert_response :success
    assert_select "[data-testid=day-cell-#{jour.iso8601}] [data-testid=cal-birthday]", 1
    assert_select "[data-testid=day-cell-#{jour.iso8601}] [data-testid=cal-birthday][title=?]", "Anniversaire de #{@user.full_name}"
    assert_no_match "Jordi", response.body
    assert_no_match sans_acces.first_name, css_select("[data-testid=calendar-grid]").text

    get calendar_path(month: jour.strftime("%Y-%m"), view: "agenda")
    assert_select "[data-testid=agenda-day-#{jour.iso8601}] [data-testid=cal-birthday]", text: /Anniversaire de/
  end

  test "un 29 février s'affiche le 28 les années non bissextiles" do
    @user.update!(birthday_day: 29, birthday_month: 2)

    get calendar_path(month: "2027-02", view: "calendar")
    assert_select "[data-testid=day-cell-2027-02-28] [data-testid=cal-birthday]", 1

    get calendar_path(month: "2028-02", view: "calendar")
    assert_select "[data-testid=day-cell-2028-02-29] [data-testid=cal-birthday]", 1
    assert_select "[data-testid=day-cell-2028-02-28] [data-testid=cal-birthday]", 0
  end
end
