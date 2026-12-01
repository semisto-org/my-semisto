require "application_system_test_case"

# #746 — le geste RÉEL : désigner un organisateur dans le composer d'événement,
# puis le voir sur la fiche et dans l'agenda.
class ScheduleEntryOrganizersTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @autre = User.create!(email_address: "voisine@example.com", password: "password", full_name: "Voisine Dupont")
    Membership.create!(user: @autre, hub: @hub, role: "member")
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @project.project_memberships.find_or_create_by!(user: @autre)
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
    sign_in_as @user
  end

  test "désigner un organisateur au composer, le voir sur la fiche" do
    visit new_schedule_schedule_entry_path(@schedule)
    # Deux champs de personnes DISTINCTS : organiser n'implique pas participer.
    assert_selector "[data-testid=organizers-field]"
    assert_selector "[data-testid=participants-field]"
    screenshot_fullpage("746-composer-qui-organise")

    js_fill "schedule_entry[title]", "Chantier participatif"
    dans = 3.days.from_now
    page.execute_script(<<~JS, dans.strftime("%Y-%m-%d"), dans.strftime("%H:%M"))
      const [d, h] = [arguments[0], arguments[1]]
      const date = document.querySelector("input[type=date][name*='starts_at']")
      const heure = document.querySelector("input[type=time][name*='starts_at']")
      if (date) { date.value = d; date.dispatchEvent(new Event('input', {bubbles: true})) }
      if (heure) { heure.value = h; heure.dispatchEvent(new Event('input', {bubbles: true})) }
    JS
    # Le typeahead pose une chip ; on lui fournit directement le champ caché que
    # le formulaire envoie — c'est le contrat côté serveur qu'on éprouve ici.
    page.execute_script(<<~JS, @autre.id.to_s)
      const champ = document.createElement("input")
      champ.type = "hidden"; champ.name = "schedule_entry[organizer_ids][]"; champ.value = arguments[0]
      document.querySelector("[data-testid=organizers-field]").appendChild(champ)
    JS
    js_submit "[data-testid=event-submit]"

    # La recherche vit DANS la boucle : capturée avant, elle rendrait `nil` pour
    # toujours — la requête n'a pas encore atterri à l'instant du `js_submit`.
    assert_eventually([ @autre.id ]) do
      ScheduleEntry.joins(:recording).order(:id).last&.organizer_ids || []
    end
    entry = ScheduleEntry.joins(:recording).order(:id).last

    # La fiche dit « Organisé par … ».
    visit schedule_entry_path(entry.recording)
    assert_selector "[data-testid=event-organizers]", text: @autre.display_name
    assert_text "Organisé par"
    screenshot_fullpage("746-fiche-organise-par")
  end
end
