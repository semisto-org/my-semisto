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

  test "l'annuaire ne montre que les contacts étiquetés academy, filtrables par étiquette" do
    get academio_contacts_path
    assert_response :success
    assert_select "[data-testid=academio-contact-row]", 2
    assert_select "[data-testid=academio-contact-row]", text: /Paul/, count: 0
    # L'étiquette « academy » n'est pas un filtre : elle est sur toutes les lignes.
    assert_select "[data-testid=academio-contacts-tag] option", text: "academy", count: 0
    assert_select "[data-testid=academio-contacts-tag] option", text: "formateur·rice"

    get academio_contacts_path(tag_id: @lieu.id)
    assert_select "[data-testid=academio-contact-row]", 1
    assert_select "[data-testid=academio-contact-row]", text: /Ferme du Bois/
  end

  test "la recherche lit tous les champs texte, notes comprises, sans accents" do
    get academio_contacts_path(q: "grange chauffee")
    assert_select "[data-testid=academio-contact-row]", 1
    assert_select "[data-testid=academio-contact-row]", text: /Ferme du Bois/

    get academio_contacts_path(q: "formateur")
    assert_select "[data-testid=academio-contact-row]", 1
    assert_select "[data-testid=academio-contact-row]", text: /Anne/
  end

  test "une ligne dit membre ASBL, dernière visite My Semisto et nombre de commentaires" do
    member = Member.for_email!("anne@exemple.be", name: "Anne Taille")
    @hub.member_enrollments.create!(member: member, membership_type: "adherent", joined_on: Date.current)
    member.update_column(:last_seen_at, Time.zone.local(2026, 9, 14, 10))
    @anne.recording.comment!(creator: @user, body: "Disponible en mars", mentioned: [])
    @anne.recording.comment!(creator: @user, body: "Tarif journée 350 €", mentioned: [])

    get academio_contacts_path
    anne = css_select("[data-testid=academio-contact-row]").find { |row| row.text.include?("Anne") }
    assert_includes anne.at_css("[data-testid=contact-asbl]").text, "Membre"
    assert_includes anne.at_css("[data-testid=contact-my-semisto]").text, "14 sept. 2026"
    assert_equal "2", anne.at_css("[data-testid=contact-comments]").text.strip

    ferme = css_select("[data-testid=academio-contact-row]").find { |row| row.text.include?("Ferme") }
    assert_includes ferme.at_css("[data-testid=contact-asbl]").text, "Non"
    assert_includes ferme.at_css("[data-testid=contact-my-semisto]").text, "Jamais"
    assert_equal "0", ferme.at_css("[data-testid=contact-comments]").text.strip
  end

  test "un contact créé depuis Academy reçoit l'étiquette academy d'office" do
    get new_academio_contact_path
    assert_response :success
    assert_select "input#contact_tag_list[value=?]", "academy"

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
    assert_response :success
    assert_select "a[href=?]", edit_academio_contact_path(@anne)
    assert_select "form[action=?]", academio_contact_path(@anne), count: 0

    assert_difference -> { @anne.recording.comments.count }, 1 do
      post comment_academio_contact_path(@anne), params: { comment: { body: "Rappeler en janvier" } }
    end
    assert_redirected_to academio_contact_path(@anne)

    # Un contact hors annuaire et hors participants ne s'ouvre pas depuis Academy.
    get academio_contact_path(@hors)
    assert_response :not_found
  end

  test "les participants : une ligne par personne, filtrables par type d'activité et par session" do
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
    assert_response :success
    assert_select "[data-testid=academio-participant-row]", 2
    paul = css_select("[data-testid=academio-participant-row]").find { |row| row.text.include?("Paul") }
    assert_includes paul.at_css("[data-testid=participant-activities]").text, "Taille douce"
    assert_includes paul.at_css("[data-testid=participant-activities]").text, "Balade au jardin"

    get academio_participants_path(type_id: stage.id)
    assert_select "[data-testid=academio-participant-row]", 1
    assert_select "[data-testid=academio-participant-row]", text: /Paul/

    # 2026-10-28 (Michael) — et par session.
    assert_select "[data-testid=academio-participants-session] option[value=?]", balade.id.to_s
    get academio_participants_path(session_id: balade.id)
    assert_select "[data-testid=academio-participant-row]", 2
    get academio_participants_path(session_id: taille.id)
    assert_select "[data-testid=academio-participant-row]", 1
    assert_select "[data-testid=academio-participant-row]", text: /Paul/

    # Un participant s'ouvre depuis Academy, même sans l'étiquette.
    get academio_contact_path(@hors)
    assert_response :success
  end

  # 2026-10-08 (Michael) — avant de créer quelqu'un, vérifier qu'il n'est pas
  # déjà dans le CRM sans l'étiquette.
  test "la recherche continue dans tous les contacts du hub, et range un contact trouvé dans l'annuaire" do
    get academio_contacts_path(q: "paul ailleurs")
    assert_select "[data-testid=academio-contact-row]", 0
    assert_select "[data-testid=academio-elsewhere-row]", 1
    assert_select "[data-testid=academio-elsewhere-row]", text: /Paul Ailleurs/i
    # Les contacts déjà dans l'annuaire n'y sont pas répétés.
    get academio_contacts_path(q: "anne")
    assert_select "[data-testid=academio-contact-row]", 1
    assert_select "[data-testid=academio-elsewhere-row]", 0
    assert_select "[data-testid=academio-elsewhere-none]"

    post add_to_academy_academio_contact_path(@hors)
    assert_redirected_to academio_contact_path(@hors)
    assert_includes @hors.reload.tags.map(&:name), "academy"
    get academio_contacts_path(q: "paul")
    assert_select "[data-testid=academio-contact-row]", text: /Paul/
    assert_select "[data-testid=academio-elsewhere-row]", 0
  end

  test "on retrouve un contact par son téléphone, quelle que soit la saisie, ou par son e-mail" do
    @hors.update!(phone: "0475/12.34.56", email: "paul@ailleurs.exemple.be")
    [ "+32 475 12 34 56", "0475 123 456", "12 34 56", "paul@ailleurs" ].each do |frappe|
      get academio_contacts_path(q: frappe)
      assert_select "[data-testid=academio-elsewhere-row]", { text: /Paul/ }, "« #{frappe} » devrait trouver Paul"
    end
  end

  test "la recherche ne sort pas du hub" do
    autre_hub = Hub.where.not(id: @hub.id).first
    autre_hub.contacts.create!(kind: "person", first_name: "Paul", last_name: "Lointain")
    get academio_contacts_path(q: "paul")
    assert_select "[data-testid=academio-elsewhere-row]", text: /Lointain/, count: 0
  end

  test "rien trouvé : créer le contact, pré-rempli avec ce qu'on a tapé" do
    get academio_contacts_path(q: "Zoé Nouvelle")
    assert_select "[data-testid=academio-elsewhere-none]"
    assert_select "a[data-testid=academio-create-from-search][href=?]", new_academio_contact_path(q: "Zoé Nouvelle")

    get new_academio_contact_path(q: "Zoé Nouvelle")
    assert_select "input[name='contact[first_name]'][value=?]", "Zoé"
    assert_select "input[name='contact[last_name]'][value=?]", "Nouvelle"
    get new_academio_contact_path(q: "zoe@exemple.be")
    assert_select "input[name='contact[email]'][value=?]", "zoe@exemple.be"
    get new_academio_contact_path(q: "0475 99 88 77")
    assert_select "input[name='contact[phone]'][value=?]", "0475 99 88 77"
  end

  test "l'onglet Annuaire est dans la navigation d'Academy, et ouvre les participant·es" do
    get academio_activities_path
    assert_select "[data-testid=academio-tab-contacts][href=?]", academio_participants_path, text: /Annuaire/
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
