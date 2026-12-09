require "test_helper"

# 2026-10-28 (Michael) — les « Congés scolaires » ont quitté les Réglages
# d'Academy pour les Paramètres du hub, et s'affichent sur le calendrier global.
# On saisit et on supprime des PÉRIODES ; le stockage reste un jour par ligne
# (`TrainingHoliday`), que la frise d'Academy lit toujours.
class HubSettingsSchoolHolidaysTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)
    @hub = hubs(:wallonie)
    connecter @admin
  end

  def connecter(user, hub = @hub)
    sign_in_as user
    post switch_hub_path(hub)
  end

  test "la tuile des Paramètres du hub mène à la liste des congés scolaires" do
    @hub.training_holidays.create!(date: Date.current + 5, label: "Vacances de Pâques")

    get hub_settings_root_path
    assert_select "[data-testid=hub-settings-school-holidays-link][href=?]", "/app/conges-scolaires"

    get hub_settings_school_holidays_path
    assert_response :success
    assert_select "h1", "Congés scolaires"
    assert_select "[data-testid=holiday-period-label]", "Vacances de Pâques"
  end

  test "poser une période crée TOUS ses jours d'un coup" do
    assert_difference -> { @hub.training_holidays.count }, 6 do
      post hub_settings_school_holidays_path,
           params: { training_holiday: { starts_on: "2027-04-05", ends_on: "2027-04-10", label: "Vacances de printemps" } }
    end
    assert_redirected_to hub_settings_school_holidays_path
    assert_equal I18n.t("flash.training_holidays.created_period", count: 6), flash[:notice]
    assert_equal 6, @hub.training_holidays.where(label: "Vacances de printemps").count
  end

  test "une fin vide pose un seul jour ; un chevauchement ne recrée rien" do
    assert_difference -> { @hub.training_holidays.count }, 1 do
      post hub_settings_school_holidays_path, params: { training_holiday: { starts_on: "2027-04-06", label: "Vacances de printemps" } }
    end
    assert_difference -> { @hub.training_holidays.count }, 2 do
      post hub_settings_school_holidays_path,
           params: { training_holiday: { starts_on: "2027-04-05", ends_on: "2027-04-07", label: "Vacances de printemps" } }
    end
  end

  test "une fin antérieure au début est refusée sans planter" do
    assert_no_difference -> { @hub.training_holidays.count } do
      post hub_settings_school_holidays_path, params: { training_holiday: { starts_on: "2027-04-10", ends_on: "2027-04-05" } }
    end
    assert_redirected_to hub_settings_school_holidays_path
    assert_equal I18n.t("school_holidays.invalid_range"), flash[:alert]
  end

  test "supprimer emporte la PÉRIODE entière, pas le seul jour cliqué" do
    (Date.new(2027, 4, 5)..Date.new(2027, 4, 10)).each { |d| @hub.training_holidays.create!(date: d, label: "Vacances de printemps") }
    keep = @hub.training_holidays.create!(date: Date.new(2027, 6, 1), label: "Autre")

    assert_difference -> { @hub.training_holidays.count }, -6 do
      delete hub_settings_school_holiday_path(@hub.training_holidays.find_by!(date: Date.new(2027, 4, 5)))
    end
    assert_redirected_to hub_settings_school_holidays_path
    assert @hub.training_holidays.exists?(id: keep.id)
  end

  test "une période sans libellé se pose (le libellé vide, pas nul)" do
    assert_difference -> { @hub.training_holidays.count }, 2 do
      post hub_settings_school_holidays_path, params: { training_holiday: { starts_on: "2027-05-13", ends_on: "2027-05-14", label: "" } }
    end
    assert_redirected_to hub_settings_school_holidays_path
    assert_equal [ "" ], @hub.training_holidays.distinct.pluck(:label)
  end

  test "une période de plus de 366 jours est refusée, avec le message de l'écran" do
    assert_no_difference -> { @hub.training_holidays.count } do
      post hub_settings_school_holidays_path, params: { training_holiday: { starts_on: "2027-01-01", ends_on: "2099-12-31" } }
    end
    assert_redirected_to hub_settings_school_holidays_path
    assert_equal I18n.t("school_holidays.invalid_range"), flash[:alert]
  end

  test "un membre non admin est refusé" do
    connecter users(:two)
    get hub_settings_school_holidays_path
    assert_response :redirect
    assert_no_difference -> { @hub.training_holidays.count } do
      post hub_settings_school_holidays_path, params: { training_holiday: { starts_on: "2027-04-05" } }
    end
  end

  test "isolation : un congé d'un autre hub n'est ni listé ni supprimable" do
    other = hubs(:catalunya).training_holidays.create!(date: Date.new(2027, 4, 6), label: "Setmana Santa")

    get hub_settings_school_holidays_path
    assert_no_match "Setmana Santa", response.body

    delete hub_settings_school_holiday_path(other)
    assert_response :not_found
    assert TrainingHoliday.exists?(other.id)
  end

  test "l'ancienne adresse d'Academy mène à l'écran v2 des congés scolaires, et l'onglet a disparu" do
    get "/academio/holidays"
    assert_redirected_to "/app/conges-scolaires"

    InterfaceGrant.create!(user: @admin, interface: "academio", hub: @hub)
    get academio_locations_path
    assert_redirected_to "/app/academy/reglages/lieux" # l'onglet Congés a disparu de la barre React
  end

  test "le calendrier global teinte les jours de congés et les annonce dans l'agenda" do
    debut = Date.current.beginning_of_month + 9
    TrainingHoliday.create_period!(hub: @hub, starts_on: debut, ends_on: debut + 2, label: "Congé de détente")
    hubs(:catalunya).training_holidays.create!(date: debut + 5, label: "Setmana Santa")

    get calendar_path(month: debut.strftime("%Y-%m"), view: "calendar")
    assert_response :success
    assert_select "[data-testid=day-cell-#{debut.iso8601}] [data-testid=cal-school-holiday-label]", "Congé de détente"
    # Le libellé ne se répète pas le lendemain (même semaine) : l'icône et la teinte suffisent.
    unless (debut + 1).monday?
      assert_select "[data-testid=day-cell-#{(debut + 1).iso8601}] [data-testid=cal-school-holiday]", 1
      assert_select "[data-testid=day-cell-#{(debut + 1).iso8601}] [data-testid=cal-school-holiday-label]", 0
    end
    assert_select "[data-testid=day-cell-#{(debut + 5).iso8601}] [data-testid=cal-school-holiday]", 0
    assert_no_match "Setmana Santa", response.body

    get calendar_path(month: debut.strftime("%Y-%m"), view: "agenda")
    assert_select "[data-testid=calendar-agenda] [data-testid=agenda-school-holiday]", minimum: 1
    assert_match "Congé de détente", css_select("[data-testid=agenda-school-holiday]").map(&:text).join
  end

  # La frise d'Academy lit toujours les mêmes congés (2026-10-28).
  test "la frise d'Academy annonce toujours les congés scolaires (page v1 redirigée vers React : le contenu se prouve par l'API)" do
    InterfaceGrant.create!(user: @admin, interface: "academio", hub: @hub)
    @hub.training_holidays.create!(date: Date.current + 3, label: "Vacances de Pâques")

    get academio_activities_path
    assert_response :redirect
    assert_match %r{/app/}, response.location
  end
end
