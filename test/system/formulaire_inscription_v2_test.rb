require "application_system_test_case"

# v2, l'éditeur du formulaire d'inscription publique dans un vrai navigateur :
# depuis le ··· de la fiche v1, « Ouvrir les inscriptions publiques » mène à
# l'écran React ; on y écrit le titre, on ajoute un choix avec ses options, on
# réordonne, on enregistre (en base, dans l'ordre), et la page publique montre
# la question. La page ne déborde ni à 1280, ni à 390, ni à 320 px. Personnes fictives.
class FormulaireInscriptionV2Test < ApplicationSystemTestCase
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @projet = Project.create!(hub: @hub, name: "Chantiers", kind: "circle", creator: @moi)
    @projet.project_memberships.create!(user: @moi)
    agenda = @projet.install_tool!(kind: "schedule", name: "Agenda", creator: @moi).root_recording
    @event = Recording.compose!(bucket: @projet, creator: @moi, parent: agenda,
      recordable: ScheduleEntry.new(starts_at: 10.days.from_now.change(hour: 9)), title: "Chantier participatif")
  end

  def bascule_sur_le_hub!
    visit hubs_path
    within("[data-testid=hub-list] li", text: @hub.name) { js_click("button", text: I18n.t("hubs.switch")) }
    assert_no_current_path hubs_path, wait: ATTENTE_SERVEUR
  end

  def ecrire_dans_react(champ, texte)
    page.execute_script(<<~JS, champ, texte)
      const [champ, valeur] = arguments
      const setter = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(champ), "value").set
      setter.call(champ, valeur)
      champ.dispatchEvent(new Event("input", { bubbles: true }))
    JS
  end

  def deborde? = page.evaluate_script("document.documentElement.scrollWidth > document.documentElement.clientWidth")
  def editeur = "/app/events/#{@event.id}/registration-form?hub=#{@hub.id}"

  test "ouvrir depuis la fiche, écrire, ajouter un choix, réordonner, enregistrer" do
    sign_in_as @moi
    bascule_sur_le_hub!
    visit schedule_entry_path(@event)
    # Le ··· de la fiche : on déplie ses panneaux, comme overflow_menu_test.
    page.execute_script("document.querySelectorAll('[data-overflow-menu-target=panel]').forEach((p) => { p.hidden = false; p.classList.add('is-open') })")
    js_click("[data-testid=event-registration-open]")
    assert_current_path editeur, wait: ATTENTE_SERVEUR
    en_mobile(largeur: 390, hauteur: 800) do
      visit editeur
      titre = find("[data-testid=form-builder-title]", wait: ATTENTE_SERVEUR)
      ecrire_dans_react(titre, "Plantons ensemble")
      js_click("[data-testid=form-builder-add-short_text]")
      ecrire_dans_react(all("[data-testid=form-builder-label]", minimum: 1).last, "Allergies")
      js_click("[data-testid=form-builder-add-dropdown]")
      assert_selector "[data-testid=form-builder-field]", count: 2
      ecrire_dans_react(all("[data-testid=form-builder-label]", count: 2).last, "Repas")
      ecrire_dans_react(find("[data-testid=form-builder-options]"), "Végé\nOmni")
      js_click("button[aria-label='Monter « Repas »']")
      assert_equal "Repas", all("[data-testid=form-builder-label]", count: 2).first.value
      js_click("[data-testid=form-builder-save]")
      assert_selector "[data-testid=form-builder-notice]", text: "Formulaire d'inscription enregistré.", wait: ATTENTE_SERVEUR
      form = nil
      attendre_en_base!("le formulaire n'a pas été enregistré") { (form = @event.recordable.reload.registration_form)&.fields&.size == 2 }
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
    sign_in_as @moi
    bascule_sur_le_hub!
    verifier = lambda do |largeur|
      visit editeur
      assert_selector "[data-testid=form-builder-field]", count: 1, wait: ATTENTE_SERVEUR
      assert_not deborde?, "l'éditeur déborde à #{largeur} px"
    end
    page.current_window.resize_to(1280, 900)
    verifier.call(1280)
    [ 390, 320 ].each { |l| en_mobile(largeur: l, hauteur: 700) { verifier.call(l) } }
  end
end
