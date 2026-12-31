require "test_helper"

# ISC-614 — la PÉRIODE CALME avant l'arrivée des membres (demande Michael,
# 2026-08-19) : pendant la configuration des projets et tâches, aucun email de
# notification ne part vers un membre autre que Michael, jusqu'au 4 septembre
# 2026 inclus. Deux canaux vivants pendant la config, tous deux gardés :
# l'invitation projet et le lien de connexion automatique à la création d'un
# membre — et, depuis le 2026-08-20, le TROISIÈME : « Créer le compte » de
# l'écran Administratio › Membres, resté sans garde à l'origine alors que son
# propre commentaire annonçait « même mécanique » que Réglages › Personnes.
# Le geste DÉLIBÉRÉ « Envoyer un lien de connexion » reste vivant, et
# la levée est automatique le 5/09 — un silence qui survivrait à sa raison
# serait pire que le bruit qu'il évite.
class QuietEmailPeriodTest < ActionDispatch::IntegrationTest
  DURING = Date.new(2026, 8, 25)
  AFTER = Date.new(2026, 9, 5)

  setup do
    @admin = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Rentrée", kind: "circle", creator: @admin)
    @project.project_memberships.find_or_create_by!(user: @admin)
  end

  def connected
    sign_in_as @admin
    post switch_hub_path(@hub)
  end

  # L'écran Membres vit derrière l'interface Administratio.
  def administratio_access!
    InterfaceGrant.find_or_create_by!(user: @admin, interface: "administratio", hub: @hub)
  end

  def former_membership!(name, email)
    member = Member.create!(name: name, email: email, locale: "fr")
    @hub.member_enrollments.create!(member: member, structure: @hub.structures.first,
                                    membership_type: "adherent", joined_on: Date.new(2023, 1, 1))
  end

  test "période calme : l'invitation projet se tait, l'accès est quand même donné" do
    travel_to DURING do
      connected
      assert_no_emails do
        post project_people_path(@project), params: { email_address: "membre-calme@example.com", role: "member" }
      end
      invited = User.find_by(email_address: "membre-calme@example.com")
      assert @project.members.exists?(invited.id), "l'accès projet est donné malgré le silence"
    end
  end

  # #780 — l'invitation est passée au LOT ; la garde de la période calme doit
  # tenir sur CE chemin-là aussi, personne par personne. Un silence qui ne
  # survit pas à une refonte du formulaire n'est pas un silence.
  test "période calme : un LOT d'invitations se tait, et tout le monde entre quand même" do
    travel_to DURING do
      connected
      other = User.create!(email_address: "lot-calme@example.com", full_name: "Lot Calme", password: "secret123")
      @hub.memberships.create!(user: other, role: "member")
      assert_no_emails do
        post project_people_path(@project),
             params: { user_ids: [ other.id ], emails: [ "nouvelle-calme@example.com" ], role: "member" }
      end
      assert @project.members.exists?(other.id)
      assert @project.members.exists?(User.find_by(email_address: "nouvelle-calme@example.com").id)
    end
  end

  test "période calme : créer un membre n'envoie pas le lien de connexion automatique" do
    travel_to DURING do
      connected
      assert_no_enqueued_emails do
        post hub_settings_people_path, params: { user: { name: "Recrue Calme", email_address: "recrue-calme@example.com" }, role: "member" }
      end
      assert User.exists?(email_address: "recrue-calme@example.com")
    end
  end

  # 2026-08-20 — Michael doit créer les comptes d'anciens membres (Arnaud, Coralie,
  # Teresa) pour porter leurs heures legacy. Un « lien de connexion » atterrissant
  # chez un ancien serait exactement le bruit que la période calme évite.
  test "période calme : « Créer le compte » depuis Membres n'envoie rien" do
    travel_to DURING do
      connected
      administratio_access!
      enrollment = former_membership!("Coralie Morelle", "coralie-ancienne@example.com")

      assert_no_enqueued_emails do
        post create_user_account_administratio_member_path(enrollment)
      end
      assert User.exists?(email_address: "coralie-ancienne@example.com"), "le compte est créé malgré le silence"
    end
  end

  test "après le 4 septembre : « Créer le compte » renvoie le lien de connexion" do
    travel_to AFTER do
      connected
      administratio_access!
      enrollment = former_membership!("Teresa Bellini", "teresa-ancienne@example.com")

      assert_enqueued_emails 1 do
        post create_user_account_administratio_member_path(enrollment)
      end
    end
  end

  test "période calme : Michael reste servi (exempté)" do
    travel_to DURING do
      connected
      assert_emails 1 do
        post project_people_path(@project), params: { email_address: "michael@brasseur.exemple.org", role: "admin" }
      end
    end
  end

  test "période calme : « Envoyer un lien de connexion » (geste délibéré) reste vivant" do
    travel_to DURING do
      connected
      membership = @hub.memberships.find_by(user: users(:two)) ||
                   @hub.memberships.create!(user: users(:two), role: "member")
      assert_enqueued_email_with PasswordsMailer, :reset, args: [ users(:two), { from_admin: true } ] do
        post login_link_hub_settings_person_path(membership)
      end
    end
  end

  test "après le 4 septembre : l'invitation projet repart toute seule" do
    travel_to AFTER do
      connected
      assert_emails 1 do
        post project_people_path(@project), params: { email_address: "membre-rentre@example.com", role: "member" }
      end
    end
  end
end
