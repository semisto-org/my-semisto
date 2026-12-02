require "application_system_test_case"

# ISC-837 (epic #1013) — « Réglages de la formation », l'écran Projecto qui a
# absorbé les détails de la fiche Academio (statut, tarifs, places, hébergement,
# checklist, animateurs) + l'application du gabarit. Atteint par le ••• de l'outil.
class TrainingSettingsScreenTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    # Aucun grant : l'écran est gouverné par l'appartenance au projet (ISC-838).
    @type = @hub.training_types.create!(name: "Stage d'initiation", color: "#22C55E")
    # Les animateurs sont des contacts de l'annuaire Academy (2026-10-07).
    @formatrice = @hub.contacts.create!(kind: "person", first_name: "Iris", last_name: "Formatrice", email: "iris@example.org")
    @formatrice.ranger_dans_academy!
    @hub.contacts.create!(kind: "person", first_name: "Hugo", last_name: "Greffeur", email: "hugo@example.org").ranger_dans_academy!
    @activity = Project.create!(hub: @hub, name: "Taille douce des fruitiers", kind: "academy", creator: @user,
      training_type: @type, academy_status: "confirmed", vat_rate: 6,
      max_participants: 12, registration_mode: "invite", requires_accommodation: true,
      facilitator_ids: [ @formatrice.id ], coordinator_note: "Prévoir le café et les sécateurs.",
      checklist: [ { label: "Réserver le lieu", done: true }, { label: "Envoyer le programme", done: false } ])
    @activity.project_memberships.create!(user: @user)
  end

  test "les réglages de la formation montrent les détails riches, atteints par le ••• de l'outil" do
    @training = @activity.participant_list_root(creator: @user)
    # Le prix de base EST le premier tarif de la formation.
    ParticipantCategory.add_to!(@training, creator: @user, attributes: { label: "Participation", price_euros: "120", deposit_euros: "30" })
    sign_in_as @user

    # Le geste réel : ouvrir l'outil, puis l'onglet « Réglages » de la session
    # (2026-10-28 — la barre et son ••• ont quitté les pages de session).
    # v2 — l'onglet mène aux Réglages de l'app React ; la page v1 reste servie.
    visit participant_list_path(@training)
    assert_selector "[data-testid=session-settings-tab][href='/app/academy/sessions/#{@training.id}/reglages']"
    visit edit_project_training_path(@activity)

    assert_selector "[data-testid=activity-details]"
    assert_selector "[data-testid=activity-status]", text: /Confirm/i
    assert_selector "[data-testid=activity-checklist-progress]", text: "1/2"
    assert_selector "[data-testid=activity-price]"
    assert_field "project[price_euros]", with: "120.0"
    assert_field "project[deposit_euros]", with: "30.0"
    screenshot_responsive("formation-reglages")
  end

  # 2026-10-07 — « Animateurs » propose les contacts de l'annuaire Academy.
  test "le champ Animateurs propose les contacts de l'annuaire Academy" do
    sign_in_as @user
    visit edit_project_training_path(@activity)

    assert_selector "[data-testid=facilitators-token]", text: "Iris"
    find("[data-testid=facilitators-input]").click
    assert_selector "[data-testid=facilitators-list]", text: "Hugo", visible: true
    assert_no_selector "[data-testid=facilitators-list]", text: @user.email_address
    # La capture cadre le haut du document : on y amène le champ en masquant les
    # sections qui le précèdent (type, lieu, prix), sans toucher à la page.
    page.execute_script(<<~JS)
      const details = document.querySelector("[data-testid=activity-details]")
      let el = details.previousElementSibling
      while (el) { el.style.display = "none"; el = el.previousElementSibling }
      document.querySelector("[data-testid=facilitators-input]").focus()
    JS
    screenshot_responsive("formation-animateurs-contacts")
  end
end
