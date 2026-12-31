require "test_helper"

# #1179 (ISC-1120→1129) — LES PORTEURS D'UN PROJET DESIGN.
#
# Ce que ce fichier éprouve, et pourquoi il existe. Le bloc « Porteur du projet »
# de la conception ne rendait qu'un jeton par porteur : pour appeler la personne
# ou corriger son e-mail, il fallait quitter l'écran, ouvrir Contacto et
# retrouver la fiche — et il fallait le grant `contacto` pour la corriger. Or la
# règle du hub est posée depuis le 2026-09-01 (#1016, ISC-852) : **ce qu'on doit
# faire dans sa fonction se fait par appartenance au projet, sans grant de
# lentille.** La carte porte les coordonnées, et la fiche s'édite d'où l'on
# travaille.
#
# Les assertions sont STRUCTURELLES (testids, `href`) et jamais du texte
# accentué : il traverse `response.body` échappé (« n'a » devient `n&#39;a`).
class HolderContactsTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @designer = users(:one)
    Membership.find_or_create_by!(user: @designer, hub: @hub).update!(role: "admin")

    # La designer de service : membre du hub, membre de SON projet, AUCUN grant
    # `contacto`. C'est elle qui doit pouvoir corriger la fiche de son porteur.
    @designeuse = User.create!(email_address: "designeuse-1179@terranova.test",
                               password: "password-designeuse-1179", full_name: "Designeuse")
    Membership.create!(user: @designeuse, hub: @hub, role: "member")
    assert_not InterfaceGrant.exists?(user: @designeuse, hub: @hub, interface: "contacto")

    @design = Project.create!(hub: @hub, name: "Jardin des Quatre Sources", kind: "design",
                              creator: @designer, access: "invite_only")
    @design.project_memberships.create!(user: @designeuse)

    @contact = @hub.contacts.create!(kind: "person", first_name: "Camille", last_name: "Dupont",
                                     email: "camille@example.com", phone: "0470 11 22 33")
    @holder = ProjectHolder.create!(project: @design, contact: @contact, primary: true, position: 0)

    sign_in_as @designeuse
    post switch_hub_path(@hub)
  end

  def ouvrir_la_conception!
    get project_conception_path(@design)
    follow_redirect!
  end

  # ── ISC-1120 : la carte porte ce dont on se sert ──────────────────────────
  test "la carte d'un porteur porte son nom, son e-mail en mailto et son téléphone en tel" do
    ouvrir_la_conception!
    assert_response :success

    assert_select "[data-testid=holder-card-#{@holder.id}]", 1
    assert_select "[data-testid=holder-email-#{@holder.id}] a[href=?]", "mailto:camille@example.com"
    assert_select "[data-testid=holder-phone-#{@holder.id}] a[href=?]", "tel:0470112233"
    # La carte entière ouvre la fiche — et l'ancre pointe sur l'endpoint du
    # PORTEUR, jamais sur un chemin du CRM.
    assert_select "[data-testid=holder-open-#{@holder.id}][href=?]",
                  project_holder_contact_path(@design, @holder)
  end

  test "une coordonnée absente se dit, elle ne laisse pas une ligne vide" do
    @contact.update!(email: nil, phone: nil)
    ouvrir_la_conception!

    # Le testid existe TOUJOURS : c'est la mention d'absence qu'il porte, pas le
    # vide. Un bloc qui disparaît laisserait croire à un oubli d'affichage.
    assert_select "[data-testid=holder-email-#{@holder.id}]", 1
    assert_select "[data-testid=holder-email-#{@holder.id}] a", 0
    assert_select "[data-testid=holder-phone-#{@holder.id}]", 1
    assert_select "[data-testid=holder-phone-#{@holder.id}] a", 0
  end

  # ── ISC-1121 : les trois états My Semisto, testés séparément ──────────────
  test "un porteur sans compte My Semisto affiche « pas de compte »" do
    assert_nil @holder.member
    ouvrir_la_conception!

    assert_select "[data-testid=holder-freshness-no-account-#{@holder.id}]", 1
    assert_select "[data-testid=holder-freshness-never-#{@holder.id}]", 0
    assert_select "[data-testid=holder-freshness-seen-#{@holder.id}]", 0
    assert_select "[data-testid=holder-portal-#{@holder.id}]", 0
  end

  test "un porteur avec un compte jamais visité affiche « jamais venu »" do
    @contact.update!(member: Member.create!(email: "camille-jamais@example.com", name: "Camille", locale: "fr"))
    assert_nil @holder.reload.member.last_seen_at
    ouvrir_la_conception!

    assert_select "[data-testid=holder-freshness-never-#{@holder.id}]", 1
    assert_select "[data-testid=holder-freshness-no-account-#{@holder.id}]", 0
    assert_select "[data-testid=holder-freshness-seen-#{@holder.id}]", 0
    assert_select "[data-testid=holder-portal-#{@holder.id}]", 1
  end

  test "un porteur vu au portail affiche la date de sa dernière visite" do
    member = Member.create!(email: "camille-vue@example.com", name: "Camille", locale: "fr",
                            last_seen_at: Time.zone.local(2026, 9, 3, 8, 30))
    @contact.update!(member: member)
    ouvrir_la_conception!

    assert_select "[data-testid=holder-freshness-seen-#{@holder.id}]", 1
    assert_select "[data-testid=holder-freshness-never-#{@holder.id}]", 0
    assert_select "[data-testid=holder-freshness-no-account-#{@holder.id}]", 0
    # La DATE est dans la carte — et c'est bien celle du modèle, pas « aujourd'hui ».
    assert_equal Date.new(2026, 9, 3), @holder.reload.portal_last_seen_on
    assert_select "[data-testid=holder-freshness-seen-#{@holder.id}]",
                  text: /#{Regexp.escape(I18n.l(Date.new(2026, 9, 3), format: :long))}/
  end

  test "les trois états sont exclusifs, sur trois porteurs de la même page" do
    without_account = @holder
    never = ProjectHolder.create!(
      project: @design, position: 1,
      contact: @hub.contacts.create!(kind: "person", first_name: "Jamais", last_name: "Venu",
                                     member: Member.create!(email: "jamais@example.com", name: "Jamais", locale: "fr"))
    )
    seen = ProjectHolder.create!(
      project: @design, position: 2,
      contact: @hub.contacts.create!(kind: "person", first_name: "Déjà", last_name: "Vu",
                                     member: Member.create!(email: "vu@example.com", name: "Vu", locale: "fr",
                                                            last_seen_at: 2.days.ago))
    )

    assert_equal :no_account, without_account.portal_freshness
    assert_equal :never_seen, never.portal_freshness
    assert_equal :seen, seen.portal_freshness

    ouvrir_la_conception!
    assert_select "[data-testid=holder-freshness-no-account-#{without_account.id}]", 1
    assert_select "[data-testid=holder-freshness-never-#{never.id}]", 1
    assert_select "[data-testid=holder-freshness-seen-#{seen.id}]", 1
  end

  # ── ISC-1124 : la fiche s'ouvre pour un membre du projet, et pour lui seul ─
  test "un membre du projet ouvre la fiche de son porteur" do
    get project_holder_contact_path(@design, @holder)
    assert_response :success
    assert_select "[data-testid=holder-contact-modal]", 1
    assert_select "[data-testid=holder-contact-email] a[href=?]", "mailto:camille@example.com"
    assert_select "[data-testid=holder-contact-edit][href=?]",
                  edit_project_holder_contact_path(@design, @holder)
  end

  test "un non-membre d'un projet invite_only tombe en 404, en lecture comme en écriture" do
    intruder = User.create!(email_address: "intrus-1179@terranova.test",
                          password: "password-intrus-1179", full_name: "Intrus")
    Membership.create!(user: intruder, hub: @hub, role: "member")
    sign_in_as intruder
    post switch_hub_path(@hub)

    get project_holder_contact_path(@design, @holder)
    assert_response :not_found
    get edit_project_holder_contact_path(@design, @holder)
    assert_response :not_found

    patch project_holder_contact_path(@design, @holder), params: { contact: { email: "vole@example.com" } }
    assert_response :not_found
    assert_equal "camille@example.com", @contact.reload.email
  end

  test "un design d'un autre hub tombe en 404 avant d'atteindre le moindre contact" do
    elsewhere = Project.create!(hub: hubs(:catalunya), name: "Secret", kind: "design",
                               creator: users(:two), access: "all_access")
    contact_elsewhere = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Marta", last_name: "Pons",
                                                         email: "marta@example.cat")
    bearer_elsewhere = ProjectHolder.create!(project: elsewhere, contact: contact_elsewhere, position: 0)

    get project_holder_contact_path(elsewhere, bearer_elsewhere)
    assert_response :not_found
    patch project_holder_contact_path(elsewhere, bearer_elsewhere), params: { contact: { email: "vole@example.com" } }
    assert_response :not_found
    assert_equal "marta@example.cat", contact_elsewhere.reload.email
  end

  # LA GARDE TIENT AU PORTEUR RÉSOLU DEPUIS `@design`. Le porteur d'un AUTRE
  # projet, glissé dans l'URL d'un projet où je suis membre, ne se résout pas.
  test "le porteur d'un autre projet ne se résout pas depuis mon projet" do
    other = Project.create!(hub: @hub, name: "Jardin voisin", kind: "design",
                            creator: @designer, access: "invite_only")
    neighbour = ProjectHolder.create!(
      project: other, position: 0,
      contact: @hub.contacts.create!(kind: "person", first_name: "Voisin", last_name: "Discret",
                                     email: "voisin@example.com")
    )

    get project_holder_contact_path(@design, neighbour)
    assert_response :not_found
    patch project_holder_contact_path(@design, neighbour), params: { contact: { email: "vole@example.com" } }
    assert_response :not_found
    assert_equal "voisin@example.com", neighbour.contact.reload.email
  end

  # ── ISC-1125 : TOUS les champs, sans le grant `contacto` ──────────────────
  test "un membre du projet sans grant contacto met à jour tous les champs de la fiche" do
    organisation = @hub.contacts.create!(kind: "organisation", organisation_name: "Natagora")

    assert_not InterfaceGrant.exists?(user: @designeuse, hub: @hub, interface: "contacto")

    patch project_holder_contact_path(@design, @holder), params: {
      contact: {
        first_name: "Camille", last_name: "Dupont-Leroy", email: "camille.leroy@example.com",
        phone: "0471 99 88 77", kind: "person", organisation_name: "Les Quatre Sources",
        region: "Namur", linkedin_url: "https://www.linkedin.com/in/camille",
        tag_list: "client, jardin-foret",
        organisation_ids: [ organisation.id ],
        new_organisation_names: "Jardins de Wallonie"
      }
    }
    # Le repli SANS Turbo rentre sur la page de l'outil — on travaillait dans le
    # projet, pas dans une lentille. Aucun refus de rôle au passage.
    assert_response :see_other
    assert_nil flash[:alert]

    @contact.reload
    assert_equal "Dupont-Leroy", @contact.last_name
    assert_equal "camille.leroy@example.com", @contact.email
    assert_equal "0471 99 88 77", @contact.phone
    assert_equal "Les Quatre Sources", @contact.organisation_name
    assert_equal "Namur", @contact.region
    assert_equal "https://www.linkedin.com/in/camille", @contact.linkedin_url
    assert_equal %w[client jardin-foret], @contact.tags.order(:name).pluck(:name)
    assert_equal [ "Jardins de Wallonie", "Natagora" ],
                 @contact.linked_organisations.order(:organisation_name).pluck(:organisation_name)
  end

  test "la mise à jour rafraîchit la carte ET la fiche, sans recharger la page" do
    patch project_holder_contact_path(@design, @holder),
          params: { contact: { first_name: "Camille", last_name: "Dupont", email: "corrige@example.com" } },
          headers: { "Accept" => "text/vnd.turbo-stream.html" }
    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type

    assert_match %r{<turbo-stream action="replace" target="holder_card_#{@holder.id}">}, response.body
    assert_match %r{<turbo-stream action="replace" target="holder_contact_modal">}, response.body
    assert_match "mailto:corrige@example.com", response.body
  end

  # ── ISC-1126 : la liste blanche et les associations ne sont pas recopiées ──
  test "le contrôleur de la fiche ne définit ni sa liste de champs ni sa persistance d'associations" do
    private = Projects::HolderContactsController.private_instance_methods(false)
    assert_not_includes private, :contact_params,
                        "la lecture des paramètres est recopiée — elle doit venir du concern partagé"
    assert_not_includes private, :sync_associations!,
                        "la persistance des associations est recopiée — elle doit venir du concern partagé"
    assert_not_includes private, :linkable_organisations

    # Les DEUX surfaces montent le même concern : la conception directement,
    # Contacto par `ContactsManageable` (qui le déclare en dépendance de concern
    # — d'où la vérification sur le CONTRÔLEUR, seul endroit où les ancêtres
    # sont réellement montés).
    assert Projects::HolderContactsController.include?(ContactAttributesWritable)
    assert Contacto::ContactsController.include?(ContactAttributesWritable),
           "Contacto doit lire la MÊME source que la conception"

    # Un seul exemplaire de la liste blanche, et le nouveau contrôleur n'en
    # définit pas un second.
    assert_not Projects::HolderContactsController.const_defined?(:CONTACT_FIELDS, false)
    assert_not Projects::HolderContactsController.const_defined?(:COORDINATE_FIELDS, false)
    assert_equal %i[first_name last_name email phone region kind organisation_name notes linkedin_url website_url vat_number
                    internship_invited send_internship_invitation street postal_code city country],
                 ContactAttributesWritable::CONTACT_FIELDS
  end

  # LES CONSTANTES ONT DÉMÉNAGÉ POUR DE BON, et ce test est là pour que le
  # prochain lecteur ne le découvre pas en production. `ActiveSupport::Concern`
  # enregistre un concern inclus dans un concern comme une DÉPENDANCE : les
  # méthodes arrivent bien sur la classe finale, mais `ContactAttributesWritable`
  # n'entre jamais dans les ancêtres de `ContactsManageable`. L'ancien chemin de
  # constante lève donc `NameError` — il faut nommer le concern qui les porte.
  test "les constantes de champs se nomment sur le concern qui les porte, pas sur ContactsManageable" do
    assert_not ContactsManageable.ancestors.include?(ContactAttributesWritable),
               "un concern inclus dans un concern est une dépendance, pas un ancêtre"
    assert_raises(NameError) { ContactsManageable::CONTACT_FIELDS }
    assert_raises(NameError) { ContactsManageable::COORDINATE_FIELDS }

    # Et la seule surface qui les nommait de l'extérieur suit la source unique.
    assert_equal %i[first_name last_name email phone region],
                 ContactAttributesWritable::COORDINATE_FIELDS
  end

  # ── ISC-1127 : un Lecteur voit, il n'enregistre pas ───────────────────────
  test "un Lecteur de la conception voit la fiche et ne peut pas l'enregistrer" do
    grant!(@designeuse, "conceptio", hub: @hub) # le rôle vit dans l'éditeur, qui l'exige encore
    patch conception_role_path, params: { design_id: @design.id, role: "reader" }

    get project_holder_contact_path(@design, @holder)
    assert_response :success

    before = @contact.reload.attributes
    patch project_holder_contact_path(@design, @holder),
          params: { contact: { first_name: "Forcé", last_name: "Par un lecteur", email: "lecteur@example.com" } }
    assert_response :see_other
    assert_equal before, @contact.reload.attributes
    assert_equal I18n.t("conceptio.editor.roles.read_only"), flash[:alert]
  end

  # ── ISC-1128 : l'Event de spine, avec sa source et ses champs ─────────────
  test "une mise à jour écrit un Event sur la spine du contact, avec sa source" do
    assert_difference -> { Event.where(action: "updated").count }, 1 do
      patch project_holder_contact_path(@design, @holder),
            params: { contact: { first_name: "Camille", last_name: "Dupont", email: "nouvelle@example.com" } }
    end

    event = @contact.reload.recording_for_spine.events.order(:id).last
    assert_equal @designeuse, event.actor
    assert_equal "conceptio.holder", event.details["source"]
    assert_equal [ "email" ], event.details["fields"]
  end

  test "aucun Event n'est écrit quand rien ne change" do
    assert_no_difference -> { Event.where(action: "updated").count } do
      patch project_holder_contact_path(@design, @holder),
            params: { contact: { first_name: @contact.first_name, last_name: @contact.last_name,
                                 email: @contact.email, phone: @contact.phone } }
    end
    assert_response :see_other
  end

  # Une saisie qui ne diffère que par des espaces est nettoyée au modèle
  # (#1176) : après enregistrement, RIEN n'a bougé — et l'activité de la fiche
  # ne doit pas se remplir d'événements sans contenu.
  test "une correction qui ne change que des espaces n'écrit aucun Event" do
    assert_no_difference -> { Event.where(action: "updated").count } do
      patch project_holder_contact_path(@design, @holder),
            params: { contact: { first_name: "  Camille  ", last_name: "Dupont", email: @contact.email } }
    end
    assert_equal "Camille", @contact.reload.first_name
  end
end
