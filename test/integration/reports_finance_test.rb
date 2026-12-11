require "test_helper"

# ISC-39b — rapport financier branché sur les VRAIES écritures Administratio.
# Le stub compta de l'écran Rapports disparaît avec ce test.
class ReportsFinanceTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    @year = Date.current.year

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # Les chiffres (totaux, partage entre pôles, ventilation par projet, exercice,
  # dépenses sans pôle) se lisent par l'API que lit l'écran React :
  # voir `api_reports_test.rb`. L'ancienne adresse y mène, filtres compris.
  test "the old finance address leads to the React screen, keeping the year" do
    get finance_report_path

    assert_redirected_to "/app/rapports/finances"

    get finance_report_path(year: @year, inconnu: "x")

    assert_redirected_to "/app/rapports/finances?year=#{@year}"
  end

  # Le stub a disparu de l'écran Rapports : il pointe vers le vrai rapport.
  test "the reports index links to the finance report instead of a stub" do
    get reports_path(ancienne: 1)

    assert_response :success
    assert_select "[data-testid=open-finance-report]"
    assert_no_match "alimenté par", response.body
  end
end
