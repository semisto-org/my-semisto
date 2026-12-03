require "application_system_test_case"

# Phase 6.1 — Contacto (lentille CRM) : un membre GRANTÉ voit la liste des contacts
# et une fiche complète dans le shell Contacto (layout « interface », libellés FR).
# Capture desktop + mobile (liste + fiche) pour la PR (Gate 2, Directrice Artistique).
class ContactoContactsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    # Grant sur le hub que Tenancy choisit par défaut (robuste quel que soit l'ordre).
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "contacto", hub: @hub)

    # Un jeu de contacts réaliste (personnes + organisation liée) sur ce hub.
    @org = @hub.contacts.create!(kind: "organisation", organisation_name: "Natagora")
    @lea = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin",
                                 email: "lea.martin@example.com", region: "Namur")
    @lea.linked_organisations << @org
    @hub.contacts.create!(kind: "person", first_name: "Karim", last_name: "Bensalah",
                          email: "karim@example.com")
  end

  test "the Contacto shell lists contacts and opens a full contact card" do
    sign_in_as @user

    # La racine Contacto atterrit sur la liste (home redirige).
    visit contacto_contacts_path
    assert_selector "h1", text: I18n.t("ui.contacts_crm")
    # Personnes par défaut (switch de tête) : l'organisation n'y paraît que liée.
    assert_selector "[data-testid=contact-row]", minimum: 2
    assert_text "Léa MARTIN"
    assert_text "Natagora"
    screenshot_responsive("contacto-liste")

    # La fiche contact : détail + spine héritée (commentaires / activité).
    # (navigation par visit — button_to/Turbo peu fiables sous selenium.)
    visit contacto_contact_path(@lea)
    assert_selector "h1", text: "Léa MARTIN"
    assert_text "Namur"
    assert_text "Natagora"                               # organisation liée
    # Spine héritée : section commentaires (vide) + formulaire de commentaire.
    # (Les titres de section sont en majuscules via CSS ; on assert le texte/bouton
    # non transformé plutôt que le libellé de titre.)
    assert_text I18n.t("ui.aucun_commentaire")
    assert_button I18n.t("ui.commenter")
    screenshot_responsive("contacto-fiche")
  end
end
