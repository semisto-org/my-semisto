require "test_helper"

# ISC-839 (epic #1013, phase 1) — LA TUILE « FORMATION » EST UNE VRAIE TUILE
# D'OUTIL. Elle était une PORTE : « Gérer dans Academio », un sous-titre, aucun
# chiffre, et un clic qui SORTAIT du projet vers un autre shell (ISC-243, remplacé).
# Désormais elle porte le nom de l'outil, mène à sa page dans le projet, et son
# aperçu répond aux trois questions du matin : combien d'inscrit·e·s sur combien
# de places, quelle est la prochaine séance, combien de personnes doivent encore
# de l'argent.
class ParticipantsDockAcademioTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "dock d'un projet academy : la tuile Formation mène à l'outil, dans le projet" do
    project = Project.create!(hub: @hub, name: "Formation taille douce", kind: "academy",
                              creator: @user, max_participants: 12)
    project.project_memberships.create!(user: @user)
    list = project.participant_list_root(creator: @user)
    register(project, list, "Léa", "Martin")
    class_session = schedule_class_session(project, "Week-end 1", 4.days.from_now)

    get project_path(project, ancienne: 1)
    assert_response :success

    # L'onglet mène à la page de l'outil — plus aucune porte vers Academio.
    assert_select "a[href=?]", participant_list_path(list)
    assert_select "a[data-testid=participant-list-academio-tile]", false,
                  "la tuile-porte vers Academio ne doit plus exister"
    assert_no_match(/Gérer dans Academio/, response.body)
    # Le nom par défaut de l'outil, c'est « Formation ».
    assert_select "a[href=?]", participant_list_path(list), text: I18n.t("ui.tool_participant_list")

    # 2026-10-28 — la tuile et son aperçu sont devenus un ONGLET du projet.
    assert class_session
  end

  test "dock d'un projet non-academy : l'outil Participants reste affiché inline" do
    project = Project.create!(hub: @hub, name: "Cercle jardinage", kind: "circle", creator: @user)
    project.project_memberships.create!(user: @user)
    list = project.install_tool!(kind: "participant_list", creator: @user).root_recording

    get project_path(project, ancienne: 1)
    assert_response :success

    assert_select "a[href=?]", participant_list_path(list)
    assert_select "a[data-testid=participant-list-academio-tile]", false
  end

  private

  # Une inscription à 250 €, dont rien n'est encaissé → un impayé, celui que
  # l'aperçu doit annoncer.
  def register(project, list, first, last)
    cat = Recording.compose!(bucket: project, creator: @user, parent: list,
                             recordable: ParticipantCategory.new(label: "Plein", price_cents: 25000, quota: 8),
                             title: "Plein")
    contact = Contact.create!(hub: @hub, kind: "person", first_name: first, last_name: last)
    Recording.compose!(bucket: project, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, status: "confirmed", source: "manual",
                                                   participant_category: cat.recordable),
                       title: contact.display_name)
  end

  def schedule_class_session(project, title, at)
    schedule = project.install_tool!(kind: "schedule", creator: @user).root_recording
    Recording.compose!(bucket: project, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: at.change(hour: 9), ends_at: at.change(hour: 17)),
                       title: title)
  end
end
