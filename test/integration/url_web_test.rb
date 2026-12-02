require "test_helper"

# Durcissement : une adresse saisie (LinkedIn d'un contact ou d'un membre, lien
# cloud) ne devient un lien que si elle est http(s). `javascript:` dans un href
# s'exécute au clic : c'était un XSS stocké sur la fiche v1 d'un contact.
class UrlWebTest < ActionDispatch::IntegrationTest
  PIEGE = "javascript:alert(document.cookie)".freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def personne!(**attrs)
    @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Exemple", email: "lea#{SecureRandom.hex(3)}@exemple.org", **attrs)
  end

  test "Contact : vide ou http(s), une saisie sans schéma reçoit https://" do
    assert_equal "https://www.linkedin.com/in/lea", personne!(linkedin_url: " www.linkedin.com/in/lea ").linkedin_url
    assert_equal "http://linkedin.com/in/lea", personne!(linkedin_url: "http://linkedin.com/in/lea").linkedin_url
    assert personne!(linkedin_url: "").valid?

    [ PIEGE, "JavaScript:alert(1)", "data:text/html,<script>alert(1)</script>", "vbscript:msgbox", "https://", "https://exemple .org" ].each do |url|
      contact = @hub.contacts.new(kind: "person", first_name: "Léa", last_name: "Exemple", linkedin_url: url)
      assert_not contact.valid?, url
      assert contact.errors.of_kind?(:linkedin_url, :invalid), url
    end
  end

  test "Contact : une ligne ancienne invalide n'empêche pas d'enregistrer le reste de la fiche" do
    contact = personne!
    contact.update_columns(linkedin_url: PIEGE)
    assert contact.reload.update(region: "Namur")
    assert_not contact.update(linkedin_url: "javascript:void(0)")
  end

  test "Member : même règle pour le LinkedIn du profil" do
    membre = Member.new(email: "membre@exemple.org", name: "Membre Exemple", locale: "fr", linkedin_url: PIEGE)
    assert_not membre.valid?
    assert membre.errors.of_kind?(:linkedin_url, :invalid)
    membre.linkedin_url = "linkedin.com/in/membre"
    membre.valid?
    assert_empty membre.errors[:linkedin_url]
    assert_equal "https://linkedin.com/in/membre", membre.linkedin_url
  end

  test "lien_web : l'adresse si http(s), sinon nil" do
    helper = ApplicationController.new.view_context
    assert_equal "https://exemple.org/a", helper.lien_web(" https://exemple.org/a ")
    [ nil, "", PIEGE, " javascript:alert(1)", "data:text/html,x", "//exemple.org", "exemple.org" ].each do |url|
      assert_nil helper.lien_web(url), url.inspect
    end
  end

  test "v1 Contacto : un LinkedIn javascript: déjà en base s'écrit en texte, jamais en lien" do
    InterfaceGrant.create!(user: @user, interface: "contacto", hub: @hub)
    contact = personne!
    contact.update_columns(linkedin_url: PIEGE)

    get contacto_contact_path(contact)
    assert_response :success
    assert_select "[data-testid=contact-detail-linkedin]", text: PIEGE
    assert_select "a[href^='javascript']", false
    assert_select "a[href^='JavaScript']", false

    contact.update_columns(linkedin_url: "https://www.linkedin.com/in/lea")
    get contacto_contact_path(contact)
    assert_select "[data-testid=contact-detail-linkedin] a[href=?]", "https://www.linkedin.com/in/lea"
  end

  test "v1 Contacto : enregistrer un LinkedIn javascript: est refusé" do
    InterfaceGrant.create!(user: @user, interface: "contacto", hub: @hub)
    contact = personne!(linkedin_url: "https://www.linkedin.com/in/lea")
    patch contacto_contact_path(contact), params: { contact: { kind: "person", first_name: "Léa", last_name: "Exemple", linkedin_url: PIEGE } }
    assert_equal "https://www.linkedin.com/in/lea", contact.reload.linkedin_url
  end

  test "lien cloud : une adresse javascript: déjà en base ne devient pas un lien" do
    projet = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    projet.project_memberships.create!(user: @user)
    vault = projet.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    lien = Recording.compose!(bucket: projet, creator: @user, parent: vault,
                              recordable: CloudLink.new(url: "https://drive.google.com/file/d/abc", service: "google_drive"), title: "Doc")
    lien.recordable.update_columns(url: PIEGE)

    get cloud_link_path(lien)
    assert_response :success
    assert_select "[data-testid=cloud-link-open]", false
    assert_select "[data-testid=cloud-link-url]", text: PIEGE
    assert_select "a[href^='javascript']", false
  end

  test "Project : l'album photos d'une activité est une adresse http(s)" do
    projet = Project.create!(hub: @hub, name: "Taille douce", kind: "academy", creator: @user)
    assert_not projet.update(photo_album_url: PIEGE)
    assert projet.errors.of_kind?(:photo_album_url, :invalid)
    assert projet.update(photo_album_url: "photos.exemple.org/album")
    assert_equal "https://photos.exemple.org/album", projet.photo_album_url
    assert projet.update(photo_album_url: "")

    # Une ligne ancienne n'empêche pas d'enregistrer le reste.
    projet.update_columns(photo_album_url: PIEGE)
    assert projet.reload.update(name: "Taille douce, printemps")
  end

  # Revue de #54 : les formulaires (v1 Contacto, v2 « Modifier le contact »)
  # renvoient le LinkedIn tel qu'il est. Une ligne ancienne en texte libre ne
  # doit pas bloquer l'enregistrement du reste de la fiche, ni être réécrite.
  test "formulaires : un LinkedIn ancien renvoyé tel quel ne bloque pas la fiche" do
    InterfaceGrant.create!(user: @user, interface: "contacto", hub: @hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
    contact = personne!
    Contact.where(id: contact.id).update_all([ "linkedin_url = ?", "voir son profil" ]) # brut, comme une ligne ancienne

    patch contacto_contact_path(contact), params: { contact: { kind: "person", first_name: "Léa", last_name: "Exemple",
                                                               linkedin_url: "voir son profil", region: "Namur" } }
    contact.reload
    assert_equal "Namur", contact.region
    assert_equal "voir son profil", contact.linkedin_url

    # Une saisie neuve, elle, est contrôlée.
    patch contacto_contact_path(contact), params: { contact: { kind: "person", first_name: "Léa", last_name: "Exemple",
                                                               linkedin_url: "javascript:alert(1)", region: "Liège" } }
    assert_equal "Namur", contact.reload.region
  end
end
