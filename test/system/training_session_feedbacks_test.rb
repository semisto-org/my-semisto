require "application_system_test_case"

# ISC-842 (epic #1013, phase 2) — la sous-page « Retours de séance » de l'outil
# Formation, vue de bout en bout. Un membre du projet — SANS grant `academio` —
# ouvre la page de l'outil, franchit la porte « Retours », saisit une note + un
# commentaire pour une séance et voit le retour apparaître groupé sous sa séance.
# La persistance est prouvée côté modèle (SessionFeedback créé). Capture desktop +
# mobile pour la PR. Design loam/prune.
class TrainingSessionFeedbacksTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    # AUCUN `InterfaceGrant` : la sous-page s'ouvre par l'appartenance au projet.

    @activity = Project.create!(hub: @hub, name: "Formation taille douce", kind: "academy", creator: @user)
    @activity.project_memberships.create!(user: @user)
    schedule = @activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    # ISC-837 — la porte vers les retours vit sur la page de l'outil « Formation ».
    @training = @activity.participant_list_root(creator: @user)

    Recording.compose!(bucket: @activity, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: 3.days.from_now.change(hour: 10), ends_at: 3.days.from_now.change(hour: 12)),
                       title: "Session 1 — Taille")
    Recording.compose!(bucket: @activity, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: 10.days.from_now.change(hour: 14), ends_at: 10.days.from_now.change(hour: 16)),
                       title: "Session 2 — Greffe")
  end

  test "a project member records a session feedback and sees it grouped under the session" do
    sign_in_as @user

    # Depuis la page de l'outil « Formation » → la porte « Retours » se CLIQUE.
    visit participant_list_path(@training)
    find("[data-testid=open-feedbacks]").click

    assert_selector "[data-testid=feedbacks-heading]", text: I18n.t("training.feedbacks.title")
    assert_selector "[data-testid=feedback-session-group]", count: 2
    screenshot_responsive("formation-retours-vide")

    # Saisit un retour : note 5/5 + commentaire + recommandation.
    select "5 / 5", from: "session_feedback[rating]"
    fill_in "session_feedback[comment]", with: "Séance très concrète, on a beaucoup pratiqué."
    check "session_feedback[would_recommend]"
    # Activation du bouton d'envoi via un vrai clic DOM : le headless-chrome de
    # Selenium n'active pas de façon fiable un <input type=submit> via Capybara#click
    # sur cette grille — le clic DOM déclenche l'événement submit réel (Turbo).
    submit_feedback

    assert_selector "[data-testid=feedback-row]", minimum: 1
    assert_text "Séance très concrète, on a beaucoup pratiqué."
    # Preuve de persistance côté modèle (autorité sur le rendu).
    assert SessionFeedback.where(rating: 5, would_recommend: true).exists?, "un retour a bien été enregistré"
    screenshot_responsive("formation-retours-saisi")
  end

  private

  def submit_feedback
    page.execute_script("document.querySelector('[data-testid=create-feedback]').click()")
  end
end
