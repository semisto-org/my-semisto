require "test_helper"

# 2026-10-27 (Michael) : les stagiaires du Design Labs : la case sur la fiche
# contact, la section « Stage » du profil My Semisto (localisation obligatoire),
# l'onglet « Stagiaires » de Design Labs, et l'annonce de Nova dans #pole-bureau.
class InternshipsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    MySemisto::AuthThrottle.reset!
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "contacto")

    @contact = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Stagiaire",
                                     email: "lea.stagiaire@example.org", phone: "+32 470 12 34 56")
    @design_labs = Project.create!(hub: @hub, name: "Design Labs", kind: "circle", creator: @user, access: "invite_only")
    @office_pole = @design_labs.install_tool!(kind: "campfire", name: "pole-bureau", creator: @user).root_recording.recordable
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def sign_in_app
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def sign_in_portal(member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  def invitee!(contact = @contact)
    contact.update!(internship_invited: true)
    contact.member
  end

  def locate!(member, city: "Namur")
    member.update!(city: city, latitude: 50.4669, longitude: 4.8675)
  end

  # ── La case, sur la fiche contact ─────────────────────────────────────────
  test "cocher la case depuis Contacto relie le contact à un membre, créé par son e-mail" do
    sign_in_app
    get edit_contacto_contact_path(@contact, ancienne: 1)
    assert_select "[data-testid=contact-internship-invited]"

    assert_difference -> { Member.count }, 1 do
      patch contacto_contact_path(@contact), params: { contact: { internship_invited: "1" } }
    end
    @contact.reload
    assert @contact.internship_invited?
    assert_equal "lea.stagiaire@example.org", @contact.member.email
    assert @contact.member.internship_invited?
    assert @contact.member.portal_reachable?, "l'invitation ouvre le portail, sinon la personne n'a pas où répondre"

    get "/api/v1/my/contacts/#{@contact.id}"
    assert_match "pas encore disponible", response.body
  end

  test "l'e-mail d'invitation ne part que si on coche la seconde case" do
    sign_in_app
    assert_no_enqueued_emails do
      patch contacto_contact_path(@contact), params: { contact: { internship_invited: "1", send_internship_invitation: "0" } }
    end
    assert @contact.reload.internship_invited?

    assert_enqueued_email_with MySemistoMailer, :internship_invitation, args: [ @contact ] do
      patch contacto_contact_path(@contact), params: { contact: { internship_invited: "1", send_internship_invitation: "1" } }
    end
  end

  test "l'e-mail d'invitation porte le texte de Michael et un bouton qui ouvre le profil" do
    invitee!
    mail = MySemistoMailer.internship_invitation(@contact)
    assert_equal [ "lea.stagiaire@example.org" ], mail.to
    assert_equal "Un stage au Design Labs de Semisto ?", mail.subject
    body = mail.html_part.body.decoded
    assert_includes body, "Bonjour Léa,"
    assert_includes body, "participer à la dynamique du Design Labs"
    assert_includes body, "Ouvrir mon profil My Semisto"
    assert_includes body, CGI.escapeHTML("redirect=%2Fprofile")

    # Le bouton connecte la personne et l'amène sur son profil.
    token = Rack::Utils.parse_query(URI(mail.text_part.body.decoded[%r{https?://\S+}]).query)["token"]
    get "/my/auth/verify", params: { token: token, redirect: "/profile" }
    assert_redirected_to "/my/profile"
  end

  test "le bouton de l'invitation reste valable 7 jours, pas 3" do
    invitee!
    mail = MySemistoMailer.internship_invitation(@contact)
    assert_includes mail.text_part.body.decoded, "valable 7 jours"
    token = Rack::Utils.parse_query(URI(mail.text_part.body.decoded[%r{https?://\S+}]).query)["token"]
    travel 6.days do
      assert_equal @contact.member, MySemisto::Token.verify(token)
    end
    travel 8.days do
      assert_nil MySemisto::Token.verify(token)
    end
  end

  test "une copie part à l'adresse de supervision, sans lien de connexion" do
    invitee!
    ENV["MAIL_BCC_ALL"] = "hello@semisto.org"
    assert_enqueued_emails 2 do
      @contact.update!(send_internship_invitation: true)
    end

    original = MySemistoMailer.internship_invitation(@contact)
    assert_empty Array(original.bcc), "le lien de connexion ne part jamais en CCI"

    copy = MySemistoMailer.internship_invitation(@contact, copy: true)
    assert_equal [ "hello@semisto.org" ], copy.to
    assert_equal "[Copie] Un stage au Design Labs de Semisto ? (Léa Stagiaire)", copy.subject
    body = copy.html_part.body.decoded
    assert_includes body, "lea.stagiaire@example.org"
    assert_includes body, "participer à la dynamique du Design Labs"
    assert_not_includes body, "token="
    assert_not_includes copy.text_part.body.decoded, "token="
  ensure
    ENV.delete("MAIL_BCC_ALL")
  end

  test "sans adresse de supervision, pas de copie" do
    invitee!
    assert_enqueued_emails 1 do
      @contact.update!(send_internship_invitation: true)
    end
  end

  test "sans invitation, la seconde case seule n'envoie rien" do
    assert_no_enqueued_emails { @contact.update!(send_internship_invitation: true) }
  end

  test "l'invitation exige une personne avec une adresse e-mail" do
    without_email = @hub.contacts.create!(kind: "person", first_name: "Sans", last_name: "Adresse")
    assert_not without_email.update(internship_invited: true)
    assert without_email.errors.of_kind?(:internship_invited, :email_required)

    org = @hub.contacts.create!(kind: "organisation", organisation_name: "Asbl X", email: "x@example.org")
    assert_not org.update(internship_invited: true)
    assert org.errors.of_kind?(:internship_invited, :person_only)
  end

  test "un membre déjà relié à une autre fiche du hub est refusé (doublon)" do
    member = Member.for_email!("lea.stagiaire@example.org")
    @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Doublon", member: member)
    assert_not @contact.update(internship_invited: true)
    assert @contact.errors.of_kind?(:internship_invited, :member_taken)
  end

  # ── Le profil My Semisto ─────────────────────────────────────────────────
  test "une personne invitée, non membre de l'ASBL, entre au portail et voit la section Stage" do
    member = invitee!
    assert_not member.asbl_member?
    sign_in_portal(member)
    get "/my/profile", params: { ancienne: 1 }
    assert_response :success
    assert_select "[data-testid=internship-card]"
    assert_select "[data-testid=internship-location-missing]"
  end

  test "une personne non invitée ne voit pas la section et ne peut pas l'activer" do
    member = members(:one_member)
    sign_in_portal(member)
    get "/my/profile", params: { ancienne: 1 }
    assert_select "[data-testid=internship-card]", count: 0

    patch "/my/profile/internship", params: { available: true }
    assert_response :forbidden
    assert_not member.reload.internship_available?
  end

  test "sans localisation, la disponibilité est refusée et le refus le dit" do
    member = invitee!
    sign_in_portal(member)
    patch "/my/profile/internship", params: { available: true }
    assert_redirected_to "/my/profile"
    assert_not member.reload.internship_available?
    assert_match "indique ta ville", flash[:alert]
    assert_no_enqueued_jobs only: InternshipAnnouncementJob
  end

  test "activer sa disponibilité la date et prévient #pole-bureau par Nova" do
    member = invitee!
    locate!(member)
    sign_in_portal(member)

    assert_enqueued_with(job: InternshipAnnouncementJob) do
      patch "/my/profile/internship", params: { available: true }
    end
    member.reload
    assert member.internship_available?
    assert_not_nil member.internship_available_since

    perform_enqueued_jobs only: InternshipAnnouncementJob
    line = @office_pole.lines.order(:id).last
    assert_equal User.nova, line.creator
    assert_includes line.rich_body.to_s, "Namur"
    assert_includes line.rich_body.to_s, "/conceptio/interns"

    get "/my/profile", params: { ancienne: 1 }
    assert_select "[data-testid=internship-status]", text: /disponible pour un stage depuis/

    # Retirer sa disponibilité ne réveille personne.
    assert_no_enqueued_jobs only: InternshipAnnouncementJob do
      patch "/my/profile/internship", params: { available: false }
    end
    assert_not member.reload.internship_available?
    assert_nil member.internship_available_since
  end

  test "on ne vide pas sa localisation tant qu'on est disponible" do
    member = invitee!
    locate!(member)
    member.update!(internship_available: true)
    assert_not member.update(city: "", latitude: nil, longitude: nil)
    assert member.errors.of_kind?(:base, :internship_location_required)
  end

  test "sans salon pole-bureau, l'annonce va au premier salon du projet maison du pôle design" do
    @office_pole.recording.tool_instance.update!(name: "général")
    pole = @hub.poles.find_by(canonical_key: "design_lab") || @hub.poles.create!(canonical_key: "design_lab", label: "Design Lab")
    @design_labs.update!(pole: pole)
    member = invitee!
    locate!(member)
    member.update!(internship_available: true)
    assert_difference -> { CampfireLine.where(creator: User.nova).count }, 1 do
      InternshipAnnouncement.deliver!(member)
    end
  end

  # ── L'onglet « Stagiaires » de Design Labs ───────────────────────────────
  test "Design Labs liste les stagiaires disponibles, leur carte, leurs coordonnées et présentation" do
    member = invitee!
    locate!(member)
    member.update!(bio: "Étudiante en agroécologie, passionnée de jardins-forêts.", internship_available: true)
    expected = @hub.contacts.create!(kind: "person", first_name: "Tom", last_name: "Attente", email: "tom@example.org")
    invitee!(expected)
    elsewhere = Hub.create!(name: "Autre hub", slug: "autre-hub-stages")
    other = elsewhere.contacts.create!(kind: "person", first_name: "Zoé", last_name: "Ailleurs", email: "zoe@example.org")
    invitee!(other).then { |m| locate!(m) && m.update!(internship_available: true) }

    sign_in_app
    get conceptio_interns_path
    assert_response :success
    assert_select "[data-testid=conceptio-tab-interns]"
    assert_select "[data-testid=interns-map]"
    assert_select "[data-testid=intern-card]", count: 1
    body = css_select("[data-testid=interns-list]").text
    assert_includes body, "Namur"
    assert_includes body, "lea.stagiaire@example.org"
    assert_includes body, "+32 470 12 34 56"
    assert_includes body, "agroécologie"
    assert_select "[data-testid=interns-waiting]", text: /Tom/
    assert_not_includes response.body, "Zoé", "un autre hub ne fuit pas"
  end

  def pins
    JSON.parse(css_select("script[data-interns-map-target=data]").first.text)
  end

  def municipality!(name, lat, lng)
    CommunePosition.create!(key: CommunePosition.key_of(name), name: name, latitude: lat, longitude: lng, geocoded_at: Time.current)
  end

  test "la carte des stagiaires place chacun au point de sa commune : aucune coordonnée précise dans la page" do
    municipality!("Namur", 50.4628, 4.8682)
    lea = invitee!
    lea.update!(city: "Rue des Tilleuls 4, Namur", latitude: 50.466912, longitude: 4.867531, internship_available: true)
    tom = invitee!(@hub.contacts.create!(kind: "person", first_name: "Tom", last_name: "Voisin", email: "tom.voisin@example.org"))
    tom.update!(city: "namur", latitude: 50.472345, longitude: 4.873456, internship_available: true)

    sign_in_app
    get conceptio_interns_path
    assert_response :success
    %w[50.466912 4.867531 50.472345 4.873456 50.4669 4.8675 50.4723 4.8734].each do |precise|
      assert_not_includes response.body, precise, "une coordonnée précise part vers le navigateur"
    end
    assert_equal [ [ 50.46, 4.87 ], [ 50.46, 4.87 ] ], pins.map { [ _1["lat"], _1["lng"] ] }, "le point de Namur, pour les deux"
    assert_equal [ "Namur", "namur" ].sort, pins.map { _1["place"] }.sort
    assert pins.none? { _1.key?("city") }, "l'adresse saisie ne part pas dans les épingles"
    assert_select "[data-testid=interns-unplaced]", count: 0
  end

  test "sans point de commune, pas d'épingle, même avec des coordonnées" do
    lea = invitee!
    lea.update!(city: "Nulle-part-sur-Meuse", latitude: 50.466912, longitude: 4.867531, internship_available: true)
    sign_in_app
    get conceptio_interns_path
    assert_select "[data-testid=intern-card]", count: 1
    assert_equal [], pins
    assert_not_includes response.body, "50.466912"
    assert_select "[data-testid=interns-unplaced]", text: I18n.t("internships.index.unplaced", count: 1)
  end

  test "sans stagiaire, l'écran explique comment en inviter" do
    sign_in_app
    get conceptio_interns_path
    assert_select "[data-testid=interns-empty]"
  end
end
