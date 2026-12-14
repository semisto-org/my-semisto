require "application_system_test_case"

# Calendrier (#10, art. 1120/1109) — composer plein : notes, Circle, participants,
# langage naturel, récurrence personnalisée (révélée par Stimulus). Capture desktop
# + mobile + preuve que la config custom apparaît au choix « personnalisé ».
#
# `view: "calendar"` sur les visites du calendrier : #580 a renversé le défaut de
# l'outil — il s'ouvre sur l'AGENDA, comme le vrai Basecamp (VISUAL-SPEC.md §12), et
# la grille se demande. Ces tests mesurent la grille ; ils la nomment désormais.
class ScheduleComposerTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
  end

  test "the full event composer reveals custom recurrence config" do
    sign_in_as @user
    visit new_schedule_schedule_entry_path(@schedule, ancienne: 1)
    assert_selector "[data-testid=schedule-entry-form]"
    # Le champ « langage naturel » a cédé la place au composant date+heure du
    # DS (#252 — #696, tri « périmé ») : deux champs natifs.
    assert_field "schedule_entry[starts_at_date]"
    assert_selector "[data-testid=participants-field]" # G4 — chips typeahead (ex-select)
    # Blocs custom cachés par défaut.
    assert_no_selector "[data-testid=custom-weekly]:not([hidden])"
    screenshot_responsive("calendar-composer")

    # Les sections sont des panneaux chips+section (plus des <details>) —
    # révélation déterministe (#696).
    page.execute_script("document.querySelectorAll('[data-composer-actions-target=section]').forEach((s) => { s.hidden = false })")
    # Choisir « Hebdomadaire personnalisé… » révèle l'intervalle + les jours.
    select I18n.t("schedule.recurrence.weekly_custom"), from: "schedule_entry[recurrence]"
    assert_selector "[data-testid=custom-weekly]:not([hidden])", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=repeat-until]:not([hidden])"
    screenshot_responsive("calendar-composer-custom")
  end
end
