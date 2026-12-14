require "test_helper"

# #1016 (ISC-852 / ISC-853) — les coordonnées du contact, corrigées depuis
# l'inscription, PAR APPARTENANCE AU PROJET et sans grant `contacto`.
#
# Ce que ces tests tiennent : l'endpoint est résolu par le participant VISIBLE
# (jamais un `contact_id` porté par la requête), le doublon d'e-mail est refusé
# AU MODÈLE, et l'édition laisse une trace sur la spine du contact.
class ParticipantContactWebTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    # `two` est membre SIMPLE du hub (pas admin) et ne porte aucun grant : c'est
    # le coordinateur de formation de la règle Michael du 2026-09-01.
    @user = users(:two)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Taille douce", kind: "academy",
                              creator: @user, access: "invite_only")
    @project.project_memberships.create!(user: @user)
    @list = @project.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @contact = @hub.contacts.create!(kind: "person", first_name: "Malo", last_name: "Dupont",
                                     email: "malo@example.com", phone: "0470 11 22 33")
    @registration = register!(@contact)
  end

  test "un membre du projet SANS grant contacto corrige les coordonnées du contact" do
    assert_not @user.granted?("contacto", hub: @hub), "le test perd son sens si l'utilisateur porte le grant"

    patch participant_contact_path(@registration), params: { contact: {
      first_name: "Malaurie", last_name: "Dupond", email: "malaurie@example.com",
      phone: "+32 470 99 88 77", region: "Namur"
    } }
    assert_redirected_to edit_participant_path(@registration)

    @contact.reload
    assert_equal "Malaurie", @contact.first_name
    assert_equal "Dupond", @contact.last_name
    assert_equal "malaurie@example.com", @contact.email
    assert_equal "+32 470 99 88 77", @contact.phone
    assert_equal "Namur", @contact.region
  end

  test "la correction écrit un événement sur la spine du contact" do
    assert_difference -> { Event.where(target: @contact.recording, action: "updated").count } => 1 do
      patch participant_contact_path(@registration), params: { contact: { phone: "0490 00 00 00" } }
    end

    event = Event.where(target: @contact.recording, action: "updated").order(:created_at).last
    assert_equal @user, event.actor
    assert_includes event.details["fields"], "phone"
    assert_equal "academio.registration", event.details["source"]
  end

  test "aucun événement quand rien ne change" do
    assert_no_difference -> { Event.where(target: @contact.recording).count } do
      patch participant_contact_path(@registration), params: { contact: { first_name: @contact.first_name } }
    end
  end

  test "poser l'e-mail d'un AUTRE contact du hub est refusé, avec la fusion proposée" do
    jumelle = @hub.contacts.create!(kind: "person", first_name: "Camille", email: "camille@example.com")

    patch participant_contact_path(@registration), params: { contact: { email: "camille@example.com" } }
    assert_response :unprocessable_content
    assert_select "[data-testid=coordinates-error]"
    assert_match jumelle.display_name, response.body
    # Sans grant contacto : pas de lien mort vers la lentille, mais une phrase qui
    # dit à qui demander la fusion.
    assert_select "[data-testid=coordinates-merge-link]", 0
    assert_match "Demande la fusion des deux fiches", response.body # (apostrophes échappées par ERB)

    assert_equal "malo@example.com", @contact.reload.email
  end

  test "le refus vaut aussi à la casse près" do
    @hub.contacts.create!(kind: "person", first_name: "Camille", email: "camille@example.com")

    patch participant_contact_path(@registration), params: { contact: { email: "Camille@Example.com" } }
    assert_response :unprocessable_content
    assert_equal "malo@example.com", @contact.reload.email
  end

  test "une ORGANISATION portant la même adresse ne bloque pas" do
    # `info@asso.exemple.be` est légitimement l'adresse de l'association ET de la personne
    # qui relève la boîte. Le refus porte sur un contact de MÊME type.
    @hub.contacts.create!(kind: "organisation", organisation_name: "Asso", email: "asso@example.com")

    patch participant_contact_path(@registration), params: { contact: { email: "asso@example.com" } }
    assert_redirected_to edit_participant_path(@registration)
    assert_equal "asso@example.com", @contact.reload.email
  end

  test "un doublon historique reste enregistrable tant qu'on ne touche pas à l'e-mail" do
    # Doublon d'avant l'invariant : posé sans validation, comme en base de prod.
    jumeau = @hub.contacts.new(kind: "person", first_name: "Malo bis", email: "malo@example.com")
    jumeau.save!(validate: false)

    patch participant_contact_path(@registration), params: { contact: { phone: "0499 11 11 11" } }
    assert_redirected_to edit_participant_path(@registration)
    assert_equal "0499 11 11 11", @contact.reload.phone
    assert jumeau.reload.persisted?
  end

  # « Fermer Academy » (décision Michael du 2026-10-05) : une session Academy
  # n'est plus lisible par le reste du hub — exception à #1170. Le non-invité
  # tombe en 404, en lecture comme en écriture.
  test "un non-membre d'un projet invite_only ne corrige pas le contact (404)" do
    sign_in_as users(:one) # admin du hub → on retire le raccourci admin en changeant de projet
    post switch_hub_path(@hub)
    autre_projet = Project.create!(hub: @hub, name: "Formation fermée", kind: "academy",
                                   creator: users(:one), access: "invite_only")
    autre_projet.project_memberships.create!(user: users(:one))
    liste = autre_projet.install_tool!(kind: "participant_list", name: "Participants", creator: users(:one)).root_recording
    contact = @hub.contacts.create!(kind: "person", first_name: "Secret", email: "secret@example.com")
    inscription = Recording.compose!(bucket: autre_projet, creator: users(:one), parent: liste,
                                     recordable: Participant.new(contact: contact, status: "registered", source: "manual"),
                                     title: contact.display_name)

    sign_in_as @user # membre simple du hub, PAS de ce projet
    post switch_hub_path(@hub)
    patch participant_contact_path(inscription), params: { contact: { first_name: "Volé" } }
    assert_response :not_found
    assert_equal "Secret", contact.reload.first_name
  end

  test "une inscription d'un autre hub tombe en 404 même avec un id forgé" do
    autre_hub = hubs(:catalunya)
    Membership.find_or_create_by!(user: @user, hub: autre_hub) { |m| m.role = "member" }
    projet = Project.create!(hub: autre_hub, name: "Formació", kind: "academy", creator: @user, access: "all_access")
    liste = projet.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    contact = autre_hub.contacts.create!(kind: "person", first_name: "Jordi", email: "jordi@example.cat")
    inscription = Recording.compose!(bucket: projet, creator: @user, parent: liste,
                                     recordable: Participant.new(contact: contact, status: "registered", source: "manual"),
                                     title: contact.display_name)

    # Session restée sur le hub Wallonie : l'id d'inscription catalan ne résout pas.
    patch participant_contact_path(inscription), params: { contact: { first_name: "Fuite" } }
    assert_response :not_found
    assert_equal "Jordi", contact.reload.first_name
  end

  test "la fiche porte le bloc Coordonnées, sans lien Contacto quand le grant manque" do
    get edit_participant_path(@registration, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=coordinates-form]"
    assert_select "[data-testid=coord-email]"
    assert_select "[data-testid=coord-phone]"
    assert_select "[data-testid=coord-region]"
    assert_select "[data-testid=open-in-contacto]", 0
  end

  test "le lien « Ouvrir dans Contacto » n'apparaît qu'avec le grant" do
    grant!(@user, "contacto", hub: @hub)
    get edit_participant_path(@registration, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=open-in-contacto][href=?]", contacto_contact_path(@contact)
  end

  test "avec le grant, le refus de doublon propose le lien de fusion" do
    grant!(@user, "contacto", hub: @hub)
    @hub.contacts.create!(kind: "person", first_name: "Camille", email: "camille@example.com")

    patch participant_contact_path(@registration), params: { contact: { email: "camille@example.com" } }
    assert_response :unprocessable_content
    assert_select "[data-testid=coordinates-merge-link]"
  end

  test "la fiche montre les réponses du formulaire public, les opt-ins et la source" do
    @registration.recordable.update!(
      source: "form", membership_opt_in: true, newsletter_opt_in: false,
      terms_accepted_at: Time.zone.parse("2026-08-12 10:00"),
      form_data: { "contact_name" => "Malo Dupont", "phone" => "0470112233",
                   "remarks" => "Allergique aux noix", "terms" => "1", "terms_version" => "2026-07-12" }
    )

    get edit_participant_path(@registration, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=form-answers]"
    assert_match I18n.t("academio.form_answers.sources.form"), response.body
    assert_match "Allergique aux noix", response.body
    assert_match I18n.t("academio.form_data.terms_version"), response.body
    # Les réponses sortent dans l'ORDRE DU FORMULAIRE, pas dans l'ordre du jsonb.
    ordre = response.body.index("Malo Dupont").to_i
    assert ordre < response.body.index("Allergique aux noix").to_i, "le nom saisi précède les remarques"
  end

  # Les coordonnées de la ligne se lisent désormais dans l'app React : la ligne
  # est portée par `GET /api/v1/my/academy/sessions/:id` (api_my_academy_session_test).
  test "la page de la liste v1 mène à l'écran React de la session" do
    get participant_list_path(@list)
    assert_redirected_to "/app/academy/sessions/#{@list.id}"
  end

  private

  def register!(contact)
    Recording.compose!(bucket: @project, creator: @user, parent: @list,
                       recordable: Participant.new(contact: contact, status: "registered", source: "manual"),
                       title: contact.display_name)
  end
end
