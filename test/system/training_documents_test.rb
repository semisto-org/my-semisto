require "application_system_test_case"

# ISC-850/851 (#1015) — LA SOUS-PAGE « DOCUMENTS » DE L'OUTIL FORMATION, dans un
# vrai navigateur : le geste complet, depuis la page de l'outil.
#
# Ce que le banc d'intégration ne peut pas prouver et qui se joue ici : la porte
# de l'outil mène bien à la sous-page, le panneau de dépôt s'ouvre (Stimulus
# `disclosure`), un fichier réel part par le formulaire multipart, la ligne
# apparaît, le renommage se fait en place, et le retrait passe par une
# confirmation qui NOMME le document. Plus la tenue à 390 px, où toute cette
# rangée d'actions pourrait déborder.
class TrainingDocumentsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    # Aucun grant `academio` : l'écran est gouverné par l'appartenance au projet.
    @activity = Project.create!(hub: @hub, name: "Taille douce des fruitiers", kind: "academy",
                               creator: @user, academy_status: "confirmed")
    @activity.project_memberships.create!(user: @user)
    @list = @activity.participant_list_root(creator: @user)

    schedule = @activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    @session = Recording.compose!(bucket: @activity, creator: @user, parent: schedule,
                                  recordable: ScheduleEntry.new(starts_at: Date.new(2026, 10, 3).in_time_zone.change(hour: 10),
                                                                ends_at: Date.new(2026, 10, 3).in_time_zone.change(hour: 17)),
                                  title: "Week-end 1")
  end

  def capture(name)
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)
    page.save_screenshot(dir.join("#{name}.png").to_s)
  end

  def add_document(name:, uploaded_by:, schedule_entry: nil)
    doc = TrainingDocument.new(name: name, uploaded_by: uploaded_by, uploaded_at: Time.current,
                               schedule_entry: schedule_entry)
    doc.file.attach(io: File.open(file_fixture("sample.txt")), filename: "sample.txt", content_type: "text/plain")
    Recording.compose!(bucket: @activity, creator: @user, recordable: doc, title: name)
  end

  test "on dépose un document depuis l'outil, on le renomme, on le retire — et la confirmation le nomme" do
    sign_in_as @user

    # LA PORTE : depuis la page de l'outil, avec son compte à zéro.
    visit participant_list_path(@list)
    assert_selector "[data-testid=documents-door-count]", text: "0"
    # La rangée de portes vit sous les séances : sans ce défilement, la capture
    # photographie le haut de la page et ne montre pas ce qu'elle prétend montrer.
    page.execute_script("document.querySelector('[data-testid=training-doors]').scrollIntoView({ block: 'center' })")
    capture("formation-documents-porte-desktop")
    js_click "[data-testid=open-documents]"
    assert_current_path participant_list_documents_path(@list)
    assert_selector "[data-testid=empty-state]"

    # LE DÉPÔT : le panneau s'ouvre, un vrai fichier part, la ligne apparaît.
    js_click "[data-testid=new-document]"
    assert_selector "[data-testid=document-upload] input[type=file]", visible: :all
    capture("formation-documents-depot-desktop")
    attach_file "document-files", file_fixture("sample.txt").to_s, make_visible: true
    fill_in "document-name", with: "Programme du week-end"
    find("#document-session").find("option", text: /Week-end 1/).select_option
    js_click "[data-testid=document-submit]"

    assert_selector "[data-testid=documents-session] [data-testid=document-name]", text: "Programme du week-end"
    assert_selector "[data-testid=document-origin]", text: "Équipe"
    assert_selector "[data-testid=documents-count]", text: /1 document/i
    capture("formation-documents-liste-desktop")

    # LE RENOMMAGE, en place.
    js_click "[data-testid=document-rename]"
    fill_in "training_document[name]", with: "Programme détaillé"
    js_click "[data-testid=document-rename-submit]"
    assert_selector "[data-testid=document-name]", text: "Programme détaillé"

    # LE RETRAIT : la confirmation NOMME ce qui part, et le document tombe dans
    # la corbeille de la spine — il n'est pas détruit.
    accept_confirm(/Programme détaillé/) { find("[data-testid=document-remove]").click }
    assert_selector "[data-testid=empty-state]"
    assert_equal "trashed", Recording.find_by(recordable_type: "TrainingDocument").status

    visit participant_list_path(@list)
    assert_selector "[data-testid=documents-door-count]", text: "0"
  end

  test "aucun débordement horizontal à 390 px, groupes et dépôt compris" do
    add_document(name: "Plan d'accès aux 4 Sources en voiture et en train", uploaded_by: "trainer")
    add_document(name: "Support de la première séance", uploaded_by: "team", schedule_entry: @session.recordable)

    sign_in_as @user
    visit participant_list_documents_path(@list)
    assert_selector "[data-testid=documents-general]"
    assert_selector "[data-testid=documents-session]"

    en_mobile do |largeur|
      assert_equal 390, largeur, "l'émulation CDP a bien pris (resize_window, lui, ment)"
      assert_not page.evaluate_script("document.documentElement.scrollWidth > window.innerWidth + 1"),
                 "la liste déborde horizontalement à 390 px"
      capture("formation-documents-liste-390")

      # Le panneau de dépôt aussi : c'est lui qui porte les champs les plus larges.
      js_click "[data-testid=new-document]"
      assert_selector "[data-testid=document-upload] input[type=file]", visible: :all
      assert_not page.evaluate_script("document.documentElement.scrollWidth > window.innerWidth + 1"),
                 "le panneau de dépôt déborde horizontalement à 390 px"
      capture("formation-documents-depot-390")
    end
  end
end
