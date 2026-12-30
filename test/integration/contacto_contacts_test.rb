require "test_helper"

# Phase 6.1 — Contacto : lentille CRM grant-gated sur les MÊMES contacts que l'écran
# Adminland. Prouve la garde de grant (ISC-202) + la parité fonctionnelle (liste,
# fiche, spine héritée, CRUD) dans le shell Contacto, sans implémentation parallèle
# (ISC-206 — logique partagée via ContactsManageable).
class ContactoContactsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one) # admin de Wallonie
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub) # Current.hub déterministe
  end

  def grant_contacto!
    InterfaceGrant.create!(user: @user, interface: "contacto", hub: @hub)
  end

  # --- Garde d'accès (ISC-202) ----------------------------------------------

  test "contacto refuses a user without the grant" do
    get contacto_contacts_path
    assert_redirected_to root_path
  end

  test "the contacto home lands on the v2 contacts list (no skeleton)" do
    grant_contacto!
    get contacto_root_path
    assert_redirected_to "/app/contacts"
  end

  # --- Parité liste + fiche + spine -----------------------------------------

  test "the list is reachable (after the grant) and redirects to the React list" do
    grant_contacto!
    get contacto_contacts_path
    assert_redirected_to "/app/contacts"
  end

  test "the show page redirects to the React sheet (the spine and relations are read through the API)" do
    grant_contacto!
    person = @hub.contacts.create!(kind: "person", first_name: "Léa")
    get contacto_contact_path(person)
    assert_redirected_to "/app/contacts/#{person.id}"
  end

  # --- CRUD via le shell Contacto -------------------------------------------

  test "creating a contact through contacto redirects within the contacto namespace" do
    grant_contacto!
    assert_difference -> { @hub.contacts.count }, 1 do
      post contacto_contacts_path, params: { contact: { kind: "person", first_name: "Nadia" } }
    end
    created = @hub.contacts.order(:created_at, :id).last
    assert_redirected_to contacto_contact_path(created)
  end

  test "editing a person attaches orgs + tags (created on the fly) — same behavior as Adminland" do
    grant_contacto!
    person = @hub.contacts.create!(kind: "person", first_name: "Léa")
    existing_org = @hub.contacts.create!(kind: "organisation", organisation_name: "Natagora")

    patch contacto_contact_path(person), params: { contact: {
      kind: "person", first_name: "Léa", last_name: "Martin",
      linkedin_url: "https://linkedin.com/in/lea", region: "Namur",
      tag_list: "bénévole, formateur",
      organisation_ids: [ existing_org.id ],
      new_organisation_names: "Les 4 Sources"
    } }
    assert_redirected_to contacto_contact_path(person)

    person.reload
    assert_equal "Namur", person.region
    assert_equal %w[bénévole formateur].sort, person.tags.map(&:name).sort
    assert_includes person.linked_organisations.map(&:display_name), "Natagora"
    assert_includes person.linked_organisations.map(&:display_name), "Les 4 Sources"
  end

  test "posting a comment on a contacto contact reuses the Recording spine and notifies @mentions" do
    grant_contacto!
    person = @hub.contacts.create!(kind: "person", first_name: "Léa")
    other = users(:two)
    Membership.find_or_create_by!(user: other, hub: @hub).update_column(:role, "member")

    assert_difference -> { Recording.where(recordable_type: "Comment").count }, 1 do
      post comment_contacto_contact_path(person), params: { comment: { body: "<div>Bienvenue @#{other.handle}</div>" } }
    end
    assert_redirected_to contacto_contact_path(person)
    assert Notification.where(recipient: other, kind: "mention").exists?, "l'@mention notifie"
  end

  test "destroying a contacto contact removes it and its recording" do
    grant_contacto!
    person = @hub.contacts.create!(kind: "person", first_name: "ÀSupprimer")
    rec_id = person.recording.id
    assert_difference -> { Contact.count }, -1 do
      delete contacto_contact_path(person)
    end
    assert_redirected_to contacto_contacts_path
    assert_not Recording.exists?(rec_id)
  end

  # --- Isolation hub (ISC-204) ----------------------------------------------

  test "a contact from another hub is not reachable through contacto (404)" do
    grant_contacto!
    foreign = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Étranger")
    get contacto_contact_path(foreign)
    assert_response :not_found
  end

  # --- #254 : recherche + pagination -----------------------------------------

  # --- #264 : tableau (colonnes, tri, filtres, accès portail email-résolu) ---

  # P6 — le filtre « membre ASBL » raisonne sur l'ADHÉSION du member effectif.
  # Le cas #312 : Member ASBL résolu PAR E-MAIL alors que contacts.member_id est nil.
  # Le tableau doit l'afficher « Membre ASBL » ET le classer sous le filtre « on ».
  # P6 — un contact non membre expose le bouton « Promouvoir en membre ».
  test "the list keeps its filters and renames the sort params when it redirects (portal, sort, dir)" do
    grant_contacto!
    get contacto_contacts_path(sort: "email", dir: "asc", portal: "on", q: "lea")
    assert_redirected_to "/app/contacts?access=on&direction=asc&q=lea&sort=email" # la liste blanche des tris est celle de l'API
  end
  # Epic #355 (P4) — l'opt-out d'adhésion (inscription Academy) est visible et daté.
end
