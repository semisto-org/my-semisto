require "application_system_test_case"

# ISC-837 (epic #1013, phase 1) — LE PARCOURS DE MOHAMMAD, au navigateur.
#
# Academio pour voir la saison, un clic, et tout se passe dans le projet : la page
# de l'outil « Formation » porte le vivant (note, lien d'inscription, participants,
# séances, packs, portes vers présences et retours), et le ••• mène aux réglages.
#
# Le mobile est mesuré à 390 px — la largeur d'un iPhone courant. Le décor commun
# visait 414 jusqu'à #1215 ; un écran qui tient à 414 peut déborder à 390, et une
# formation se consulte au téléphone, sur le terrain. La sonde est `scrollWidth`
# contre `innerWidth` : c'est le débordement RÉEL, pas une impression.
class TrainingToolTest < ApplicationSystemTestCase
  MOBILE_390 = [ 390, 844 ].freeze

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)

    @type = @hub.training_types.create!(name: "Stage d'initiation", color: "#22C55E")
    @lieu = @hub.training_locations.create!(name: "Ferme des 4 Sources")
    @activity = Project.create!(hub: @hub, name: "Taille douce des fruitiers", kind: "academy",
                                creator: @user, training_type: @type, training_location: @lieu,
                                academy_status: "confirmed", registration_mode: "open",
                                max_participants: 12, price_cents: 25000,
                                coordinator_note: "Prévoir le café et les sécateurs.",
                                starts_on: Date.new(2026, 10, 3), ends_on: Date.new(2026, 10, 4))
    @activity.project_memberships.create!(user: @user)
    @training = @activity.participant_list_root(creator: @user)

    schedule = @activity.install_tool!(kind: "schedule", creator: @user).root_recording
    Recording.compose!(bucket: @activity, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: 3.days.from_now.change(hour: 9),
                                                     ends_at: 3.days.from_now.change(hour: 17)),
                       title: "Week-end 1 — Les bases")
    cat = Recording.compose!(bucket: @activity, creator: @user, parent: @training,
                             recordable: ParticipantCategory.new(label: "Plein", price_cents: 25000, quota: 8),
                             title: "Plein")
    Recording.compose!(bucket: @activity, creator: @user, parent: @training,
                       recordable: TrainingPack.new(name: "Pack duo", price_cents: 45000),
                       title: "Pack duo")
    %w[Léa\ Martin Bob\ Durand].each do |nom|
      first, last = nom.split
      contact = Contact.create!(hub: @hub, kind: "person", first_name: first, last_name: last)
      Recording.compose!(bucket: @activity, creator: @user, parent: @training,
                         recordable: Participant.new(contact: contact, status: "confirmed", source: "manual",
                                                     participant_category: cat.recordable),
                         title: contact.display_name)
    end
  end

  # Refonte, étape 6 — l'onglet « Aperçu » : chaque champ de la fiche se modifie
  # sur place, et l'on revient sur l'Aperçu.
  test "l'Aperçu modifie un champ de la fiche sur place" do
    sign_in_as @user

    visit participant_list_overview_path(@training)
    assert_selector "h1", text: @activity.name
    assert_selector "[data-testid=session-sheet]"
    find("[data-testid=sheet-seats-edit]").click
    find("[data-testid=field-max-participants]").fill_in(with: "20")
    find("[data-testid=sheet-seats-save]").click
    assert_selector "[data-testid=sheet-seats-value]", text: "20"
    assert_current_path participant_list_overview_path(@training)
    assert_equal 20, @activity.reload.max_participants
    screenshot_responsive("formation-apercu")
  end

  test "la page de l'outil Formation porte le vivant, et ses réglages vivent au •••" do
    sign_in_as @user

    visit participant_list_path(@training)
    # Refonte, étape 6 — le h1 de la page Formation est le nom de la session.
    assert_selector "h1", text: @activity.name
    assert_selector "[data-testid=training-header]"
    assert_selector "[data-testid=activity-registration]"
    assert_selector "[data-testid=registration-link]"
    assert_selector "[data-testid=plist-summary]"
    assert_selector "[data-testid=upcoming-emails]"
    assert_no_selector "[data-testid=activity-packs]"
    assert_selector "[data-testid=open-attendance]"
    assert_selector "[data-testid=open-feedbacks]"
    screenshot_responsive("formation-outil")
    capture_390("formation-outil")

    # L'onglet « Réglages » de la session porte les réglages — et rien
    # d'administratif n'est resté sur la page (2026-10-28 : plus de barre, donc
    # plus de •••).
    assert_no_selector "[data-testid=activity-details]"
    assert_no_selector "[data-testid=perma-toolbar]"
    # v2 — l'onglet mène aux Réglages de l'app React ; la page v1 reste servie.
    assert_selector "[data-testid=session-settings-tab][href='/app/academy/sessions/#{@training.id}/reglages']"
    visit edit_project_training_path(@activity)
    assert_selector "[data-testid=activity-classification]"
    assert_selector "[data-testid=activity-details]"
    screenshot_responsive("formation-reglages-parcours")
    capture_390("formation-reglages-parcours")
  end

  # 2026-10-28 — la tuile est devenue un onglet du projet.
  test "l'onglet Formation du projet mène à l'outil" do
    sign_in_as @user

    visit project_path(@activity)
    assert_selector "[data-testid=project-tabs] a", text: I18n.t("ui.tool_participant_list")
    screenshot_responsive("formation-onglet-projet")
  end

  private

  # Capture à 390 px + sonde de débordement horizontal. `scrollWidth > innerWidth`
  # veut dire qu'un élément dépasse la fenêtre : sur un téléphone, c'est une page
  # qui glisse latéralement à chaque geste.
  def capture_390(name)
    page.driver.browser.manage.window.resize_to(*MOBILE_390)
    page.save_screenshot(Rails.root.join("tmp", "screenshots", "#{name}-mobile390.png").to_s)
    debordement = page.evaluate_script("document.documentElement.scrollWidth - window.innerWidth").to_i
    assert_operator debordement, :<=, 1,
      "#{name} déborde de #{debordement} px à 390 de large — le plus large : #{plus_large_element}"
  ensure
    page.driver.browser.manage.window.resize_to(*DESKTOP)
  end

  # NOMME le coupable : « ça déborde de 228 px » ne dit pas quoi corriger. On rend
  # l'élément dont le bord droit dépasse le plus la fenêtre.
  def plus_large_element
    page.evaluate_script(<<~JS)
      (() => {
        const w = window.innerWidth
        let pire = null, max = 0
        document.querySelectorAll("body *").forEach((el) => {
          const r = el.getBoundingClientRect()
          if (r.width === 0 || r.height === 0) return
          const debord = Math.round(r.right - w)
          if (debord > max) { max = debord; pire = el }
        })
        if (!pire) return "aucun"
        const cls = (pire.getAttribute("class") || "").slice(0, 140)
        const tid = pire.getAttribute("data-testid") || ""
        return pire.tagName.toLowerCase() + (tid ? "[" + tid + "]" : "") + " ." + cls + " (+" + max + "px)"
      })()
    JS
  end
end
