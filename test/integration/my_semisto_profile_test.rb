require "test_helper"

# ISC-278/279 — écran « Mon Profil » du portail : lecture (auth requise), mise à
# jour classique des champs profil (bio, e-mail unique, téléphone, ville +
# coordonnées, compétences, avatar), toggle annuaire persisté immédiatement.
class MySemistoProfileTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    MySemisto::AuthThrottle.reset!
    @member   = members(:one_member) # one@example.com
    @other    = members(:two_member) # two@example.com
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def sign_in_portal(member = @member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  # ── Lecture ──────────────────────────────────────────────────────────────────
  test "an authenticated member sees the profile form" do
    sign_in_portal
    get "/my/profile", params: { ancienne: 1 }
    assert_response :success
    assert_select "[data-testid=profile-form]"
    assert_select "[data-testid=visibility-toggle]"
    assert_match I18n.t("my_semisto.profile.title"), response.body
  end

  # Retour Michael 2026-07-11 — email EN CLAIR : le champ email du profil est
  # encadré de commentaires <!--email_off--> (anti-obfuscation Cloudflare).
  test "the profile wraps the email field in Cloudflare email_off comments" do
    sign_in_portal
    get "/my/profile", params: { ancienne: 1 }
    assert_response :success
    assert_match(/<!--email_off-->.*#{Regexp.escape(@member.email)}.*<!--\/email_off-->/m, response.body)
  end

  test "an unauthenticated visitor is redirected to the portal login" do
    get "/my/profile", params: { ancienne: 1 }
    assert_redirected_to "/my/login"
    patch "/my/profile", params: { member: { bio: "x" } }
    assert_redirected_to "/my/login"
    patch "/my/profile/visibility", params: { visible_in_directory: true }
    assert_redirected_to "/my/login"
  end

  # ── Mise à jour des champs ─────────────────────────────────────────────────────
  test "a member updates their text fields" do
    sign_in_portal
    patch "/my/profile", params: { member: {
      bio: "Passionnée de forêts comestibles.", phone: "+32 498 11 22 33",
      city: "Namur", linkedin_url: "https://www.linkedin.com/in/jeanne"
    } }
    assert_redirected_to "/my/profile"
    @member.reload
    assert_equal "<p>Passionnée de forêts comestibles.</p>", @member.bio
    assert_equal "+32 498 11 22 33", @member.phone
    assert_equal "Namur", @member.city
    assert_equal "https://www.linkedin.com/in/jeanne", @member.linkedin_url
  end

  # 2026-10-28 — prénom et nom éditables (Michael).
  test "the profile shows first and last name fields, prefilled" do
    users(:one).update!(first_name: "Jeanne", last_name: "Dupont")
    sign_in_portal
    get "/my/profile", params: { ancienne: 1 }
    assert_select "input[name='member[first_name]'][value=Jeanne]"
    assert_select "input[name='member[last_name]'][value=Dupont]"
  end

  test "a member renames themselves and their account follows" do
    sign_in_portal
    patch "/my/profile", params: { member: { first_name: " Jeanne ", last_name: "de la  Fontaine" } }
    assert_redirected_to "/my/profile"
    assert_equal "Jeanne de la Fontaine", @member.reload.name
    user = users(:one).reload
    assert_equal "Jeanne", user.first_name
    assert_equal "de la Fontaine", user.last_name
    assert_equal "Jeanne", user.display_name
  end

  test "a member without an account gets their name split from the single field" do
    member = Member.create!(email: "solo@example.com", name: "Marie Claire Durand")
    MemberEnrollment.ensure_for!(member, hubs(:wallonie).id)
    assert_equal [ "Marie", "Claire Durand" ], [ member.first_name, member.last_name ]

    sign_in_portal(member)
    patch "/my/profile", params: { member: { first_name: "Marie-Claire", last_name: "Durand" } }
    assert_redirected_to "/my/profile"
    assert_equal "Marie-Claire Durand", member.reload.name
  end

  test "the first name is required" do
    sign_in_portal
    patch "/my/profile", params: { member: { first_name: "  ", last_name: "Dupont" } }
    assert_response :unprocessable_entity
    assert_match "Prénom", response.body
    assert_equal "One", @member.reload.name
  end

  test "an update without name fields leaves the name alone" do
    sign_in_portal
    patch "/my/profile", params: { member: { phone: "+32 1" } }
    assert_equal "One", @member.reload.name
  end

  # 2026-10-28 — la bio en éditeur gras/italique.
  test "the bio field is a bold/italic-only rich editor" do
    @member.update_column(:bio, "Ligne un\nligne deux\n\nDeuxième paragraphe")
    sign_in_portal
    get "/my/profile", params: { ancienne: 1 }
    assert_select "lexxy-editor[data-testid=profile-bio][name='member[bio]']"
    assert_select "lexxy-toolbar [data-command]", count: 2
    assert_select "lexxy-toolbar [data-command=bold]"
    assert_select "lexxy-toolbar [data-command=italic]"
    assert_select "textarea[name='member[bio]']", count: 0
    assert_includes response.body, ERB::Util.html_escape("<p>Ligne un<br>ligne deux</p><p>Deuxième paragraphe</p>")
  end

  test "the bio keeps only bold and italic" do
    sign_in_portal
    patch "/my/profile", params: { member: {
      bio: '<h2>Titre</h2><p><b><strong>Gras</strong></b> et <i><em>italique</em></i> <a href="https://x.test">lien</a></p><ul><li>un</li></ul><script>alert(1)</script>'
    } }
    assert_redirected_to "/my/profile"
    assert_equal "<p>Titre</p><p><b><strong>Gras</strong></b> et <i><em>italique</em></i> lien</p><p>un</p>alert(1)",
                 @member.reload.bio.delete("\n")
  end

  test "an empty editor saves an empty bio" do
    @member.update!(bio: "Avant")
    sign_in_portal
    patch "/my/profile", params: { member: { bio: "<p><br></p>" } }
    assert_equal "", @member.reload.bio
  end

  test "expertise is stored as a cleaned, de-duplicated array" do
    sign_in_portal
    patch "/my/profile", params: { member: { expertise: [ "greffe", "permaculture", " greffe ", "" ] } }
    assert_redirected_to "/my/profile"
    assert_equal %w[greffe permaculture], @member.reload.expertise
  end

  test "an empty expertise submission clears the tags" do
    @member.update!(expertise: %w[design])
    sign_in_portal
    patch "/my/profile", params: { member: { bio: "Sans tags" } }
    assert_equal [], @member.reload.expertise
  end

  test "latitude and longitude are persisted from the geocode hidden fields" do
    sign_in_portal
    patch "/my/profile", params: { member: { city: "Namur", latitude: "50.4674", longitude: "4.8720" } }
    assert_redirected_to "/my/profile"
    @member.reload
    assert_in_delta 50.4674, @member.latitude.to_f, 0.0001
    assert_in_delta 4.8720,  @member.longitude.to_f, 0.0001
  end

  test "out-of-range coordinates are rejected with 422" do
    sign_in_portal
    patch "/my/profile", params: { member: { latitude: "120.0", longitude: "4.87" } }
    assert_response :unprocessable_entity
    assert_nil @member.reload.latitude
  end

  # ── Avatar ─────────────────────────────────────────────────────────────────────
  test "an avatar is attached on update and purged on delete" do
    sign_in_portal
    assert_not @member.avatar_image.attached?
    patch "/my/profile", params: { member: { avatar_image: fixture_file_upload("avatar.png", "image/png") } }
    assert_redirected_to "/my/profile"
    assert @member.reload.avatar_image.attached?

    perform_enqueued_jobs { delete "/my/profile/avatar" }
    assert_redirected_to "/my/profile"
    assert_not @member.reload.avatar_image.attached?
  end

  # ── E-mail = identifiant de login unique ───────────────────────────────────────
  test "changing the email to a free address succeeds and normalizes it" do
    sign_in_portal
    patch "/my/profile", params: { member: { email: "Jeanne.Nouvelle@Example.com" } }
    assert_redirected_to "/my/profile"
    assert_equal "jeanne.nouvelle@example.com", @member.reload.email
  end

  test "an email already taken is refused with a clear 422 message" do
    sign_in_portal
    patch "/my/profile", params: { member: { email: @other.email } }
    assert_response :unprocessable_entity
    assert_match CGI.escapeHTML(I18n.t("my_semisto.profile.email_taken")), response.body
    assert_equal "one@example.com", @member.reload.email
  end

  # ── Toggle annuaire (ISC-279) ──────────────────────────────────────────────────
  test "the visibility toggle persists immediately without touching other fields" do
    @member.update!(bio: "Inchangée", visible_in_directory: false)
    sign_in_portal

    patch "/my/profile/visibility", params: { visible_in_directory: true }
    assert_response :no_content
    assert @member.reload.visible_in_directory
    assert_equal "<p>Inchangée</p>", @member.bio

    patch "/my/profile/visibility", params: { visible_in_directory: false }
    assert_response :no_content
    assert_not @member.reload.visible_in_directory
  end
end
