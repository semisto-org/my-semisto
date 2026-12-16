require "test_helper"

# #1179 (ISC-1122/1123) — LA FRAÎCHEUR MY SEMISTO : LA DONNÉE QUI N'EXISTAIT PAS.
#
# Avant cette issue, la dernière visite d'un membre au portail n'était
# enregistrée NULLE PART : `sign_in_member` posait un cookie signé et rien
# d'autre, et la table `members` n'avait aucune colonne de fraîcheur
# (`users.last_seen_at` existe, mais c'est l'app interne). L'écran des porteurs
# d'un projet design pose la question « ce porteur se sert-il de sa page » — il
# fallait donc écrire la réponse quelque part.
#
# Trois comportements, trois tests, parce qu'ils peuvent casser séparément :
# la pose, l'étranglement à l'heure, et le SILENCE en prise d'identité.
class MySemistoLastSeenTest < ActionDispatch::IntegrationTest
  setup do
    MySemisto::AuthThrottle.reset!
    @member = members(:one_member) # adhérent du hub wallonie → portail atteignable
    @member.update_column(:last_seen_at, nil)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def entrer_au_portail!(member = @member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  test "une requête authentifiée au portail pose la dernière visite" do
    entrer_au_portail!
    assert_nil @member.reload.last_seen_at, "le login seul ne dit encore rien d'une VISITE"

    get "/my"
    assert_redirected_to "/app" # la visite se pose avant que l'accueil renvoie vers l'app
    assert_not_nil @member.reload.last_seen_at
    assert_in_delta Time.current, @member.last_seen_at, 5.seconds
  end

  test "une seconde requête dans l'heure ne réécrit pas la dernière visite" do
    entrer_au_portail!
    get "/my"
    pose = @member.reload.last_seen_at
    assert_not_nil pose

    # Une écriture par requête sur chaque page du portail serait une régression
    # de perf pour une donnée qu'on lit à la journée.
    travel 30.minutes do
      get "/my"
      assert_redirected_to "/app"
      assert_equal pose, @member.reload.last_seen_at
    end

    # Au-delà de l'heure, la visite est une NOUVELLE visite.
    travel 2.hours do
      get "/my"
      assert_operator @member.reload.last_seen_at, :>, pose
    end
  end

  test "une visite en prise d'identité n'écrit rien, même sur une fraîcheur périmée" do
    vieille = 30.days.ago.change(usec: 0)
    @member.update_column(:last_seen_at, vieille)

    # La porte d'impersonation du portail : le jeton pose le cookie dédié.
    get "/my/auth/verify", params: { token: MySemisto::Token.generate_impersonation_token(@member) }
    get "/my", params: { ancienne: 1 }
    assert_response :success # la page v1 du membre, lue en prise d'identité

    # Un admin qui ouvre le portail au nom de quelqu'un ne fabrique pas une
    # visite qui n'a pas eu lieu — sinon la donnée mentirait exactement là où on
    # la consulte, sur la carte du porteur.
    assert_equal vieille, @member.reload.last_seen_at
  end

  test "la colonne existe, nullable, et vaut nil tant que personne n'est revenu" do
    colonne = Member.columns_hash["last_seen_at"]
    assert_not_nil colonne, "members.last_seen_at manque — la migration n'a pas été jouée"
    assert_equal :datetime, colonne.type
    assert colonne.null, "la colonne doit rester nullable : vide veut dire « jamais venu »"
    assert_nil Member.create!(email: "neuf-1179@example.com", name: "Neuf", locale: "fr").last_seen_at
  end
end
