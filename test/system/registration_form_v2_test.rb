require "application_system_test_case"

# v2, l'éditeur du formulaire d'inscription publique dans un vrai navigateur :
# depuis le ··· de la fiche v1, « Ouvrir les inscriptions publiques » mène à
# l'écran React ; on y écrit le titre, on ajoute un choix avec ses options, on
# réordonne, on enregistre (en base, dans l'ordre), et la page publique montre
# la question. La page ne déborde ni à 1280, ni à 390, ni à 320 px. Personnes fictives.
class RegistrationFormV2Test < ApplicationSystemTestCase
  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @project = Project.create!(hub: @hub, name: "Chantiers", kind: "circle", creator: @me)
    @project.project_memberships.create!(user: @me)
    agenda = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @me).root_recording
    @event = Recording.compose!(bucket: @project, creator: @me, parent: agenda,
      recordable: ScheduleEntry.new(starts_at: 10.days.from_now.change(hour: 9)), title: "Chantier participatif")
  end

  def switched_to_hub!
    visit hubs_path(ancienne: 1)
    within("[data-testid=hub-list] li", text: @hub.name) { js_click("button", text: I18n.t("hubs.switch")) }
    assert_no_current_path hubs_path, ignore_query: true, wait: SERVER_WAIT
  end

  def write_in_react(field, text)
    page.execute_script(<<~JS, field, text)
      const [champ, valeur] = arguments
      const setter = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(champ), "value").set
      setter.call(champ, valeur)
      champ.dispatchEvent(new Event("input", { bubbles: true }))
    JS
  end

  def overflows? = page.evaluate_script("document.documentElement.scrollWidth > document.documentElement.clientWidth")
  def editor_of = "/app/events/#{@event.id}/registration-form?hub=#{@hub.id}"

  test "ouvrir l'éditeur, écrire, ajouter un choix, réordonner, enregistrer" do
    sign_in_as @me
    switched_to_hub!
    on_mobile(largeur: 390, hauteur: 800) do
      visit editor_of
      title = find("[data-testid=form-builder-title]", wait: SERVER_WAIT)
      write_in_react(title, "Plantons ensemble")
      js_click("[data-testid=form-builder-add-short_text]")
      write_in_react(all("[data-testid=form-builder-label]", minimum: 1).last, "Allergies")
      js_click("[data-testid=form-builder-add-dropdown]")
      assert_selector "[data-testid=form-builder-field]", count: 2
      write_in_react(all("[data-testid=form-builder-label]", count: 2).last, "Repas")
      write_in_react(find("[data-testid=form-builder-options]"), "Végé\nOmni")
      js_click("button[aria-label='Monter « Repas »']")
      assert_equal "Repas", all("[data-testid=form-builder-label]", count: 2).first.value
      js_click("[data-testid=form-builder-save]")
      assert_selector "[data-testid=form-builder-notice]", text: "Formulaire d'inscription enregistré.", wait: SERVER_WAIT
      form = nil
      wait_for_database!("le formulaire n'a pas été enregistré") { (form = @event.recordable.reload.registration_form)&.fields&.size == 2 }
      assert_equal "Plantons ensemble", form.title
      assert_equal %w[Repas Allergies], form.fields.map { _1["label"] }
      assert_equal %w[Végé Omni], form.fields.first["options"]
      screenshot_fullpage "formulaire-inscription"
    end
    visit public_event_registration_path(@event.recordable.registration_form.token)
    assert_text "Plantons ensemble"
    assert_text "Repas"
  end

  test "l'éditeur ne déborde pas, à 1280, 390 et 320 px" do
    @event.recordable.create_registration_form!(enabled: true,
      fields: [ { "id" => "f_long0001", "kind" => "single_choice", "label" => "Unequestionsansaucuneespacepourvoirsilapagedeborde",
                  "help" => "", "required" => true, "options" => [ "Oui" ] } ])
    sign_in_as @me
    switched_to_hub!
    check = lambda do |width|
      visit editor_of
      assert_selector "[data-testid=form-builder-field]", count: 1, wait: SERVER_WAIT
      assert_not overflows?, "l'éditeur déborde à #{width} px"
    end
    page.current_window.resize_to(1280, 900)
    check.call(1280)
    [ 390, 320 ].each { |l| on_mobile(largeur: l, hauteur: 700) { check.call(l) } }
  end
end
