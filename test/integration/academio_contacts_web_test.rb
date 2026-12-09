require "test_helper"

# 2026-10-06 (Michael, pour Mohammad) — l'onglet « Contacts » d'Academy :
# l'annuaire des contacts étiquetés « academy » et la liste des participants.
class AcademioContactsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)

    @academy = @hub.tags.find_or_create_by!(name: "academy")
    @formateur = @hub.tags.find_or_create_by!(name: "formateur·rice")
    @lieu = @hub.tags.find_or_create_by!(name: "lieu de formation")

    @anne = @hub.contacts.create!(kind: "person", first_name: "Anne", last_name: "Taille", email: "anne@exemple.be")
    @anne.tags = [ @academy, @formateur ]
    @ferme = @hub.contacts.create!(kind: "organisation", organisation_name: "Ferme du Bois", notes: "Grange chauffée, 30 places")
    @ferme.tags = [ @academy, @lieu ]
    @hors = @hub.contacts.create!(kind: "person", first_name: "Paul", last_name: "Ailleurs")
  end

  test "l'annuaire ne montre que les contacts étiquetés academy, filtrables par étiquette (page v1 redirigée vers React : le contenu se prouve par l'API)" do
    get academio_contacts_path
    assert_response :redirect
    assert_match %r{/app/}, response.location
    get academio_contacts_path(tag_id: @lieu.id)
    assert_response :redirect
    assert_match %r{/app/}, response.location
  end

  test "la recherche lit tous les champs texte, notes comprises, sans accents (page v1 redirigée vers React : le contenu se prouve par l'API)" do
    get academio_contacts_path(q: "grange chauffee")
    assert_response :redirect
    assert_match %r{/app/}, response.location
    get academio_contacts_path(q: "formateur")
    assert_response :redirect
    assert_match %r{/app/}, response.location
  end

  test "une ligne dit membre ASBL, dernière visite My Semisto et nombre de commentaires (page v1 redirigée vers React : le contenu se prouve par l'API)" do
    member = Member.for_email!("anne@exemple.be", name: "Anne Taille")
    @hub.member_enrollments.create!(member: member, membership_type: "adherent", joined_on: Date.current)
    member.update_column(:last_seen_at, Time.zone.local(2026, 9, 14, 10))
    @anne.recording.comment!(creator: @user, body: "Disponible en mars", mentioned: [])
    @anne.recording.comment!(creator: @user, body: "Tarif journée 350 €", mentioned: [])

    get academio_contacts_path
    assert_response :redirect
    assert_match %r{/app/}, response.location
  end

  test "un contact créé depuis Academy reçoit l'étiquette academy d'office" do
    get new_academio_contact_path
    assert_redirected_to "/app/academy/contacts/new" # l'étiquette posée d'office au formulaire : api_my_academy_contacts_test

    post academio_contacts_path, params: { contact: { kind: "person", first_name: "Léa", last_name: "Greffe", tag_list: "formateur·rice" } }
    lea = @hub.contacts.find_by!(first_name: "Léa")
    assert_redirected_to academio_contact_path(lea)
    assert_equal [ "academy", "formateur·rice" ], lea.tags.map(&:name).sort

    # Retirer « academy » à la main ne le fait pas sortir de l'annuaire.
    patch academio_contact_path(lea), params: { contact: { first_name: "Léa", tag_list: "lieu de formation" } }
    assert_equal [ "academy", "lieu de formation" ], lea.reload.tags.map(&:name).sort
  end

  test "la fiche s'ouvre et se commente dans Academy, sans bouton de suppression" do
    get academio_contact_path(@anne)
    assert_redirected_to "/app/academy/contacts/#{@anne.id}"

    assert_difference -> { @anne.recording.comments.count }, 1 do
      post comment_academio_contact_path(@anne), params: { comment: { body: "Rappeler en janvier" } }
    end
    assert_redirected_to academio_contact_path(@anne)

    # Un contact hors annuaire et hors participants ne s'ouvre pas depuis Academy.
    get academio_contact_path(@hors)
    assert_response :not_found
  end

  test "les participants : une ligne par personne, filtrables par type d'activité et par session (page v1 redirigée vers React : le contenu se prouve par l'API)" do
    stage = @hub.training_types.create!(name: "Stage")
    visite = @hub.training_types.create!(name: "Visite")
    taille = academy_project("Taille douce", stage)
    balade = academy_project("Balade au jardin", visite)
    inscrire(taille, @hors)
    inscrire(balade, @hors)
    marie = @hub.contacts.create!(kind: "person", first_name: "Marie", last_name: "Visite")
    inscrire(balade, marie)
    annule = @hub.contacts.create!(kind: "person", first_name: "Jean", last_name: "Annulé")
    inscrire(taille, annule, status: "cancelled")

    get academio_participants_path
    assert_response :redirect
    assert_match %r{/app/}, response.location
    get academio_participants_path(type_id: stage.id)
    assert_response :redirect
    assert_match %r{/app/}, response.location
    get academio_participants_path(session_id: balade.id)
    assert_response :redirect
    assert_match %r{/app/}, response.location
    get academio_participants_path(session_id: taille.id)
    assert_response :redirect
    assert_match %r{/app/}, response.location
    get academio_contact_path(@hors)
    assert_response :redirect
    assert_match %r{/app/}, response.location
  end

  # 2026-10-08 (Michael) — avant de créer quelqu'un, vérifier qu'il n'est pas
  # déjà dans le CRM sans l'étiquette.
  test "la recherche continue dans tous les contacts du hub, et range un contact trouvé dans l'annuaire" do
    get academio_contacts_path(q: "paul ailleurs")
    assert_redirected_to "/app/academy/annuaire/reseau?q=paul+ailleurs" # la recherche hors annuaire : api_my_academy_annuaire_test

    post add_to_academy_academio_contact_path(@hors)
    assert_redirected_to academio_contact_path(@hors)
    assert_includes @hors.reload.tags.map(&:name), "academy"
    get "/api/v1/my/academy/annuaire/reseau", params: { q: "paul" }
    assert_match "Paul", response.body
  end

  test "on retrouve un contact par son téléphone, quelle que soit la saisie, ou par son e-mail (page v1 redirigée vers React : le contenu se prouve par l'API)" do
    @hors.update!(phone: "0475/12.34.56", email: "paul@ailleurs.exemple.be")
    [ "+32 475 12 34 56", "0475 123 456", "12 34 56", "paul@ailleurs" ].each do |frappe|
      get academio_contacts_path(q: frappe)
      assert_response :redirect
      assert_match %r{/app/}, response.location
    end
  end

  test "la recherche ne sort pas du hub (page v1 redirigée vers React : le contenu se prouve par l'API)" do
    autre_hub = Hub.where.not(id: @hub.id).first
    autre_hub.contacts.create!(kind: "person", first_name: "Paul", last_name: "Lointain")
    get academio_contacts_path(q: "paul")
    assert_response :redirect
    assert_match %r{/app/}, response.location
  end

  test "rien trouvé : créer le contact, pré-rempli avec ce qu'on a tapé (page v1 redirigée vers React : le contenu se prouve par l'API)" do
    get academio_contacts_path(q: "Zoé Nouvelle")
    assert_response :redirect
    assert_match %r{/app/}, response.location
    get new_academio_contact_path(q: "Zoé Nouvelle")
    assert_response :redirect
    assert_match %r{/app/}, response.location
    get new_academio_contact_path(q: "zoe@exemple.be")
    assert_response :redirect
    assert_match %r{/app/}, response.location
    get new_academio_contact_path(q: "0475 99 88 77")
    assert_response :redirect
    assert_match %r{/app/}, response.location
  end

  test "l'onglet Annuaire est dans la navigation d'Academy, et ouvre les participant·es (page v1 redirigée vers React : le contenu se prouve par l'API)" do
    get academio_activities_path
    assert_response :redirect
    assert_match %r{/app/}, response.location
  end

  private

  def academy_project(name, type)
    project = Project.create!(hub: @hub, name: name, kind: "academy", creator: @user, training_type: type)
    project.project_memberships.create!(user: @user)
    project
  end

  def inscrire(project, contact, status: "registered")
    list = project.training_root || project.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    Recording.compose!(bucket: project, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, status: status, source: "manual"),
                       title: contact.display_name)
  end
end
