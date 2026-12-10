require "application_system_test_case"

# Participants et organisateurs d'un événement (parité Basecamp art. 1120, G4).
#
# #876 — le composant a changé : le typeahead + `datalist` d'origine
# (`shared/_participants_field`) a été REMPLACÉ par LE champ multi-membres
# unique, `shared/people_field` (combobox d'ISC-630). Ce test suit son écran :
# il mesure les mêmes garanties — les participants déjà posés s'affichent, on en
# ajoute un, et le champ caché part avec le bon `name`.
class ScheduleParticipantsTest < ApplicationSystemTestCase
  setup do
    @user  = users(:one)
    @other = users(:two)
    @user.update!(full_name: "Michael Brasseur")
    @other.update!(full_name: "Maïlys Vanloo")
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Jardin école", kind: "design", creator: @user)
    @project.project_memberships.create!(user: @user)
    @project.project_memberships.create!(user: @other)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
  end

  test "les participants existants s'affichent en jetons à l'édition d'un événement" do
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: Time.current.change(hour: 10) + 1.day), title: "Atelier taille")
    rec.recordable.schedule_entry_participants.create!(user: @other)

    sign_in_as @user
    visit edit_schedule_entry_path(rec, ancienne: 1)
    assert_selector "[data-testid='participants-field']", wait: ATTENTE_SERVEUR
    within "[data-testid='participants-field']" do
      # Le jeton est rendu PAR LE SERVEUR : sans lui, rouvrir un formulaire
      # d'édition et enregistrer effacerait les participants déjà choisis.
      assert_selector "[data-token]", text: @other.display_name
      assert_selector "input[type=hidden][name='schedule_entry[participant_ids][]'][value='#{@other.id}']", visible: :all
    end
    screenshot_fullpage("876-evenement-participants")
  end

  test "le champ filtre à la frappe — avec accent — et pose un jeton" do
    sign_in_as @user
    visit new_schedule_schedule_entry_path(@schedule, ancienne: 1)
    assert_selector "[data-testid='participants-input']", wait: ATTENTE_SERVEUR

    # « mailys » sans accent doit trouver « Maïlys » : c'est l'une des qualités
    # d'ISC-630 que le composant unique devait conserver.
    find("[data-testid='participants-input']").click
    find("[data-testid='participants-input']").send_keys("mailys")
    assert_selector "[data-testid='participants-list'] [role=option]", text: @other.display_name
    find("[data-testid='participants-list'] [role=option]").click

    within "[data-testid='participants-field']" do
      assert_selector "[data-token]", text: @other.display_name
      assert_selector "input[type=hidden][name='schedule_entry[participant_ids][]'][value='#{@other.id}']", visible: :all
    end
  end

  test "les organisateurs utilisent LE MÊME champ, sur un autre paramètre" do
    sign_in_as @user
    visit new_schedule_schedule_entry_path(@schedule, ancienne: 1)
    assert_selector "[data-testid='organizers-input']", wait: ATTENTE_SERVEUR

    find("[data-testid='organizers-input']").click
    find("[data-testid='organizers-input']").send_keys("Michael")
    find("[data-testid='organizers-list'] [role=option]").click

    within "[data-testid='organizers-field']" do
      assert_selector "input[type=hidden][name='schedule_entry[organizer_ids][]'][value='#{@user.id}']", visible: :all
    end
    screenshot_fullpage("876-evenement-organisateurs")
  end
end
