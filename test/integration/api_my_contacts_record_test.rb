require "test_helper"

# v2 (C2) : la fiche d'un contact dans la lentille Contacts (`/api/v1/my/contacts/:id`),
# son formulaire, créer, modifier, supprimer et commenter. Jumeau de
# `Contacto::ContactsController` (show, new, edit, create, update, destroy,
# comment) : la même garde (le grant `contacto` dans le hub courant), la même
# liste blanche, et rien d'un autre hub.
class ApiMyContactsRecordTest < ActionDispatch::IntegrationTest
  SAME_ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    InterfaceGrant.find_or_create_by!(user: @me, hub: @hub, interface: "contacto") { |g| g.granted_by = @me }
    sign_in_as @me
    post switch_hub_path(@hub)
    @lea = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Exemple", email: "lea@exemple.org", phone: "0470 00 00 00",
                                 region: "Namur", street: "Rue des Tilleuls 1", notes: "<div>Préfère le <strong>matin</strong></div>")
    @elsewhere = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Bruno", last_name: "Ailleurs", email: "bruno@exemple.org")
  end

  def record_sheet(contact)
    get "/api/v1/my/contacts/#{contact.id}"
    assert_response :success
    JSON.parse(response.body).fetch("contacts_record")
  end

  test "sans le grant contacto : 403 partout" do
    InterfaceGrant.where(user: @me, hub: @hub, interface: "contacto").destroy_all
    get "/api/v1/my/contacts/#{@lea.id}"
    assert_response :forbidden
    get "/api/v1/my/contacts/new"
    assert_response :forbidden
    post "/api/v1/my/contacts", params: { contact: { first_name: "Zoé" } }, as: :json, headers: SAME_ORIGIN
    assert_response :forbidden
    delete "/api/v1/my/contacts/#{@lea.id}", headers: SAME_ORIGIN
    assert_response :forbidden
    assert Contact.exists?(@lea.id)
  end

  test "un contact d'un autre hub est un 404, en lecture comme en écriture" do
    get "/api/v1/my/contacts/#{@elsewhere.id}"
    assert_response :not_found
    get "/api/v1/my/contacts/#{@elsewhere.id}/edit"
    assert_response :not_found
    patch "/api/v1/my/contacts/#{@elsewhere.id}", params: { contact: { first_name: "Pirate" } }, as: :json, headers: SAME_ORIGIN
    assert_response :not_found
    delete "/api/v1/my/contacts/#{@elsewhere.id}", headers: SAME_ORIGIN
    assert_response :not_found
    post "/api/v1/my/contacts/#{@elsewhere.id}/comments", params: { body: "<div>x</div>" }, as: :json, headers: SAME_ORIGIN
    assert_response :not_found
    assert_equal "Bruno", @elsewhere.reload.first_name
  end

  test "la fiche : les champs de la v1, les liens, sans l'adresse de facturation" do
    @lea.tags = [ @hub.tags.find_or_create_by!(name: "Botanique") ]
    org = @hub.contacts.create!(kind: "organisation", organisation_name: "Ferme Exemple")
    @lea.linked_organisations = [ org ]

    f = record_sheet(@lea)
    c = f["contact"]
    assert_equal "Léa EXEMPLE", c["name"]
    assert_equal "lea@exemple.org", c["email"]
    assert_equal "0470 00 00 00", c["phone"]
    assert_equal "Namur", c["region"]
    assert_equal [ "Botanique" ], c["labels"]
    assert_equal [ { "id" => org.id, "name" => "Ferme Exemple", "url" => "/app/contacts/#{org.id}", "logo_url" => nil } ], c["linked"]["contacts"]
    assert_includes c["notes_html"], "<strong>matin</strong>"
    assert_not_includes response.body, "Tilleuls"
    assert_equal "/app/contacts/#{@lea.id}/edit", f["links"]["edit"]
    assert f["access_tab"], "users(:one) est admin du hub : l'onglet Accès est le sien"
    assert_nil f["academy"]

    o = record_sheet(org)
    assert_equal [ "Léa EXEMPLE" ], o["contact"]["linked"]["contacts"].map { |l| l["name"] }
    assert_equal false, o["access_tab"], "jamais pour une organisation"
  end

  test "la fiche : un LinkedIn javascript: déjà en base n'est jamais servi comme lien, un https l'est" do
    @lea.update_columns(linkedin_url: "javascript:alert(document.cookie)")
    assert_nil record_sheet(@lea).dig("contact", "linkedin")
    assert_not_includes response.body, "\"linkedin\":\"javascript"

    @lea.update_columns(linkedin_url: "https://www.linkedin.com/in/lea")
    assert_equal "https://www.linkedin.com/in/lea", record_sheet(@lea).dig("contact", "linkedin")
  end

  test "l'historique Academy n'apparaît qu'à qui a aussi la lentille Academy" do
    project = Project.create!(hub: @hub, name: "Concevoir sa forêt comestible", kind: "academy", creator: @me,
                             starts_on: 20.days.from_now.to_date, ends_on: 20.days.from_now.to_date, access: "invite_only")
    project.project_memberships.create!(user: @me)
    project.participant_list_root(creator: @me)
    Recording.compose!(bucket: project, creator: @me, parent: project.training_root,
                       recordable: Participant.new(contact: @lea, status: "registered", source: "manual"), title: @lea.display_name)

    assert_nil record_sheet(@lea)["academy"]
    InterfaceGrant.create!(user: @me, hub: @hub, interface: "academio", granted_by: @me)
    academy = record_sheet(@lea)["academy"]
    assert_equal [ "Concevoir sa forêt comestible" ], academy["followed"].map { |s| s.dig("session", "name") }
  end

  test "créer : la liste blanche, les étiquettes alignées sur la casse du hub, les notes" do
    @hub.tags.find_or_create_by!(name: "Bénévole")
    get "/api/v1/my/contacts/new", params: { kind: "organisation" }
    assert_response :success
    assert_equal "organisation", JSON.parse(response.body).dig("contacts_form", "field_values", "kind")

    assert_difference -> { @hub.contacts.count }, 1 do
      post "/api/v1/my/contacts", params: { contact: { kind: "person", first_name: "Zoé", last_name: "Exemple", email: "zoe@exemple.org",
                                                       tag_list: "bénévole, Nouveau", notes: "<div>Rencontrée au marché</div>", hub_id: hubs(:catalunya).id } },
                                  as: :json, headers: SAME_ORIGIN
    end
    assert_response :created
    body = JSON.parse(response.body)
    zoe = @hub.contacts.find(body.dig("contact", "id"))
    assert_equal "/app/contacts/#{zoe.id}", body.dig("contact", "url")
    assert_equal %w[Bénévole Nouveau], zoe.tags.map(&:name).sort
    assert_equal 1, @hub.tags.where("LOWER(name) = ?", "bénévole").count
    assert_includes zoe.notes.to_s, "Rencontrée au marché"
  end

  test "créer : un refus nomme ses champs" do
    post "/api/v1/my/contacts", params: { contact: { kind: "person", first_name: "Léa", email: "LEA@exemple.org" } },
                                as: :json, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert JSON.parse(response.body).dig("error", "fields", "email").present?
  end

  test "modifier : le formulaire pré-rempli, puis les organisations liées et créées à la volée" do
    org = @hub.contacts.create!(kind: "organisation", organisation_name: "Ferme Exemple")
    get "/api/v1/my/contacts/#{@lea.id}/edit"
    assert_response :success
    f = JSON.parse(response.body).fetch("contacts_form")
    assert_equal @lea.id, f["contact_id"]
    assert_equal "Rue des Tilleuls 1", f.dig("field_values", "street")
    assert_includes f["organisations"].map { |o| o["name"] }, "Ferme Exemple"
    assert_equal "/contacto/contacts/#{@lea.id}/edit", f["edition_v1"]

    patch "/api/v1/my/contacts/#{@lea.id}", params: { contact: { region: "Liège", organisation_ids: [ org.id ], new_organisation_names: "Coopérative Exemple" } },
                                            as: :json, headers: SAME_ORIGIN
    assert_response :success
    assert_equal "Liège", @lea.reload.region
    assert_equal [ "Coopérative Exemple", "Ferme Exemple" ], @lea.linked_organisations.map(&:display_name).sort
  end

  # Relecture de parité de #109 : l'écran n'envoie pas les champs de l'autre
  # type de contact, et une modification garde ce qui est en base, comme en v1.
  test "modifier : un champ de l'autre type, absent du corps, reste en base" do
    @lea.update_columns(organisation_name: "Ancienne Raison Sociale")
    patch "/api/v1/my/contacts/#{@lea.id}", params: { contact: { kind: "person", first_name: "Léa", last_name: "Exemple", region: "Liège" } },
                                            as: :json, headers: SAME_ORIGIN
    assert_response :success
    assert_equal "Liège", @lea.reload.region
    assert_equal "Ancienne Raison Sociale", @lea.organisation_name

    org = @hub.contacts.create!(kind: "organisation", organisation_name: "Ferme Exemple")
    org.update_columns(first_name: "Paul", region: "Namur", linkedin_url: "https://www.linkedin.com/company/exemple")
    patch "/api/v1/my/contacts/#{org.id}", params: { contact: { kind: "organisation", organisation_name: "Ferme Exemple SRL" } },
                                           as: :json, headers: SAME_ORIGIN
    assert_response :success
    org.reload
    assert_equal "Ferme Exemple SRL", org.organisation_name
    assert_equal [ "Paul", "Namur", "https://www.linkedin.com/company/exemple" ], [ org.first_name, org.region, org.linkedin_url ]
  end

  test "supprimer : la fiche disparaît, comme en v1" do
    delete "/api/v1/my/contacts/#{@lea.id}", headers: SAME_ORIGIN
    assert_response :success
    assert_not Contact.exists?(@lea.id)
  end

  test "commenter : le fil de la fiche, un corps vide refusé" do
    post "/api/v1/my/contacts/#{@lea.id}/comments", params: { body: "<div> </div>" }, as: :json, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    post "/api/v1/my/contacts/#{@lea.id}/comments", params: { body: "<div>Rappeler en janvier</div>" }, as: :json, headers: SAME_ORIGIN
    assert_response :created
    f = record_sheet(@lea)
    assert f["commentable"]
    assert_includes f["comments"].last["body_html"], "Rappeler en janvier"
  end
  # Epic #355 (P4) : l'opt-out d'adhésion (inscription Academy) est visible et daté.
  test "la fiche dit le déclin d'adhésion, sauf encodage admin, opt-in plus récent ou adhésion entre-temps" do
    declined = @hub.contacts.create!(kind: "person", first_name: "Non", last_name: "Merci", email: "nonmerci@exemple.org")
    Participant.create!(contact: declined, status: "registered", source: "form", membership_opt_in: false)
    assert record_sheet(declined)["contact"]["membership_declined"].present?

    never_view = @hub.contacts.create!(kind: "person", first_name: "Oui", last_name: "Merci", email: "ouimerci@exemple.org")
    assert_nil record_sheet(never_view)["contact"]["membership_declined"]

    # Un encodage admin ou import (source manual) n'est pas un déclin : la personne n'a jamais vu la case.
    encoded = @hub.contacts.create!(kind: "person", first_name: "Enco", last_name: "Dée", email: "encodee@exemple.org")
    Participant.create!(contact: encoded, status: "registered", source: "manual")
    assert_nil record_sheet(encoded)["contact"]["membership_declined"]

    # Une inscription plus récente avec opt-in efface la mention.
    income = @hub.contacts.create!(kind: "person", first_name: "Revenu", last_name: "Membre", email: "revenu@exemple.org")
    Participant.create!(contact: income, status: "registered", source: "form", membership_opt_in: false, created_at: 1.year.ago)
    Participant.create!(contact: income, status: "registered", source: "form", membership_opt_in: true)
    assert_nil record_sheet(income)["contact"]["membership_declined"]

    # Devenu membre du hub entre-temps : la mention disparaît.
    linked = @hub.contacts.create!(kind: "person", first_name: "Ral", last_name: "Liée", email: "ralliee@exemple.org")
    Participant.create!(contact: linked, status: "registered", source: "form", membership_opt_in: false)
    member = Member.for_email!(linked.email, name: linked.display_name)
    MemberEnrollment.create!(member: member, hub: @hub, status: "active", joined_on: Date.current)
    linked.update!(member: member)
    assert_nil record_sheet(linked)["contact"]["membership_declined"]
  end
end
