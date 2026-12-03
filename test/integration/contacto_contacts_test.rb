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

  test "the contacto home lands directly on the contacts list (no skeleton)" do
    grant_contacto!
    get contacto_root_path
    assert_redirected_to contacto_contacts_path
  end

  # --- Parité liste + fiche + spine -----------------------------------------

  test "the list is reachable, sets Current.interface, and links within the contacto namespace" do
    grant_contacto!
    contact = @hub.contacts.create!(kind: "person", first_name: "Léa", email: "lea@example.com")
    get contacto_contacts_path
    assert_response :success
    assert_select "[data-testid=contact-row]"
    assert_match contacto_contact_path(contact), response.body
    # jamais de chemins Adminland contacts dans le shell Contacto (routes retirées —
    # Contacto est la SEULE surface CRM, décision Michael 2026-07-03).
    assert_no_match(%r{/adminland/contacts}, response.body)
  end

  test "the show page renders the detail and the inherited spine (comments/activity)" do
    grant_contacto!
    org = @hub.contacts.create!(kind: "organisation", organisation_name: "Natagora")
    person = @hub.contacts.create!(kind: "person", first_name: "Léa")
    person.linked_organisations << org

    get contacto_contact_path(person)
    assert_response :success
    assert_match "Léa", response.body
    assert_match "Natagora", response.body # lien organisation (relation)
    assert_match I18n.t("ui.commentaires"), response.body # section spine
    assert_match comment_contacto_contact_path(person), response.body # formulaire de commentaire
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

  test "the contacto list is strictly hub-scoped" do
    grant_contacto!
    @hub.contacts.create!(kind: "person", first_name: "DansWallonie")
    hubs(:catalunya).contacts.create!(kind: "person", first_name: "DansCatalunya")

    get contacto_contacts_path
    assert_response :success
    assert_match "DansWallonie", response.body
    assert_no_match(/DansCatalunya/, response.body)
  end

  test "a contact from another hub is not reachable through contacto (404)" do
    grant_contacto!
    foreign = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Étranger")
    get contacto_contact_path(foreign)
    assert_response :not_found
  end

  # --- #254 : recherche + pagination -----------------------------------------

  test "the list exposes a search field" do
    grant_contacto!
    get contacto_contacts_path
    assert_response :success
    assert_select "[data-testid=contacts-search-input]"
  end

  test "search filters on first/last/org/email (ILIKE)" do
    grant_contacto!
    @hub.contacts.create!(kind: "person", first_name: "Amadou", last_name: "Diallo", email: "amadou@example.com")
    @hub.contacts.create!(kind: "organisation", organisation_name: "Natagora", email: "contact@natagora.be")

    get contacto_contacts_path(q: "diallo")
    assert_response :success
    assert_match "Amadou", response.body
    assert_no_match(/Natagora/, response.body)

    # Côté personnes, l'organisation trouvée est signalée, à un clic du switch.
    get contacto_contacts_path(q: "natagora")
    assert_no_match(/Amadou/, response.body)
    assert_select "[data-testid=contacts-other-kind][href=?]", contacto_contacts_path(q: "natagora", type: "organisation")

    get contacto_contacts_path(q: "natagora", type: "organisation")
    assert_match "Natagora", response.body
    assert_no_match(/Amadou/, response.body)

    get contacto_contacts_path(q: "amadou@example.com")
    assert_match "Amadou", response.body
  end

  test "search with no match shows a friendly empty state" do
    grant_contacto!
    @hub.contacts.create!(kind: "person", first_name: "Amadou")
    get contacto_contacts_path(q: "zzz-introuvable")
    assert_response :success
    assert_match I18n.t("ui.contacts_no_result"), response.body
  end

  test "the list paginates (60 per page) and combines q with page" do
    grant_contacto!
    70.times { |i| @hub.contacts.create!(kind: "person", first_name: "Personne", last_name: format("%02d", i)) }

    get contacto_contacts_path
    assert_response :success
    assert_select "[data-testid=contact-row]", 60 # une page pleine, pas les 70
    assert_select "[data-testid=pagination]"

    get contacto_contacts_path(page: 2)
    assert_response :success
    assert_select "[data-testid=contact-row]", 10 # le reste

    # q + page se combinent (URL partageable)
    get contacto_contacts_path(q: "Personne", page: 2)
    assert_response :success
    assert_select "[data-testid=contact-row]", 10
  end

  # --- #264 : tableau (colonnes, tri, filtres, accès portail email-résolu) ---

  test "the index renders the contacts table with toolbar filters and the portal column" do
    grant_contacto!
    @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin", email: "lea@example.com")
    get contacto_contacts_path
    assert_response :success
    assert_select "table[data-testid=contacts-table]"
    assert_select "[data-testid=contacts-kind-switch]"
    assert_select "[data-testid=contacts-filter-type]", false
    assert_select "[data-testid=contacts-filter-tag]"
    assert_select "[data-testid=contacts-filter-portal]"
    # admin + personne + e-mail → le switch d'accès est présent sur la ligne.
    assert_select "[data-testid=portal-access-toggle]"
  end

  test "a person without email shows the disabled (explained) portal control" do
    grant_contacto!
    @hub.contacts.create!(kind: "person", first_name: "Sans", last_name: "Mail")
    get contacto_contacts_path
    assert_response :success
    assert_select "[data-testid=portal-access-disabled]"
    assert_select "[data-testid=portal-access-toggle]", false
  end

  test "the persons / organisations switch shows one family, persons by default" do
    grant_contacto!
    @hub.contacts.create!(kind: "person", first_name: "Amadou", last_name: "Diallo")
    @hub.contacts.create!(kind: "organisation", organisation_name: "Natagora")

    get contacto_contacts_path
    assert_match "Amadou", response.body
    assert_no_match(/Natagora/, response.body)
    assert_select "[data-testid=contacts-kind-person][aria-selected=true]"

    get contacto_contacts_path(type: "organisation")
    assert_match "Natagora", response.body
    assert_no_match(/Amadou/, response.body)
    assert_select "[data-testid=contacts-kind-organisation][aria-selected=true]"
    # Côté organisations : ni filtre ni colonnes propres aux personnes, et la
    # recherche garde la famille choisie.
    assert_select "[data-testid=contacts-filter-portal]", false
    assert_select "[data-testid=contacts-col-last-seen]", false
    assert_select "form[data-testid=contacts-search] input[type=hidden][name=type][value=organisation]"
  end

  test "the switch keeps the search and drops the page" do
    grant_contacto!
    get contacto_contacts_path(q: "nat", page: 2)
    assert_select "[data-testid=contacts-kind-organisation][href=?]", contacto_contacts_path(q: "nat", type: "organisation")
  end

  test "the last My Semisto connection shows the most recent of portal and app" do
    grant_contacto!
    member = Member.create!(email: "visiteuse@example.com", name: "Visiteuse Portail")
    member.update_column(:last_seen_at, 3.days.ago)
    @hub.contacts.create!(kind: "person", first_name: "Visiteuse", last_name: "Portail",
                          email: "visiteuse@example.com", member: member)
    users(:two).member.update_column(:last_seen_at, 20.days.ago)
    users(:two).update_column(:last_seen_at, 2.hours.ago)
    @hub.contacts.create!(kind: "person", first_name: "Compte", last_name: "Interne",
                          email: users(:two).member.email) # résolu par e-mail, sans lien
    @hub.contacts.create!(kind: "person", first_name: "Sans", last_name: "Acces", email: "rien@example.com")

    get contacto_contacts_path
    assert_response :success
    assert_select "[data-testid=contacts-col-last-seen]", text: I18n.t("ui.contacts_col_last_seen")
    seen = css_select("[data-testid=contact-last-seen]").map { |n| n.text.squish }
    assert_includes seen, I18n.t("ui.contacts_last_seen_ago", time: "3 jours")
    assert_includes seen, I18n.t("ui.contacts_last_seen_ago", time: "environ 2 heures")
    assert_equal 2, seen.size, "le contact sans accès n'affiche pas de date"
  end

  test "a member with access who never came shows « Jamais », on the row and the sheet" do
    grant_contacto!
    member = Member.create!(email: "jamais@example.com", name: "Jamais Venue")
    MemberEnrollment.create!(member: member, hub: @hub, status: "active", joined_on: Date.current)
    contact = @hub.contacts.create!(kind: "person", first_name: "Jamais", last_name: "Venue",
                                    email: "jamais@example.com", member: member)

    get contacto_contacts_path
    assert_select "[data-testid=contact-last-seen-never]", text: I18n.t("ui.contacts_last_seen_never")

    get contacto_contact_path(contact)
    assert_select "[data-testid=contact-detail-last-seen]", text: /#{I18n.t("ui.contacts_last_seen_never")}/
  end

  test "the tag filter narrows to contacts carrying the tag" do
    grant_contacto!
    tagged = @hub.contacts.create!(kind: "person", first_name: "Militante", last_name: "Verte")
    tag = @hub.tags.create!(name: "bénévole")
    tagged.tags << tag
    @hub.contacts.create!(kind: "person", first_name: "AutrePersonne", last_name: "Neutre")

    get contacto_contacts_path(tag_id: tag.id)
    assert_response :success
    assert_match "Militante", response.body
    assert_no_match(/AutrePersonne/, response.body)
  end

  # P6 — le filtre « membre ASBL » raisonne sur l'ADHÉSION du member effectif.
  test "the portal filter separates ASBL members from the rest (by linked member)" do
    grant_contacto!
    on_member = Member.create!(email: "on264@example.com", name: "On", locale: "fr")
    MemberEnrollment.create!(member: on_member, hub: @hub, status: "active")
    @hub.contacts.create!(kind: "person", first_name: "AvecAcces", last_name: "Un", email: "on264@example.com", member: on_member)
    @hub.contacts.create!(kind: "person", first_name: "SansAcces", last_name: "Deux", email: "y264@example.com")

    get contacto_contacts_path(portal: "on")
    assert_match "AvecAcces", response.body
    assert_no_match(/SansAcces/, response.body)

    get contacto_contacts_path(portal: "off")
    assert_match "SansAcces", response.body
    assert_no_match(/AvecAcces/, response.body)
  end

  # Le cas #312 : Member ASBL résolu PAR E-MAIL alors que contacts.member_id est nil.
  # Le tableau doit l'afficher « Membre ASBL » ET le classer sous le filtre « on ».
  test "portal state and filter reflect the email-resolved member even without member_id" do
    grant_contacto!
    ghost = Member.create!(email: "ghost264@example.com", name: "Ghost", locale: "fr")
    MemberEnrollment.create!(member: ghost, hub: @hub, status: "active")
    @hub.contacts.create!(kind: "person", first_name: "Fantome", last_name: "Lie",
                          email: "ghost264@example.com") # member_id NIL, mais Member ASBL existe

    get contacto_contacts_path
    assert_response :success
    assert_match I18n.t("ui.contacts_member_on"), response.body # « Membre ASBL », pas le bouton promotion
    assert_match "portal-access-member", response.body

    get contacto_contacts_path(portal: "on")
    assert_match "Fantome", response.body
    get contacto_contacts_path(portal: "off")
    assert_no_match(/Fantome/, response.body)
  end

  # P6 — un contact non membre expose le bouton « Promouvoir en membre ».
  test "a non-member contact shows the promote button in the table" do
    grant_contacto!
    @hub.contacts.create!(kind: "person", first_name: "Candidate", last_name: "Libre", email: "libre264@example.com")

    get contacto_contacts_path
    assert_response :success
    assert_match "portal-access-toggle", response.body
    assert_match I18n.t("ui.contacts_promote"), response.body
  end

  test "sorting by name orders ascending then descending" do
    grant_contacto!
    @hub.contacts.create!(kind: "person", first_name: "Zoe", last_name: "Zephyr")
    @hub.contacts.create!(kind: "person", first_name: "Ana", last_name: "Alpha")

    # #1176 (ISC-1104) — la liste rend « Ana ALPHA » : le nom de famille en
    # capitales est le rendu de l'interface, et le tri, lui, reste insensible à la casse.
    get contacto_contacts_path(sort: "nom", dir: "asc")
    assert_operator response.body.index("ALPHA"), :<, response.body.index("ZEPHYR")

    get contacto_contacts_path(sort: "nom", dir: "desc")
    assert_operator response.body.index("ZEPHYR"), :<, response.body.index("ALPHA")
  end

  test "an unknown sort key is ignored (whitelist), no error" do
    grant_contacto!
    @hub.contacts.create!(kind: "person", first_name: "Léa")
    get contacto_contacts_path(sort: "email", dir: "asc") # e-mail hors whitelist
    assert_response :success
  end
  # Epic #355 (P4) — l'opt-out d'adhésion (inscription Academy) est visible et daté.
  test "la fiche contact affiche le déclin d'adhésion" do
    grant_contacto!
    contact = @hub.contacts.create!(kind: "person", first_name: "Non", last_name: "Merci", email: "nonmerci@example.com")
    Participant.create!(contact: contact, status: "registered", source: "form", membership_opt_in: false)

    get contacto_contact_path(contact)
    assert_response :success
    assert_select "[data-testid=membership-declined]"

    optin = @hub.contacts.create!(kind: "person", first_name: "Oui", last_name: "Merci", email: "ouimerci@example.com")
    get contacto_contact_path(optin)
    assert_select "[data-testid=membership-declined]", count: 0
  end

  test "un encodage admin/import (source manual) n'est pas un déclin d'adhésion" do
    grant_contacto!
    contact = @hub.contacts.create!(kind: "person", first_name: "Enco", last_name: "Dée", email: "encodee@example.com")
    # `membership_opt_in` reste à false par défaut : la personne n'a jamais vu la case.
    Participant.create!(contact: contact, status: "registered", source: "manual")

    get contacto_contact_path(contact)
    assert_response :success
    assert_select "[data-testid=membership-declined]", count: 0
  end

  test "une inscription plus récente avec opt-in efface la mention de déclin" do
    grant_contacto!
    contact = @hub.contacts.create!(kind: "person", first_name: "Revenu", last_name: "Membre", email: "revenu@example.com")
    Participant.create!(contact: contact, status: "registered", source: "form", membership_opt_in: false, created_at: 1.year.ago)
    Participant.create!(contact: contact, status: "registered", source: "form", membership_opt_in: true)

    get contacto_contact_path(contact)
    assert_response :success
    assert_select "[data-testid=membership-declined]", count: 0
  end

  test "devenu membre du hub entre-temps, la mention de déclin disparaît" do
    grant_contacto!
    contact = @hub.contacts.create!(kind: "person", first_name: "Ral", last_name: "Liée", email: "ralliee@example.com")
    Participant.create!(contact: contact, status: "registered", source: "form", membership_opt_in: false)
    member = Member.for_email!(contact.email, name: contact.display_name)
    MemberEnrollment.create!(member: member, hub: @hub, status: "active", joined_on: Date.current)
    contact.update!(member: member)

    get contacto_contact_path(contact)
    assert_response :success
    assert_select "[data-testid=membership-declined]", count: 0
  end
end
