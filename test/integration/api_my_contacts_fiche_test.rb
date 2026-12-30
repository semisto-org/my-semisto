require "test_helper"

# v2 (C2) : la fiche d'un contact dans la lentille Contacts (`/api/v1/my/contacts/:id`),
# son formulaire, créer, modifier, supprimer et commenter. Jumeau de
# `Contacto::ContactsController` (show, new, edit, create, update, destroy,
# comment) : la même garde (le grant `contacto` dans le hub courant), la même
# liste blanche, et rien d'un autre hub.
class ApiMyContactsFicheTest < ActionDispatch::IntegrationTest
  MEME_ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    InterfaceGrant.find_or_create_by!(user: @moi, hub: @hub, interface: "contacto") { |g| g.granted_by = @moi }
    sign_in_as @moi
    post switch_hub_path(@hub)
    @lea = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Exemple", email: "lea@exemple.org", phone: "0470 00 00 00",
                                 region: "Namur", street: "Rue des Tilleuls 1", notes: "<div>Préfère le <strong>matin</strong></div>")
    @ailleurs = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Bruno", last_name: "Ailleurs", email: "bruno@exemple.org")
  end

  def fiche(contact)
    get "/api/v1/my/contacts/#{contact.id}"
    assert_response :success
    JSON.parse(response.body).fetch("contacts_fiche")
  end

  test "sans le grant contacto : 403 partout" do
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "contacto").destroy_all
    get "/api/v1/my/contacts/#{@lea.id}"
    assert_response :forbidden
    get "/api/v1/my/contacts/nouveau"
    assert_response :forbidden
    post "/api/v1/my/contacts", params: { contact: { first_name: "Zoé" } }, as: :json, headers: MEME_ORIGINE
    assert_response :forbidden
    delete "/api/v1/my/contacts/#{@lea.id}", headers: MEME_ORIGINE
    assert_response :forbidden
    assert Contact.exists?(@lea.id)
  end

  test "un contact d'un autre hub est un 404, en lecture comme en écriture" do
    get "/api/v1/my/contacts/#{@ailleurs.id}"
    assert_response :not_found
    get "/api/v1/my/contacts/#{@ailleurs.id}/modifier"
    assert_response :not_found
    patch "/api/v1/my/contacts/#{@ailleurs.id}", params: { contact: { first_name: "Pirate" } }, as: :json, headers: MEME_ORIGINE
    assert_response :not_found
    delete "/api/v1/my/contacts/#{@ailleurs.id}", headers: MEME_ORIGINE
    assert_response :not_found
    post "/api/v1/my/contacts/#{@ailleurs.id}/comments", params: { body: "<div>x</div>" }, as: :json, headers: MEME_ORIGINE
    assert_response :not_found
    assert_equal "Bruno", @ailleurs.reload.first_name
  end

  test "la fiche : les champs de la v1, les liens, sans l'adresse de facturation" do
    @lea.tags = [ @hub.tags.find_or_create_by!(name: "Botanique") ]
    org = @hub.contacts.create!(kind: "organisation", organisation_name: "Ferme Exemple")
    @lea.linked_organisations = [ org ]

    f = fiche(@lea)
    c = f["contact"]
    assert_equal "Léa EXEMPLE", c["nom"]
    assert_equal "lea@exemple.org", c["email"]
    assert_equal "0470 00 00 00", c["telephone"]
    assert_equal "Namur", c["region"]
    assert_equal [ "Botanique" ], c["etiquettes"]
    assert_equal [ { "id" => org.id, "nom" => "Ferme Exemple", "url" => "/app/contacts/#{org.id}", "logo_url" => nil } ], c["liees"]["contacts"]
    assert_includes c["notes_html"], "<strong>matin</strong>"
    assert_not_includes response.body, "Tilleuls"
    assert_equal "/app/contacts/#{@lea.id}/modifier", f["liens"]["modifier"]
    assert f["onglet_acces"], "users(:one) est admin du hub : l'onglet Accès est le sien"
    assert_nil f["academy"]

    o = fiche(org)
    assert_equal [ "Léa EXEMPLE" ], o["contact"]["liees"]["contacts"].map { |l| l["nom"] }
    assert_equal false, o["onglet_acces"], "jamais pour une organisation"
  end

  test "la fiche : un LinkedIn javascript: déjà en base n'est jamais servi comme lien, un https l'est" do
    @lea.update_columns(linkedin_url: "javascript:alert(document.cookie)")
    assert_nil fiche(@lea).dig("contact", "linkedin")
    assert_not_includes response.body, "\"linkedin\":\"javascript"

    @lea.update_columns(linkedin_url: "https://www.linkedin.com/in/lea")
    assert_equal "https://www.linkedin.com/in/lea", fiche(@lea).dig("contact", "linkedin")
  end

  test "l'historique Academy n'apparaît qu'à qui a aussi la lentille Academy" do
    projet = Project.create!(hub: @hub, name: "Concevoir sa forêt comestible", kind: "academy", creator: @moi,
                             starts_on: 20.days.from_now.to_date, ends_on: 20.days.from_now.to_date, access: "invite_only")
    projet.project_memberships.create!(user: @moi)
    projet.participant_list_root(creator: @moi)
    Recording.compose!(bucket: projet, creator: @moi, parent: projet.training_root,
                       recordable: Participant.new(contact: @lea, status: "registered", source: "manual"), title: @lea.display_name)

    assert_nil fiche(@lea)["academy"]
    InterfaceGrant.create!(user: @moi, hub: @hub, interface: "academio", granted_by: @moi)
    academy = fiche(@lea)["academy"]
    assert_equal [ "Concevoir sa forêt comestible" ], academy["suivies"].map { |s| s.dig("session", "nom") }
  end

  test "créer : la liste blanche, les étiquettes alignées sur la casse du hub, les notes" do
    @hub.tags.find_or_create_by!(name: "Bénévole")
    get "/api/v1/my/contacts/nouveau", params: { kind: "organisation" }
    assert_response :success
    assert_equal "organisation", JSON.parse(response.body).dig("contacts_formulaire", "valeurs", "kind")

    assert_difference -> { @hub.contacts.count }, 1 do
      post "/api/v1/my/contacts", params: { contact: { kind: "person", first_name: "Zoé", last_name: "Exemple", email: "zoe@exemple.org",
                                                       tag_list: "bénévole, Nouveau", notes: "<div>Rencontrée au marché</div>", hub_id: hubs(:catalunya).id } },
                                  as: :json, headers: MEME_ORIGINE
    end
    assert_response :created
    corps = JSON.parse(response.body)
    zoe = @hub.contacts.find(corps.dig("contact", "id"))
    assert_equal "/app/contacts/#{zoe.id}", corps.dig("contact", "url")
    assert_equal %w[Bénévole Nouveau], zoe.tags.map(&:name).sort
    assert_equal 1, @hub.tags.where("LOWER(name) = ?", "bénévole").count
    assert_includes zoe.notes.to_s, "Rencontrée au marché"
  end

  test "créer : un refus nomme ses champs" do
    post "/api/v1/my/contacts", params: { contact: { kind: "person", first_name: "Léa", email: "LEA@exemple.org" } },
                                as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert JSON.parse(response.body).dig("error", "champs", "email").present?
  end

  test "modifier : le formulaire pré-rempli, puis les organisations liées et créées à la volée" do
    org = @hub.contacts.create!(kind: "organisation", organisation_name: "Ferme Exemple")
    get "/api/v1/my/contacts/#{@lea.id}/modifier"
    assert_response :success
    f = JSON.parse(response.body).fetch("contacts_formulaire")
    assert_equal @lea.id, f["contact_id"]
    assert_equal "Rue des Tilleuls 1", f.dig("valeurs", "street")
    assert_includes f["organisations"].map { |o| o["nom"] }, "Ferme Exemple"
    assert_equal "/contacto/contacts/#{@lea.id}/edit", f["edition_v1"]

    patch "/api/v1/my/contacts/#{@lea.id}", params: { contact: { region: "Liège", organisation_ids: [ org.id ], new_organisation_names: "Coopérative Exemple" } },
                                            as: :json, headers: MEME_ORIGINE
    assert_response :success
    assert_equal "Liège", @lea.reload.region
    assert_equal [ "Coopérative Exemple", "Ferme Exemple" ], @lea.linked_organisations.map(&:display_name).sort
  end

  # Relecture de parité de #109 : l'écran n'envoie pas les champs de l'autre
  # type de contact, et une modification garde ce qui est en base, comme en v1.
  test "modifier : un champ de l'autre type, absent du corps, reste en base" do
    @lea.update_columns(organisation_name: "Ancienne Raison Sociale")
    patch "/api/v1/my/contacts/#{@lea.id}", params: { contact: { kind: "person", first_name: "Léa", last_name: "Exemple", region: "Liège" } },
                                            as: :json, headers: MEME_ORIGINE
    assert_response :success
    assert_equal "Liège", @lea.reload.region
    assert_equal "Ancienne Raison Sociale", @lea.organisation_name

    org = @hub.contacts.create!(kind: "organisation", organisation_name: "Ferme Exemple")
    org.update_columns(first_name: "Paul", region: "Namur", linkedin_url: "https://www.linkedin.com/company/exemple")
    patch "/api/v1/my/contacts/#{org.id}", params: { contact: { kind: "organisation", organisation_name: "Ferme Exemple SRL" } },
                                           as: :json, headers: MEME_ORIGINE
    assert_response :success
    org.reload
    assert_equal "Ferme Exemple SRL", org.organisation_name
    assert_equal [ "Paul", "Namur", "https://www.linkedin.com/company/exemple" ], [ org.first_name, org.region, org.linkedin_url ]
  end

  test "supprimer : la fiche disparaît, comme en v1" do
    delete "/api/v1/my/contacts/#{@lea.id}", headers: MEME_ORIGINE
    assert_response :success
    assert_not Contact.exists?(@lea.id)
  end

  test "commenter : le fil de la fiche, un corps vide refusé" do
    post "/api/v1/my/contacts/#{@lea.id}/comments", params: { body: "<div> </div>" }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    post "/api/v1/my/contacts/#{@lea.id}/comments", params: { body: "<div>Rappeler en janvier</div>" }, as: :json, headers: MEME_ORIGINE
    assert_response :created
    f = fiche(@lea)
    assert f["commentable"]
    assert_includes f["commentaires"].last["body_html"], "Rappeler en janvier"
  end
  # Epic #355 (P4) : l'opt-out d'adhésion (inscription Academy) est visible et daté.
  test "la fiche dit le déclin d'adhésion, sauf encodage admin, opt-in plus récent ou adhésion entre-temps" do
    declinee = @hub.contacts.create!(kind: "person", first_name: "Non", last_name: "Merci", email: "nonmerci@exemple.org")
    Participant.create!(contact: declinee, status: "registered", source: "form", membership_opt_in: false)
    assert fiche(declinee)["contact"]["adhesion_declinee"].present?

    jamais_vue = @hub.contacts.create!(kind: "person", first_name: "Oui", last_name: "Merci", email: "ouimerci@exemple.org")
    assert_nil fiche(jamais_vue)["contact"]["adhesion_declinee"]

    # Un encodage admin ou import (source manual) n'est pas un déclin : la personne n'a jamais vu la case.
    encodee = @hub.contacts.create!(kind: "person", first_name: "Enco", last_name: "Dée", email: "encodee@exemple.org")
    Participant.create!(contact: encodee, status: "registered", source: "manual")
    assert_nil fiche(encodee)["contact"]["adhesion_declinee"]

    # Une inscription plus récente avec opt-in efface la mention.
    revenu = @hub.contacts.create!(kind: "person", first_name: "Revenu", last_name: "Membre", email: "revenu@exemple.org")
    Participant.create!(contact: revenu, status: "registered", source: "form", membership_opt_in: false, created_at: 1.year.ago)
    Participant.create!(contact: revenu, status: "registered", source: "form", membership_opt_in: true)
    assert_nil fiche(revenu)["contact"]["adhesion_declinee"]

    # Devenu membre du hub entre-temps : la mention disparaît.
    liee = @hub.contacts.create!(kind: "person", first_name: "Ral", last_name: "Liée", email: "ralliee@exemple.org")
    Participant.create!(contact: liee, status: "registered", source: "form", membership_opt_in: false)
    membre = Member.for_email!(liee.email, name: liee.display_name)
    MemberEnrollment.create!(member: membre, hub: @hub, status: "active", joined_on: Date.current)
    liee.update!(member: membre)
    assert_nil fiche(liee)["contact"]["adhesion_declinee"]
  end
end
