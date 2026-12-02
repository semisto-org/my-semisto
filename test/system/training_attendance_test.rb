require "application_system_test_case"

# ISC-841 (epic #1013, phase 2) — LA sous-page « Présences » de l'outil Formation,
# vue de bout en bout. Un membre du projet — SANS grant `academio` — ouvre la page
# de l'outil, franchit la porte « Présences », coche la présence d'un participant à
# une séance et voit la cellule passer à « présent » SANS RECHARGEMENT (Turbo
# Stream). La persistance est prouvée côté modèle (Attendance créé).
# Capture desktop + mobile pour la PR. Design-system loam/prune, cases nettes.
class TrainingAttendanceTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    # AUCUN `InterfaceGrant` : la sous-page s'ouvre par l'appartenance au projet.

    @activity = Project.create!(hub: @hub, name: "Formation taille douce", kind: "academy", creator: @user)
    @activity.project_memberships.create!(user: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    schedule = @activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording

    Recording.compose!(bucket: @activity, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: 3.days.from_now.change(hour: 10), ends_at: 3.days.from_now.change(hour: 12)),
                       title: "Session 1 — Taille")
    Recording.compose!(bucket: @activity, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: 10.days.from_now.change(hour: 14), ends_at: 10.days.from_now.change(hour: 16)),
                       title: "Session 2 — Greffe")
    compose_participant("Alice", "Dupont")
    compose_participant("Bob", "Martin")
  end

  test "a project member marks a participant present on the attendance sub-page" do
    sign_in_as @user

    # Depuis la page de l'outil « Formation », la porte « Présences » mène aux
    # Présences de l'app React (v2) ; la sous-page v1 reste servie.
    visit participant_list_path(@list)
    assert_no_selector "[data-testid=attendance-cell]" # ISC-841 : plus de matrice compacte ici
    assert_selector "[data-testid=open-attendance][href='/app/academy/sessions/#{@list.id}/presences']"
    visit participant_list_attendance_path(@list)

    assert_selector "[data-testid=attendance-heading]", text: I18n.t("training.attendance.title")
    assert_selector "[data-testid=attendance-legend]"
    assert_selector "[data-testid=attendance-participant]", count: 2
    assert_selector "[data-testid=attendance-session-head]", count: 2
    assert_selector "[data-testid=attendance-cell][data-state=unmarked]", count: 4
    screenshot_responsive("formation-presences-vide")

    # Coche la première cellule : Turbo Stream remplace la case → « présent ». On
    # marque la page AVANT le clic : si elle avait rechargé, le marqueur aurait
    # disparu — c'est ce qui prouve « sans rechargement ».
    page.execute_script("document.body.dataset.tnSansRechargement = 'oui'")
    within first("[data-testid=attendance-cell]") do
      find("button").click
    end
    assert_selector "[data-testid=attendance-cell][data-state=present]", minimum: 1
    assert_equal "oui", page.evaluate_script("document.body.dataset.tnSansRechargement"),
                 "la bascule a rechargé la page — la matrice doit basculer en Turbo Stream"
    # Preuve de persistance côté modèle (autorité sur le rendu Turbo).
    assert Attendance.where(present: true).exists?, "une présence a bien été enregistrée"
    screenshot_responsive("formation-presences-cochee")
    capture_390("formation-presences-390")
  end

  private

  # La capture mobile de la PR à 390 px EXACTEMENT, par le helper du socle.
  #
  # #1358 — CE BANC MESURAIT UN DÉBORDEMENT JUSTE APRÈS AVOIR POSÉ LE VIEWPORT,
  # et il le faisait à la main. C'est exactement la bombe de #1347 : Blink pose
  # le viewport de mise en page dès le `setDeviceMetricsOverride` et POSTE le
  # redimensionnement du widget, si bien que `clientWidth` dit déjà 390 quand
  # `scrollWidth` dit encore la largeur du test PRÉCÉDENT. Le `assert_equal`
  # ci-dessous comparait donc, une passe sur trois, une mesure neuve à une
  # mesure périmée — et annonçait un débordement qui n'existait pas.
  #
  # `en_mobile` porte la barrière (attente de l'événement `resize`), pose
  # l'échelle à 1 et rend la fenêtre au bureau en `ensure`. La LARGEUR QU'IL
  # REND est la largeur MESURÉE (`documentElement.clientWidth`), jamais celle
  # demandée : l'oracle du débordement reste une vraie mesure.
  def capture_390(nom)
    en_mobile do |viewport|
      assert_selector "[data-testid=attendance-matrix]"
      # Un débordement HORIZONTAL du document est un défaut mobile : la matrice défile
      # dans son propre cadre, jamais la page.
      assert_equal viewport,
                   page.evaluate_script("document.documentElement.scrollWidth"),
                   "la page déborde horizontalement en 390 px"
      FileUtils.mkdir_p(Rails.root.join("tmp/screenshots"))
      page.save_screenshot(Rails.root.join("tmp/screenshots/#{nom}.png").to_s)
    end
  end

  def compose_participant(first, last)
    contact = Contact.create!(hub: @hub, kind: "person", first_name: first, last_name: last)
    Recording.compose!(bucket: @activity, creator: @user, parent: @list,
                       recordable: Participant.new(contact: contact, status: "registered", source: "manual"),
                       title: contact.display_name)
  end
end
