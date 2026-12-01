require "test_helper"

# #812 — inviter, pour de vrai.
#
# Le formulaire ne traitait qu'UN email : inviter les huit membres d'un pôle
# demandait huit allers-retours. Il n'y avait pas de mot d'accompagnement. Et
# l'email envoyé était un `PasswordsMailer.reset` NU — un lien de
# réinitialisation, sans un mot sur qui invitait, où, ni pourquoi ; reçu par
# quelqu'un qui n'a jamais entendu parler de Terranova, c'est indistinguable d'un
# phishing. Enfin, rien ne proposait de mettre les nouveaux venus dans un projet :
# ils ouvraient une application vide.
class HubInvitationsTest < ActionDispatch::IntegrationTest
  # La période calme (ISC-614) court jusqu'au 4 septembre 2026 : pour observer un
  # email il faut se placer APRÈS, sinon la garde le tait — et c'est ce qu'on veut.
  APRES = Date.new(2026, 9, 10)
  PENDANT = Date.new(2026, 8, 20)

  setup do
    @admin = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @admin
    post switch_hub_path(@hub)
  end

  # ── Plusieurs invités d'un coup ─────────────────────────────────────────────
  test "trois invités d'un coup : trois comptes, trois adhésions au hub" do
    assert_difference -> { User.count }, 3 do
      post hub_settings_people_path, params: {
        invitees: [ { name: "Anne Dubois", email_address: "anne@example.com" },
                    { name: "Luc Martin", email_address: "luc@example.com" },
                    { name: "Zoé Colin", email_address: "zoe@example.com" } ],
        role: "member"
      }
    end

    %w[anne@example.com luc@example.com zoe@example.com].each do |email|
      user = User.find_by!(email_address: email)
      assert @hub.memberships.exists?(user: user), "#{email} est membre du hub"
    end
  end

  test "les lignes vides du formulaire ne créent personne" do
    assert_difference -> { User.count }, 1 do
      post hub_settings_people_path, params: {
        invitees: [ { name: "Anne Dubois", email_address: "anne@example.com" },
                    { name: "", email_address: "" },
                    { name: "Ligne sans email", email_address: "  " } ],
        role: "member"
      }
    end
  end

  test "aucun email valide : personne n'est créé et l'écran le dit" do
    assert_no_difference -> { User.count } do
      post hub_settings_people_path, params: { invitees: [ { name: "Fantôme", email_address: "" } ], role: "member" }
    end
    assert_redirected_to hub_settings_people_path
    assert flash[:alert].present?
  end

  # L'ancienne forme à un seul `user[...]` reste postée par d'autres écrans et par
  # des tests existants : la casser pour changer CE formulaire serait payer deux fois.
  test "l'ancienne forme à un seul invité fonctionne toujours" do
    assert_difference -> { User.count }, 1 do
      post hub_settings_people_path, params: { user: { name: "Solo", email_address: "solo@example.com" }, role: "member" }
    end
    assert @hub.memberships.exists?(user: User.find_by!(email_address: "solo@example.com"))
  end

  # ── L'email d'invitation ────────────────────────────────────────────────────
  test "chaque invité reçoit l'invitation dédiée, avec la note d'accompagnement" do
    travel_to APRES do
      assert_enqueued_emails 2 do
        post hub_settings_people_path, params: {
          invitees: [ { name: "Anne Dubois", email_address: "anne@example.com" },
                      { name: "Luc Martin", email_address: "luc@example.com" } ],
          note: "On se voit lundi aux 4 Sources pour la mise en route.",
          role: "member"
        }
      end

      courrier = InvitationMailer.invite(User.find_by!(email_address: "anne@example.com"), @hub, @admin,
                                         "On se voit lundi aux 4 Sources pour la mise en route.")
      corps = corps_de(courrier)
      assert_equal [ "anne@example.com" ], courrier.to
      assert_match @hub.name, courrier.subject
      assert_match @admin.display_name, corps, "l'invitation dit QUI invite"
      assert_match @hub.name, corps, "…et OÙ"
      assert_match "On se voit lundi aux 4 Sources", corps, "…et son mot d'accompagnement"
    end
  end

  test "l'invitation part sans note, et n'en invente pas" do
    travel_to APRES do
      post hub_settings_people_path, params: {
        invitees: [ { name: "Anne Dubois", email_address: "anne@example.com" } ], role: "member"
      }
      courrier = InvitationMailer.invite(User.find_by!(email_address: "anne@example.com"), @hub, @admin, nil)
      assert_match @admin.display_name, corps_de(courrier)
    end
  end

  # ISC-614 — la garde de la période calme est INCHANGÉE : seul le contenu du
  # message a changé, pas la règle qui décide s'il part.
  test "période calme : les invitations restent muettes" do
    travel_to PENDANT do
      assert_no_enqueued_emails do
        post hub_settings_people_path, params: {
          invitees: [ { name: "Anne Dubois", email_address: "anne-calme@example.com" } ],
          note: "Un mot qui ne partira pas.", role: "member"
        }
      end
      assert User.exists?(email_address: "anne-calme@example.com"), "le compte naît quand même"
    end
  end

  test "quelqu'un qui a déjà un compte ne reçoit pas d'invitation" do
    travel_to APRES do
      @hub.memberships.find_by(user: users(:two))&.destroy

      assert_no_enqueued_emails do
        post hub_settings_people_path, params: {
          invitees: [ { name: users(:two).full_name, email_address: users(:two).email_address } ], role: "member"
        }
      end
      assert @hub.memberships.exists?(user: users(:two)), "il rejoint quand même le hub"
    end
  end

  # ── L'étape « dans quels projets ? » ────────────────────────────────────────
  test "après l'invitation, on atterrit sur l'étape d'affectation aux projets" do
    post hub_settings_people_path, params: {
      invitees: [ { name: "Anne Dubois", email_address: "anne@example.com" } ], role: "member"
    }
    anne = User.find_by!(email_address: "anne@example.com")
    assert_redirected_to new_hub_settings_invitation_assignment_path(user_ids: [ anne.id ])

    projet = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @admin)
    follow_redirect!
    assert_response :success
    assert_select "[data-testid=invite-assign-project]", minimum: 1
    assert_match projet.name, response.body
    assert_select "[data-testid=invite-assign-skip]", 1, "l'étape est toujours sautable"
  end

  test "cocher des projets y pose les nouveaux venus" do
    anne = invite!("anne@example.com")
    luc = invite!("luc@example.com")
    verger = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @admin)
    cursus = Project.create!(hub: @hub, name: "Cursus 2027", kind: "circle", creator: @admin)
    dehors = Project.create!(hub: @hub, name: "Pas coché", kind: "circle", creator: @admin)

    post hub_settings_invitation_assignments_path,
         params: { user_ids: [ anne.id, luc.id ], project_ids: [ verger.id, cursus.id ] }
    assert_redirected_to hub_settings_people_path

    [ verger, cursus ].each do |projet|
      assert_includes projet.members, anne
      assert_includes projet.members, luc
    end
    assert_not_includes dehors.members, anne
  end

  # La porte à ne pas laisser ouverte : cet écran ne doit pas servir à glisser
  # n'importe quel compte du réseau dans les projets de ce hub.
  test "un user_id forgé hors du hub est ignoré" do
    etranger = User.create!(full_name: "Étranger", email_address: "etranger@example.com", password: SecureRandom.hex(16))
    projet = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @admin)

    post hub_settings_invitation_assignments_path,
         params: { user_ids: [ etranger.id ], project_ids: [ projet.id ] }

    assert_not_includes projet.members, etranger
  end

  test "un non-admin n'atteint pas l'étape d'affectation" do
    sign_in_as users(:two)
    post switch_hub_path(@hub)

    get new_hub_settings_invitation_assignment_path(user_ids: [ users(:two).id ])
    assert_response :redirect
  end

  test "le formulaire d'invitation porte plusieurs lignes et la note" do
    get hub_settings_people_path
    assert_response :success
    assert_select "[data-testid=invitee-add]", 1
    assert_select "[data-testid=invite-note]", 1
    assert_select "[data-testid=invitee-email]", minimum: 1
  end

  # ── #1187 — le lien d'invitation vit 10 jours ───────────────────────────────
  #
  # On est invité PARCE QU'UN AUTRE a agi : le destinataire n'est pas devant son
  # écran quand l'email part, il peut n'ouvrir sa boîte que le lendemain. Les 15
  # minutes du jeton de reset de Rails lui livraient un lien déjà mort.
  test "le lien d'invitation ouvre encore l'écran neuf jours après l'envoi" do
    travel_to APRES do
      jeton = invite!("anne@example.com").invitation_token
      travel 9.days
      get edit_password_path(jeton)
      assert_response :success
    end
  end

  test "le lien d'invitation ne pose plus de mot de passe passé dix jours" do
    travel_to APRES do
      jeton = invite!("anne@example.com").invitation_token
      travel 10.days + 1.minute
      get edit_password_path(jeton)
      assert_response :success
      assert_select "h1", "Ce lien a expiré"
      assert_select "[data-testid=resend-invitation]", 1
    end
  end

  # Une fenêtre longue ne veut pas dire un lien réutilisable : le sel du digest
  # est dans la charge utile du jeton, poser le mot de passe le tue.
  test "le lien d'invitation ne sert qu'une fois" do
    travel_to APRES do
      jeton = invite!("anne@example.com").invitation_token
      put password_path(jeton), params: { password: "motdepasse", password_confirmation: "motdepasse" }
      assert_redirected_to new_session_path

      get edit_password_path(jeton)
      assert_redirected_to new_session_path
      follow_redirect!
      assert_select "div", /déjà actif/, "on ne renvoie pas vers « mot de passe oublié » un compte qui existe"
    end
  end

  # ── #1187 b — cliquer trop tard ne doit rien demander à comprendre ───────────
  #
  # Le jeton périmé reste LISIBLE (signature d'un an, validité de 10 jours) :
  # l'écran sait donc qui est là, et un bouton remplace le détour par « mot de
  # passe oublié » — où il aurait fallu retaper son adresse et deviner qu'un
  # mot de passe jamais posé peut être « oublié ».
  test "un clic sur le lien périmé suffit à en recevoir un neuf" do
    travel_to APRES do
      jeton = invite!("anne@example.com").invitation_token
      travel 10.days + 1.minute
      get edit_password_path(jeton)

      assert_enqueued_email_with PasswordsMailer, :reset,
                                 args: [ User.find_by!(email_address: "anne@example.com"), { from_admin: true } ] do
        post resend_password_path(jeton)
      end
      assert_redirected_to new_session_path
      follow_redirect!
      assert_select "div", /anne@example\.com/, "l'écran dit OÙ le lien est parti"
    end
  end

  # Le lien reposté est un vrai lien neuf : il rouvre l'écran du mot de passe.
  test "le lien reposté remet la personne sur les rails" do
    travel_to APRES do
      invitee = invite!("anne@example.com")
      travel 10.days + 1.minute
      post resend_password_path(invitee.invitation_token)

      get edit_password_path(invitee.reload.invitation_token)
      assert_response :success
      assert_select "h1", "Modifier ton mot de passe"
    end
  end

  test "un jeton illisible retombe sur le formulaire générique" do
    get edit_password_path("n-importe-quoi")
    assert_redirected_to new_password_path
  end

  test "on ne peut pas reposter un lien depuis un jeton illisible" do
    assert_no_enqueued_emails do
      post resend_password_path("n-importe-quoi")
    end
    assert_redirected_to new_password_path
  end

  test "l'email d'invitation annonce la durée qu'il a vraiment" do
    travel_to APRES do
      courrier = InvitationMailer.invite(invite!("anne@example.com"), @hub, @admin, nil)
      assert_match "10 jours", corps_de(courrier)
    end
  end

  private

  # Un mail multipart : `body.to_s` ne rend que le conteneur MIME. On lit les
  # DEUX parts, pour que la version texte soit couverte comme la version HTML —
  # c'est celle que voient les clients qui refusent le HTML.
  def corps_de(courrier)
    courrier.parts.presence&.map { |p| p.body.to_s }&.join("\n") || courrier.body.to_s
  end

  def invite!(email)
    post hub_settings_people_path, params: { invitees: [ { name: email.split("@").first, email_address: email } ], role: "member" }
    User.find_by!(email_address: email)
  end
end
