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
    member = Member.new(email: "membre@exemple.org", name: "Membre Exemple", locale: "fr", linkedin_url: PIEGE)
    assert_not member.valid?
    assert member.errors.of_kind?(:linkedin_url, :invalid)
    member.linkedin_url = "linkedin.com/in/membre"
    member.valid?
    assert_empty member.errors[:linkedin_url]
    assert_equal "https://linkedin.com/in/membre", member.linkedin_url
  end

  test "lien_web : l'adresse si http(s), sinon nil" do
    helper = ApplicationController.new.view_context
    assert_equal "https://exemple.org/a", helper.lien_web(" https://exemple.org/a ")
    [ nil, "", PIEGE, " javascript:alert(1)", "data:text/html,x", "//exemple.org", "exemple.org" ].each do |url|
      assert_nil helper.lien_web(url), url.inspect
    end
  end

  test "v1 Contacto : enregistrer un LinkedIn javascript: est refusé" do
    InterfaceGrant.create!(user: @user, interface: "contacto", hub: @hub)
    contact = personne!(linkedin_url: "https://www.linkedin.com/in/lea")
    patch contacto_contact_path(contact), params: { contact: { kind: "person", first_name: "Léa", last_name: "Exemple", linkedin_url: PIEGE } }
    assert_equal "https://www.linkedin.com/in/lea", contact.reload.linkedin_url
  end

  # La page v1 d'un lien cloud redirige vers l'app React, sauf pour une session Academy (ses écrans
  # React sont clés par la session) : c'est elle qui reste servie, donc c'est dans un projet
  # `academy` que la règle se prouve ici. Côté React : `LienCloud.test.tsx`.
  test "lien cloud : une adresse javascript: déjà en base ne devient pas un lien" do
    project = Project.create!(hub: @hub, name: "Session de taille", kind: "academy", creator: @user)
    project.project_memberships.create!(user: @user)
    vault = project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    link = Recording.compose!(bucket: project, creator: @user, parent: vault,
                              recordable: CloudLink.new(url: "https://drive.google.com/file/d/abc", service: "google_drive"), title: "Doc")
    link.recordable.update_columns(url: PIEGE)

    get cloud_link_path(link)
    assert_response :success
    assert_select "[data-testid=cloud-link-open]", false
    assert_select "[data-testid=cloud-link-url]", text: PIEGE
    assert_select "a[href^='javascript']", false
  end

  test "Project : l'album photos d'une activité est une adresse http(s)" do
    project = Project.create!(hub: @hub, name: "Taille douce", kind: "academy", creator: @user)
    assert_not project.update(photo_album_url: PIEGE)
    assert project.errors.of_kind?(:photo_album_url, :invalid)
    assert project.update(photo_album_url: "photos.exemple.org/album")
    assert_equal "https://photos.exemple.org/album", project.photo_album_url
    assert project.update(photo_album_url: "")

    # Une ligne ancienne n'empêche pas d'enregistrer le reste.
    project.update_columns(photo_album_url: PIEGE)
    assert project.reload.update(name: "Taille douce, printemps")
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
