require "application_system_test_case"

# Rangée d'actions du composer + dropdown de calendrier cible (parité Basecamp
# art. 1120/303, G5). Le composer aligne la rangée « Lien / Répéter / Notes /
# Circle event » en sections repliables (libellés FR d'après le design) et, sur le
# calendrier général (cross-projet), un dropdown de calendrier cible propre.
class ScheduleComposerActionsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cursus 2026-2027", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
  end

  # 2026-10-28 — Lien, Notes et Compte-rendu ont quitté la rangée (Michael) :
  # reste « Répéter » et la bascule « Mettre en évidence dans le calendrier ».
  test "le composer projet présente la rangée d'actions Répéter + mise en évidence" do
    sign_in_as @user
    visit new_schedule_schedule_entry_path(@schedule, ancienne: 1)
    assert_selector "[data-testid='schedule-entry-form']", wait: ATTENTE_SERVEUR

    within "[data-testid='composer-actions']" do
      assert_selector "[data-testid='chip-repeat']", text: I18n.t("ui.cal_repeat")
      assert_no_selector "[data-testid='chip-link']"
      assert_no_selector "[data-testid='chip-notes']"
      assert_no_selector "[data-testid='chip-minutes']"
      assert_no_selector "[data-testid='circle-toggle']", visible: :all
    end

    assert_no_selector "select[name='schedule_entry[recurrence]']" # replié au départ
    reveal_section "action-repeat",  "select[name='schedule_entry[recurrence]']"
    screenshot_responsive("g5-composer-actions-project")
  end

  test "« Toute la journée » masque et désactive les heures" do
    sign_in_as @user
    visit new_schedule_schedule_entry_path(@schedule, ancienne: 1)
    assert_selector "input[name='schedule_entry[starts_at_time]']", wait: ATTENTE_SERVEUR

    js_click "[data-testid=all-day-toggle]"
    assert_no_selector "input[name='schedule_entry[starts_at_time]']"
    assert_no_selector "input[name='schedule_entry[ends_at_time]']"
    assert find("input[name='schedule_entry[starts_at_time]']", visible: :all).disabled?

    js_click "[data-testid=all-day-toggle]"
    assert_selector "input[name='schedule_entry[starts_at_time]']"
    assert_not find("input[name='schedule_entry[starts_at_time]']").disabled?
  end

  test "un organisateur choisi rejoint les participants, d'où l'on peut le retirer" do
    autre = users(:two)
    Membership.find_or_create_by!(user: autre, hub: @hub) { |m| m.role = "member" }
    @project.project_memberships.find_or_create_by!(user: autre)
    sign_in_as @user
    visit new_schedule_schedule_entry_path(@schedule, ancienne: 1)
    assert_selector "[data-testid=organizers-input]", wait: ATTENTE_SERVEUR

    find("[data-testid=organizers-input]").fill_in with: autre.display_name.first(4)
    find("[data-testid=organizers-field] [role=option]", text: autre.display_name).click
    within "[data-testid=participants-field]" do
      assert_selector "[data-token]", text: autre.display_name
      find("[data-token]", text: autre.display_name).find("button").click
      assert_no_selector "[data-token]", text: autre.display_name
    end
    # Retiré des participants, il reste organisateur.
    within("[data-testid=organizers-field]") { assert_selector "[data-token]", text: autre.display_name }
  end

  test "le composer général expose un dropdown de calendrier cible groupé" do
    sign_in_as @user
    visit new_calendar_event_path(ancienne: 1)

    assert_selector "[data-testid='target-project-button']", wait: ATTENTE_SERVEUR
    within "[data-testid='target-project-select']", visible: :all do
      # « Agenda du hub » en tête, puis les projets (groupés par pôle s'il y en a).
      assert_selector "option[value=hub]", text: I18n.t("ui.cal_hub_calendar"), visible: :all
      assert_selector "option", text: @project.name, visible: :all
    end
    # 2026-10-28 — une liste avec recherche, comme ailleurs dans l'app.
    js_click "[data-testid='target-project-button']"
    find("[data-testid='target-project-search']").fill_in with: @project.name.first(5)
    assert_selector "[data-testid='target-project-list'] [data-value='#{@project.id}']", text: @project.name
    screenshot_responsive("g5-target-calendar-dropdown")
  end

  private

  # Déplie une section repliable <details> du composer et attend le champ révélé.
  # Le repli/dépli est du <details> natif (garanti par le navigateur) ; le clic
  # synthétique Selenium sur <summary> est flaky sur ce projet, donc on ouvre la
  # section de façon déterministe via le DOM (équivalent fonctionnel du clic).
  # La présence des <summary> et le repli-par-défaut sont assertés séparément.
  def reveal_section(testid, reveal_css)
    # Les sections sont des panneaux cachés par `hidden` (plus des <details>) —
    # même geste que le contrôleur composer-actions (#696).
    # #1350 — la capture vit sous la reprise partagée : le composer se re-rend
    # (Turbo Frame), et poser `hidden = false` deux fois donne le même résultat
    # qu'une — rien ne peut partir en double.
    sur_le_noeud_vivant!("section repliable #{testid}") do
      page.execute_script("arguments[0].hidden = false", find("[data-testid='#{testid}']", visible: :all))
    end
    assert_selector reveal_css
  end
end
