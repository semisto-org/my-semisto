require "application_system_test_case"

# ISC-839 (epic #1013, phase 1) — preuve visuelle : dans un projet `kind: academy`,
# le dock ne montre plus une PORTE vers Academio (« Gérer dans Academio », ISC-243,
# remplacé) mais la tuile de l'outil « Formation » — avec son aperçu — et cette
# tuile mène à la page de l'outil, dans le projet. Capture desktop + mobile.
class ParticipantsDockTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    # Hub que Tenancy choisit par défaut (robuste quel que soit l'ordre des fixtures).
    @hub = @user.memberships.order(:created_at, :id).first.hub

    @activity = Project.create!(hub: @hub, name: "Formation taille douce", kind: "academy",
                                creator: @user, max_participants: 12)
    @activity.project_memberships.create!(user: @user)
    @training = @activity.participant_list_root(creator: @user)

    contact = Contact.create!(hub: @hub, kind: "person", first_name: "Léa", last_name: "Martin")
    Recording.compose!(bucket: @activity, creator: @user, parent: @training,
                       recordable: Participant.new(contact: contact, status: "confirmed", source: "manual"),
                       title: contact.display_name)
  end

  test "un projet academy a l'onglet Formation, qui mène à l'outil" do
    sign_in_as @user

    visit project_path(@activity, ancienne: 1)
    assert_selector "h1", text: "Formation taille douce"

    # 2026-10-28 — un ONGLET ordinaire : le nom de l'outil, qui mène à l'outil.
    assert_no_selector "[data-testid=participant-list-academio-tile]"
    tuile = find("[data-testid=project-tabs] a", text: I18n.t("ui.tool_participant_list"))
    assert_equal participant_list_path(@training), URI(tuile[:href]).path
    screenshot_responsive("dock-academy-tuile")

    # Suivre le lien de la tuile — navigation par `visit` (Turbo/selenium peu fiable
    # sur un lien dans un wrapper draggable, cf. academio_activities_test).
    visit tuile[:href]
    # Refonte, étape 6 — le h1 de la page Formation est le nom de la session.
    assert_selector "h1", text: @activity.name
    # 2026-10-28 — une session Academy n'a pas de fil vers le projet.
    assert_no_selector "[data-testid=perma-crumbs]"
    screenshot_responsive("dock-academy-outil")
  end
end
