require "test_helper"

# #26 — Account & Settings (parité Basecamp 5 : art. 1157 Preferences, 1156
# changement de mot de passe connecté, 1166 sélecteur de langue).
#
# Surface de réglages perso de l'utilisateur connecté : profil (nom, e-mail,
# fuseau), mot de passe (l'actuel requis), langue (locale persistée + UI qui
# bascule), préférence d'affichage (format d'heure). Isolation stricte : il n'y
# a aucun :id dans les routes, donc un user ne peut toucher QUE son propre compte.
class AccountWebTest < ActionDispatch::IntegrationTest
  setup do
    @user  = users(:one)
    @other = users(:two)
  end

  # --- Accès / shell ----------------------------------------------------------

  test "the settings shell requires authentication" do
    get account_path
    assert_redirected_to new_session_path
  end

  test "a signed-in user sees the settings shell with section nav" do
    sign_in_as @user
    get account_path
    assert_response :success
    assert_select "[data-testid=account-nav]"
    assert_select "[data-testid=account-tab-profile]"
    assert_select "[data-testid=account-tab-password]"
    assert_select "[data-testid=account-tab-language]"
    assert_select "[data-testid=account-tab-preferences]"
  end

  test "the My Bar exposes a link to Account and settings" do
    sign_in_as @user
    get root_path
    assert_response :success
    assert_select "[data-testid=my-bar-account][href=?]", account_path
  end

  # --- Profil -----------------------------------------------------------------

  test "a user views and edits their profile name, email and timezone" do
    sign_in_as @user
    get account_path
    assert_response :success
    # #1063 — deux champs plutôt qu'un.
    assert_select "[data-testid=account-first-name]"
    assert_select "[data-testid=account-last-name]"

    patch account_path, params: { user: {
      first_name: "Marcus", last_name: "Webb", email_address: "marcus@example.com", timezone: "Brussels"
    } }
    assert_redirected_to account_path

    @user.reload
    assert_equal "Marcus Webb", @user.full_name
    assert_equal "marcus@example.com", @user.email_address
    assert_equal "Brussels", @user.timezone
  end

  test "profile update rejects an invalid timezone" do
    sign_in_as @user
    patch account_path, params: { user: { timezone: "Middle Earth" } }
    assert_response :unprocessable_entity
    assert_nil @user.reload.timezone
  end

  # --- Mot de passe (connecté) ------------------------------------------------

  test "changing the password requires the current one and keeps the session" do
    sign_in_as @user

    assert_changes -> { @user.reload.password_digest } do
      patch password_account_path, params: { current_password: "password", user: {
        password: "n3w-secret", password_confirmation: "n3w-secret"
      } }
      assert_redirected_to account_path
    end

    # Session preserved: the user is still authenticated after the change.
    get account_path
    assert_response :success

    # The new password actually works (and the old one no longer does).
    assert @user.reload.authenticate("n3w-secret")
    assert_not @user.authenticate("password")
  end

  test "changing the password fails when the current password is wrong" do
    sign_in_as @user
    assert_no_changes -> { @user.reload.password_digest } do
      patch password_account_path, params: { current_password: "wrong", user: {
        password: "n3w-secret", password_confirmation: "n3w-secret"
      } }
      assert_response :unprocessable_entity
    end
  end

  test "changing the password fails when the confirmation does not match" do
    sign_in_as @user
    assert_no_changes -> { @user.reload.password_digest } do
      patch password_account_path, params: { current_password: "password", user: {
        password: "n3w-secret", password_confirmation: "different"
      } }
      assert_response :unprocessable_entity
    end
  end

  test "changing the password rejects a blank new password" do
    sign_in_as @user
    assert_no_changes -> { @user.reload.password_digest } do
      patch password_account_path, params: { current_password: "password", user: {
        password: "", password_confirmation: ""
      } }
      assert_response :unprocessable_entity
    end
  end

  # --- Langue (locale) --------------------------------------------------------

  test "changing the language persists the locale and switches the UI" do
    sign_in_as @user
    assert_equal "fr", @user.reload.locale

    # The shell currently renders in French.
    get account_path
    assert_select "[data-testid=account-tab-profile]", text: "Profil"

    patch language_account_path, params: { user: { locale: "en" } }
    assert_redirected_to language_account_path
    assert_equal "en", @user.reload.locale

    # The very next render is already in English (switch_locale reads the user).
    follow_redirect!
    assert_select "[data-testid=account-tab-profile]", text: "Profile"
  end

  test "an unsupported locale is rejected" do
    sign_in_as @user
    patch language_account_path, params: { user: { locale: "zz" } }
    assert_response :unprocessable_entity
    assert_equal "fr", @user.reload.locale
  end

  # 1166 — Terranova ships French (doctrine « FR livré ») ; English is a secondary
  # locale whose UI namespace (ui.*) is intentionally not fully translated yet.
  # I18n fallbacks MUST be on so a French-only key renders its French string under
  # :en rather than a raw "translation missing" — the language feature stays safe
  # regardless of EN coverage. This locks that invariant.
  test "an untranslated ui key falls back to French under English, never missing" do
    fr = I18n.t("ui.accueil", locale: :fr)
    assert fr.present?, "expected a French string for ui.accueil"
    en = I18n.t("ui.accueil", locale: :en)
    assert_equal fr, en, "ui.accueil should fall back to French under :en"
    assert_no_match(/translation missing/i, en)
  end

  # --- Préférences d'affichage ------------------------------------------------

  test "a display preference persists and is applied at render time" do
    sign_in_as @user
    assert_equal "24h", @user.reload.time_format

    patch preferences_account_path, params: { user: { time_format: "12h" } }
    assert_redirected_to preferences_account_path
    assert_equal "12h", @user.reload.time_format

    # The preview reflects the persisted preference (12h -> AM/PM marker present).
    follow_redirect!
    assert_select "[data-testid=account-time-preview]", /(AM|PM)/
  end

  test "an unsupported time format is rejected" do
    sign_in_as @user
    patch preferences_account_path, params: { user: { time_format: "37h" } }
    assert_response :unprocessable_entity
    assert_equal "24h", @user.reload.time_format
  end

  # --- Notifications (« Work Can Wait », #108) --------------------------------

  test "the section nav exposes the Notifications tab" do
    sign_in_as @user
    get account_path
    assert_select "[data-testid=account-tab-notifications]", text: "Notifications"
  end

  test "the notifications page renders the three Work Can Wait blocks" do
    sign_in_as @user
    get notifications_account_path
    assert_response :success
    assert_select "[data-testid=account-notifications]"
    assert_select "[data-testid=notif-block-what]"
    assert_select "[data-testid=notif-block-how]"
    assert_select "[data-testid=notif-block-when]"
    # The global Shhh is linked, not duplicated.
    assert_select "[data-testid=notif-block-shhh]"
  end

  # L'app installée : « Sur cet appareil » dit l'état du push de CE navigateur et
  # comment installer Terranova (Dock du Mac, écran d'accueil). Hors du
  # formulaire : rien n'y passe par « Enregistrer ».
  test "the notifications page has a device block with install steps, outside the form" do
    sign_in_as @user
    get notifications_account_path
    assert_select "[data-testid=notif-block-device][data-controller~=push]" do
      assert_select "[data-testid=notif-device-state][data-push-target=state]"
      assert_select "[data-testid=notif-device-enable][data-action='push#subscribe']"
      assert_select "[data-testid=notif-device-install]", text: /Ajouter au Dock/
    end
    assert_select "form [data-testid=notif-block-device]", count: 0
    messages = JSON.parse(css_select("[data-testid=notif-block-device]").first["data-push-messages-value"])
    assert_equal I18n.t("account.notifications.device.states.denied"), messages["denied"]
  end

  # La pastille du Dock compte ce qui m'est adressé (notifications + pings).
  test "the notifications launcher carries the app badge count" do
    sign_in_as @user
    get root_path
    assert_select "#notifications_launcher[data-controller~=app-badge][data-app-badge-count-value]"
  end

  # #137 — bannière de statut + radio « Quand ? » + ordre golden des Rappels.
  test "the status banner shows notifications are on and offers to silence them" do
    sign_in_as @user
    get notifications_account_path
    assert_select "[data-testid=notif-block-shhh]", text: /#{I18n.t("account.notifications.status.enabled")}/
    assert_select "[data-testid=notif-silence]"
  end

  test "the When block is a 24/7 vs work-hours radio" do
    sign_in_as @user
    get notifications_account_path
    assert_select "[data-testid=notif-quiet-mode-always]"
    assert_select "[data-testid=notif-quiet-mode-work_hours]"
  end

  test "Reminders sit just under What (golden order), above How and When" do
    sign_in_as @user
    get notifications_account_path
    body = response.body
    assert body.index("notif-block-what") < body.index("notif-block-reminders"), "Rappels doit suivre Quoi"
    assert body.index("notif-block-reminders") < body.index("notif-block-how"), "Rappels doit précéder Comment"
    assert body.index("notif-block-reminders") < body.index("notif-block-when"), "Rappels doit précéder Quand"
  end

  test "choosing 24/7 turns quiet hours off; choosing work-hours turns them on" do
    sign_in_as @user
    patch notifications_account_path, params: { user: {
      quiet_hours_enabled: "false", notify_kinds: User::MUTABLE_NOTIFICATION_KINDS
    } }
    assert_not @user.reload.quiet_hours_enabled?

    patch notifications_account_path, params: { user: {
      quiet_hours_enabled: "true", quiet_hours_start: "21:00", quiet_hours_end: "08:00",
      notify_kinds: User::MUTABLE_NOTIFICATION_KINDS
    } }
    assert @user.reload.quiet_hours_enabled?
  end

  test "unchecking a kind mutes it; boost maps to its own column" do
    sign_in_as @user
    patch notifications_account_path, params: { user: {
      boost_notifications: "1", web_push_enabled: "1",
      notify_kinds: [ "mention", "checkin" ]
    } }
    assert_redirected_to notifications_account_path
    assert_equal I18n.t("flash.account.notifications_saved"), flash[:notice]

    @user.reload
    # Kept: mention, checkin. Muted: the rest of the mutable set.
    assert @user.notifies_kind?("mention")
    assert @user.notifies_kind?("checkin")
    assert_not @user.notifies_kind?("comment")
    assert_not @user.notifies_kind?("assignment")
    assert @user.boost_notifications?
  end

  test "saving quiet hours and turning off web push persists" do
    sign_in_as @user
    patch notifications_account_path, params: { user: {
      web_push_enabled: "0", quiet_hours_enabled: "1",
      quiet_hours_start: "21:30", quiet_hours_end: "08:00",
      notify_kinds: User::MUTABLE_NOTIFICATION_KINDS
    } }
    assert_redirected_to notifications_account_path

    @user.reload
    assert_not @user.web_push_enabled?
    assert @user.quiet_hours_enabled?
    assert_equal "21:30", @user.quiet_hours_start.strftime("%H:%M")
    assert_equal "08:00", @user.quiet_hours_end.strftime("%H:%M")
  end

  # #132 — les 3 blockers Gate 2 : portée globale, jours travaillés, rappels.
  test "the notifications page renders the scope, days and reminders blocks" do
    sign_in_as @user
    get notifications_account_path
    assert_response :success
    assert_select "[data-testid=notif-block-scope]"
    assert_select "[data-testid=notif-scope-all]"
    assert_select "[data-testid=notif-scope-mentions_only]"
    assert_select "[data-testid=notif-quiet-days]"
    assert_select "[data-testid=notif-quiet-day-1]" # lundi
    assert_select "[data-testid=notif-block-reminders]"
    assert_select "[data-testid=notif-reminder-events]"
    assert_select "[data-testid=notif-reminder-deadlines]"
  end

  test "saving scope, worked days and reminder toggles persists (#132)" do
    sign_in_as @user
    patch notifications_account_path, params: { user: {
      notification_scope: "mentions_only",
      quiet_hours_enabled: "1", quiet_hours_days: [ "1", "2", "3", "4", "5" ], # semaine only
      event_reminders: "1", deadline_reminders: "0",
      notify_kinds: User::MUTABLE_NOTIFICATION_KINDS
    } }
    assert_redirected_to notifications_account_path

    @user.reload
    assert_equal "mentions_only", @user.notification_scope
    assert @user.notification_scope_restricted?
    assert_equal [ 1, 2, 3, 4, 5 ], @user.quiet_hours_days
    assert @user.works_on?(1)      # lundi coché
    assert_not @user.works_on?(6)  # samedi non coché
    assert @user.event_reminders?
    assert_not @user.deadline_reminders?
  end

  test "a user's notification settings never touch another user (#132)" do
    sign_in_as @user
    before = @other.slice(:notification_scope, :event_reminders, :deadline_reminders)
    patch notifications_account_path, params: { user: {
      notification_scope: "mentions_only", event_reminders: "0", deadline_reminders: "0",
      notify_kinds: []
    } }
    assert_redirected_to notifications_account_path
    assert_equal before, @other.reload.slice(:notification_scope, :event_reminders, :deadline_reminders)
  end

  # --- Avatar (#76) -----------------------------------------------------------

  test "the account page shows an avatar section with initials when none is set" do
    sign_in_as @user
    get account_path
    assert_response :success
    assert_select "[data-testid=account-avatar]"
    # No uploaded image yet → the partial renders initials, not an <img>.
    assert_select "[data-testid=account-avatar] img", 0
  end

  test "a user uploads their own avatar and it renders as an image" do
    sign_in_as @user
    patch account_path, params: { user: { avatar: fixture_file_upload("avatar.png", "image/png") } }
    assert_redirected_to account_path
    assert @user.reload.avatar.attached?

    get account_path
    assert_select "[data-testid=account-avatar] img"
    assert_select "[data-testid=account-avatar-remove]"
  end

  test "uploading a non-image avatar is rejected without a 500" do
    sign_in_as @user
    patch account_path, params: { user: { avatar: fixture_file_upload("sample.txt", "text/plain") } }
    assert_response :unprocessable_entity
    assert_not @user.reload.avatar.attached?
  end

  test "a user removes their own avatar, falling back to initials" do
    @user.avatar.attach(io: file_fixture("avatar.png").open, filename: "avatar.png", content_type: "image/png")
    sign_in_as @user
    assert @user.reload.avatar.attached?

    delete avatar_account_path
    assert_redirected_to account_path
    assert_not @user.reload.avatar.attached?
  end

  # --- Isolation --------------------------------------------------------------

  test "a user can only ever edit their own account" do
    sign_in_as @user
    # There is no :id in the account routes, so the only reachable account is
    # Current.user's. Editing here must never touch @other.
    champs = %w[first_name last_name email_address locale time_format]
    other_before = @other.reload.attributes.slice(*champs)

    patch account_path, params: { user: { first_name: "Hijacker" } }
    assert_redirected_to account_path

    assert_equal other_before, @other.reload.attributes.slice(*champs)
    assert_equal "Hijacker", @user.reload.first_name
  end

  # --- Régression : le reset par token doit toujours marcher ------------------

  test "the existing forgot-password reset flow still works" do
    # Unauthenticated reset by token (passwords_controller) — untouched by #26.
    token = @user.password_reset_token
    assert_changes -> { @user.reload.password_digest } do
      put password_path(token), params: { password: "reset-pw", password_confirmation: "reset-pw" }
      assert_redirected_to new_session_path
    end
    # The reset deliberately destroys all sessions (unlike the connected change).
    assert_equal 0, @user.reload.sessions.count
    assert @user.authenticate("reset-pw")
  end
end
