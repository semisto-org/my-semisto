require "test_helper"

class PasswordsControllerTest < ActionDispatch::IntegrationTest
  setup { @user = User.take }

  test "new" do
    get new_password_path
    assert_response :success
  end

  test "create" do
    post passwords_path, params: { email_address: @user.email_address }
    assert_enqueued_email_with PasswordsMailer, :reset, args: [ @user ]
    assert_redirected_to new_session_path

    follow_redirect!
    assert_notice "réinitialisation envoyées"
  end

  test "create for an unknown user redirects but sends no mail" do
    post passwords_path, params: { email_address: "missing-user@example.com" }
    assert_enqueued_emails 0
    assert_redirected_to new_session_path

    follow_redirect!
    assert_notice "réinitialisation envoyées"
  end

  test "edit" do
    get edit_password_path(@user.password_reset_token)
    assert_response :success
  end

  test "edit with invalid password reset token" do
    get edit_password_path("invalid token")
    assert_redirected_to new_password_path

    follow_redirect!
    assert_notice "invalide ou a expiré"
  end

  test "update" do
    assert_changes -> { @user.reload.password_digest } do
      put password_path(@user.password_reset_token), params: { password: "new", password_confirmation: "new" }
      assert_redirected_to %r{/session/new\?.*with=password}
    end

    follow_redirect!
    assert_notice "réinitialisé"
  end

  test "update with non matching passwords" do
    token = @user.password_reset_token
    assert_no_changes -> { @user.reload.password_digest } do
      put password_path(token), params: { password: "no", password_confirmation: "match" }
      assert_redirected_to edit_password_path(token)
    end

    follow_redirect!
    assert_notice "ne correspondent pas"
  end

  # #1187 — le reset SELF-SERVICE garde sa fenêtre courte : ici la personne vient
  # de cliquer « mot de passe oublié », elle est devant son écran. Seuls les liens
  # envoyés parce qu'un AUTRE a agi (invitation, lien de connexion posé par un
  # admin) montent à 10 jours.
  test "le lien de reset self-service expire toujours au bout de 15 minutes" do
    token = @user.password_reset_token
    travel 16.minutes
    get edit_password_path(token)
    assert_redirected_to new_password_path
  end

  test "un lien de reset self-service tient encore à 14 minutes" do
    token = @user.password_reset_token
    travel 14.minutes
    get edit_password_path(token)
    assert_response :success
  end

  # ── #1206 — les trois écrans portent la coquille de l'écran de connexion ─────
  #
  # Ce qu'on épingle ici est la STRUCTURE, pas l'habillage : la carte existe, et
  # le geste de l'écran (formulaire ou bouton) vit DEDANS. Un écran repassé au
  # gabarit d'échafaudage Rails — `h1` nu, champs habillés à la main, pas de
  # cadre — repasse au rouge ici, ce qui est exactement le retour en arrière que
  # cette issue interdit.
  #
  # C10 : la carte blanche est devenue la colonne de la maquette
  # ActivationCompte, sans cadre ; elle se reconnaît à son `data-testid`, que
  # seule la coquille `passwords/_screen` pose.
  CARTE = "[data-testid=ecran-compte]".freeze

  test "l'écran « mot de passe oublié » porte la carte, et son formulaire est dedans" do
    get new_password_path
    assert_select CARTE, 1
    assert_select "#{CARTE} form[action=?]", passwords_path
    assert_select "#{CARTE} label.form-label"
    assert_select "#{CARTE} input.input[type=email]"
    assert_select "input[autofocus][aria-describedby]", 0, "sans message, le champ ne renvoie à rien"
    assert_select "h1", I18n.t("ui.forgot_your_password")
    assert_select "a[href=?]", new_session_path, { count: 1 }, "l'écran offre un retour vers la connexion (ISC-1231)"
    assert_no_scaffolding
  end

  test "l'écran « modifier ton mot de passe » porte la carte, et son formulaire est dedans" do
    get edit_password_path(@user.password_reset_token)
    assert_select CARTE, 1
    assert_select "#{CARTE} form" do
      assert_select "label.form-label", 3
      assert_select "input.input[type=password]", 2
      assert_select "input.input[type=email][readonly][autocomplete=username]:not([name])", 1
    end
    assert_select "h1", I18n.t("ui.update_your_password")
    assert_select "[data-testid=aide-compte]", /15 minutes/
    assert_no_scaffolding
  end

  test "l'écran « ce lien a expiré » porte la carte, et son bouton est dedans" do
    jeton = @user.invitation_token
    # Dans le fuseau du hub, comme le modèle : `travel` ajoute 10 jours de
    # 24 h, si bien qu'à moins de 10 jours du passage à l'heure d'hiver le
    # lien restait valide une heure de plus et le test rougissait.
    travel_to Time.zone.now + User::INVITATION_TOKEN_EXPIRES_IN + 1.minute

    get edit_password_path(jeton)
    assert_response :success
    assert_select CARTE, 1
    assert_select "#{CARTE} button[autofocus][data-testid=resend-invitation][aria-describedby=invitation_expiree_explication]", 1
    assert_select "p#invitation_expiree_explication", /#{Regexp.escape(@user.email_address)}/
    assert_select "#{CARTE} form[method=post][action=?]", resend_password_path(jeton)
    assert_select "h1", I18n.t("ui.invitation_expired_title")
    assert_select "a[href=?]", new_session_path, { count: 1 }, "l'écran offre un retour vers la connexion (ISC-1231)"
    assert_no_scaffolding
  end

  # Le message reste DANS la carte et n'y paraît qu'une fois (ISC-1230) : les
  # trois vues posent `content_for :message_in_view`, le layout se tait.
  test "un message ne paraît qu'UNE fois sur l'écran « mot de passe oublié »" do
    get edit_password_path("jeton illisible")
    follow_redirect!
    assert_select "#alert", 1
    assert_select "#{CARTE} #alert", 1
    # Le champ qui prend le focus fait lire le message avec lui.
    assert_select "input[name=email_address][autofocus][aria-describedby=alert]", 1
  end

  test "un message ne paraît qu'UNE fois sur l'écran « modifier ton mot de passe »" do
    token = @user.password_reset_token
    put password_path(token), params: { password: "no", password_confirmation: "match" }
    follow_redirect!
    assert_select "#alert", 1
    assert_select "#{CARTE} #alert", 1
    assert_select "input[name=password][autofocus][aria-describedby=?]", "alert conseil_mot_de_passe", 1
  end

  # ── C10 : l'activation, d'après la maquette ActivationCompte ────────────────
  test "un lien d'invitation valide accueille par le prénom et active le compte" do
    get edit_password_path(@user.invitation_token)
    assert_response :success
    @user.update_columns(first_name: "Léa")
    get edit_password_path(@user.invitation_token)
    assert_select "h1", "Bonjour Léa !"
    assert_select "#{CARTE} [data-testid=adresse-compte][value=?]", @user.email_address
    assert_select "#{CARTE} button[type=submit]", /#{I18n.t("ui.compte.activer")}/
    assert_select "[data-testid=aide-compte]", /10 jours/
    assert_select "input[aria-describedby=conseil_mot_de_passe]"
    assert_select "#conseil_mot_de_passe"
  end

  test "sans prénom, l'accueil ne recopie pas le nom complet" do
    @user.update_columns(first_name: nil)
    get edit_password_path(@user.invitation_token)
    assert_select "h1", "Bonjour !"
  end

  test "l'adresse montrée n'est pas lue : seul le mot de passe change" do
    token = @user.invitation_token
    adresse = @user.email_address
    put password_path(token), params: { email_address: "autre@exemple.org", password: "une phrase solide", password_confirmation: "une phrase solide" }
    assert_redirected_to %r{/session/new\?.*with=password}
    assert_equal adresse, @user.reload.email_address
    assert @user.authenticate("une phrase solide")
  end

  test "les écrans du compte n'ont ni barre de l'app ni message flottant" do
    get new_password_path
    assert_select "#shell_messages", 0
    assert_select "footer.tn-my-bar", 0
    assert_select "header[data-tn-entete]", 0
  end

  private
    def assert_notice(text)
      assert_select "div", /#{text}/
    end

    # Plus une seule chaîne Tailwind recopiée à la main dans ces vues
    # (ISC-1228) : les champs prennent `.input`, les libellés `.form-label`.
    def assert_no_scaffolding
      assert_select "input.border-gray-400, input.shadow-sm", 0,
                    "les champs habillés à la main sont partis au profit de `.input`"
    end
end
