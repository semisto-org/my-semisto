require "test_helper"

# ISC-1556→1561 — la mécanique de la connexion sans mot de passe, au modèle.
class LoginCodeTest < ActiveSupport::TestCase
  setup { @user = users(:one) }

  test "ISC-1556 — ni le lien ni le code ne sont en base en clair" do
    issued = LoginCode.issue_for(@user)
    record = issued.login_code.reload

    assert_match(/\A\d{6}\z/, issued.code)
    assert_operator issued.token.length, :>=, 43, "256 bits d'aléa en base64 url"
    refute_includes record.attributes.values.map(&:to_s), issued.token
    refute_includes record.attributes.values.map(&:to_s), issued.code
    assert_equal OpenSSL::Digest::SHA256.hexdigest(issued.token), record.token_digest
    # Le code n'est PAS un SHA-256 nu (un million d'essais hors ligne suffiraient) :
    refute_equal OpenSSL::Digest::SHA256.hexdigest(issued.code), record.code_digest
  end

  test "ISC-1558 — le lien est à usage unique" do
    issued = LoginCode.issue_for(@user)

    assert_equal @user, LoginCode.redeem_token(issued.token)
    assert_nil LoginCode.redeem_token(issued.token), "un second usage du même lien est refusé"
  end

  test "ISC-1558 — le code est à usage unique, et son usage éteint aussi le lien" do
    issued = LoginCode.issue_for(@user)

    assert_equal @user, LoginCode.redeem_code(@user.email_address, issued.code)
    assert_nil LoginCode.redeem_code(@user.email_address, issued.code)
    assert_nil LoginCode.redeem_token(issued.token), "lien et code sont deux clés de la MÊME porte"
  end

  test "ISC-1558 — une nouvelle demande éteint la précédente" do
    ancienne = LoginCode.issue_for(@user)
    nouvelle = LoginCode.issue_for(@user)

    assert_nil LoginCode.find_live_by_token(ancienne.token)
    assert_nil LoginCode.redeem_code(@user.email_address, ancienne.code) unless ancienne.code == nouvelle.code
    assert_equal @user, LoginCode.redeem_token(nouvelle.token)
  end

  # 2026-12-16 (Michael) : 2 heures, au lieu de 15 minutes.
  test "ISC-1559 — lien et code expirent au bout de 2 heures" do
    issued = LoginCode.issue_for(@user)

    travel 119.minutes do
      assert LoginCode.find_live_by_token(issued.token), "encore bon à 1 h 59"
    end
    travel 121.minutes do
      assert_nil LoginCode.find_live_by_token(issued.token)
      assert_nil LoginCode.redeem_token(issued.token)
      assert_nil LoginCode.redeem_code(@user.email_address, issued.code)
    end
  end

  test "ISC-1560 — le code est borné à 5 essais, le bon code ne passe plus au 6e" do
    issued = LoginCode.issue_for(@user)
    faux = issued.code == "000000" ? "111111" : "000000"

    LoginCode::MAX_ATTEMPTS.times { assert_nil LoginCode.redeem_code(@user.email_address, faux) }

    assert issued.login_code.reload.code_exhausted?
    assert_nil LoginCode.redeem_code(@user.email_address, issued.code), "épuisé : même le bon code est refusé"
  end

  test "ISC-1560 — l'épuisement du code ne tue pas le lien (sinon n'importe qui bloquerait la connexion d'autrui)" do
    issued = LoginCode.issue_for(@user)
    faux = issued.code == "000000" ? "111111" : "000000"
    LoginCode::MAX_ATTEMPTS.times { LoginCode.redeem_code(@user.email_address, faux) }

    assert_equal @user, LoginCode.redeem_token(issued.token)
  end

  test "ISC-1560 — le 5e essai peut encore être le bon ; le compteur compte les essais, pas les échecs" do
    issued = LoginCode.issue_for(@user)
    faux = issued.code == "000000" ? "111111" : "000000"
    (LoginCode::MAX_ATTEMPTS - 1).times { LoginCode.redeem_code(@user.email_address, faux) }

    assert_equal @user, LoginCode.redeem_code(@user.email_address, issued.code)
  end

  test "ISC-1560 — le code est lié à l'adresse : le bon code sur un autre compte ne passe pas" do
    issued = LoginCode.issue_for(@user)
    autre = LoginCode.issue_for(users(:two))
    autre = LoginCode.issue_for(users(:two)) while autre.code == issued.code # une chance sur un million

    assert_nil LoginCode.redeem_code(users(:two).email_address, issued.code)
    assert_equal @user, LoginCode.redeem_code(@user.email_address, issued.code)
  end

  test "ISC-1560 — le code tolère espaces et casse de l'adresse" do
    issued = LoginCode.issue_for(@user)
    saisi = "#{issued.code[0, 3]} #{issued.code[3, 3]}"

    assert_equal @user, LoginCode.redeem_code("  #{@user.email_address.upcase} ", saisi)
  end

  test "ISC-1555 — plafond de 5 demandes par compte et par heure" do
    LoginCode::MAX_PER_HOUR.times { assert LoginCode.issue_for(@user) }
    assert_nil LoginCode.issue_for(@user), "la 6e demande de l'heure n'émet rien"

    travel 61.minutes do
      assert LoginCode.issue_for(@user), "l'heure passée, on peut redemander"
    end
  end

  test "ISC-1561 — une IA n'obtient jamais de demande, et une ligne forgée pour elle ne s'ouvre pas" do
    nova = User.nova
    assert_nil LoginCode.issue_for(nova)

    token = SecureRandom.urlsafe_base64(32)
    nova.login_codes.create!(token_digest: LoginCode.digest_token(token),
                             code_digest: LoginCode.digest_code(nova, "123456"),
                             expires_at: 10.minutes.from_now)
    assert_nil LoginCode.find_live_by_token(token)
    assert_nil LoginCode.redeem_token(token)
    assert_nil LoginCode.redeem_code(nova.email_address, "123456")
  end

  test "ISC-1558 — une connexion par un lien éteint toutes les autres demandes vivantes du compte" do
    issued = LoginCode.issue_for(@user)
    # Une ligne vivante qui aurait échappé à la relève (course entre deux envois).
    token = SecureRandom.urlsafe_base64(32)
    @user.login_codes.create!(token_digest: LoginCode.digest_token(token),
                              code_digest: LoginCode.digest_code(@user, "123456"),
                              expires_at: 10.minutes.from_now)

    assert_equal @user, LoginCode.redeem_token(issued.token)
    assert_nil LoginCode.redeem_token(token)
  end

  # Relecture de sécurité (PR #1407) — sans budget PAR COMPTE, chaque nouvelle
  # demande remettait le compteur à zéro : 5 essais × 5 demandes par heure,
  # 25 essais par heure et par compte, de quoi prendre UN compte quelconque en
  # pulvérisant sur quelques centaines.
  test "ISC-1560 — 10 essais de code par compte sur 24 h, toutes demandes confondues ; le lien survit" do
    3.times do
      issued = LoginCode.issue_for(@user)
      faux = issued.code == "000000" ? "111111" : "000000"
      LoginCode::MAX_ATTEMPTS.times { assert_nil LoginCode.redeem_code(@user.email_address, faux) }
    end

    quatrieme = LoginCode.issue_for(@user)
    assert quatrieme, "la demande elle-même reste possible (4 dans l'heure)"
    assert_nil LoginCode.redeem_code(@user.email_address, quatrieme.code), "budget du jour épuisé : même le bon code est refusé"
    assert_equal @user, LoginCode.redeem_token(quatrieme.token), "le LIEN de la 4e demande marche toujours"
  end

  test "ISC-1560 — le budget d'essais se reconstitue après 24 h" do
    2.times do
      issued = LoginCode.issue_for(@user)
      faux = issued.code == "000000" ? "111111" : "000000"
      LoginCode::MAX_ATTEMPTS.times { LoginCode.redeem_code(@user.email_address, faux) }
    end

    travel 25.hours do
      issued = LoginCode.issue_for(@user)
      assert_equal @user, LoginCode.redeem_code(@user.email_address, issued.code)
    end
  end

  test "ISC-1555 — plafond de 10 demandes par compte sur 24 h, en plus des 5 par heure" do
    debut = Time.current
    LoginCode::MAX_PER_HOUR.times { assert LoginCode.issue_for(@user) }
    travel_to(debut + 61.minutes) { LoginCode::MAX_PER_HOUR.times { assert LoginCode.issue_for(@user) } }
    travel_to(debut + 122.minutes) do
      assert_nil LoginCode.issue_for(@user), "la 11e demande des 24 h n'émet rien"
    end
  end

  # Relecture de sécurité (PR #1407) — deux demandes simultanées lisaient chacune
  # « rien de vivant, sous le plafond », puis créaient chacune leur ligne : deux
  # codes vivants, et un plafond franchi. L'émission verrouille la ligne `users`
  # AVANT de compter : la seconde attend que la première ait fini.
  test "ISC-1558 — l'émission verrouille le compte avant de compter et d'éteindre" do
    requetes = []
    abonnement = ActiveSupport::Notifications.subscribe("sql.active_record") { |*, p| requetes << p[:sql] }
    LoginCode.issue_for(@user)
    ActiveSupport::Notifications.unsubscribe(abonnement)

    verrou = requetes.index { |q| q.match?(/FROM "users".*FOR UPDATE/m) }
    comptage = requetes.index { |q| q.match?(/SELECT COUNT\(\*\) FROM "login_codes"/) }
    assert verrou, "aucun SELECT … FOR UPDATE sur users : #{requetes.grep(/users|login_codes/).inspect}"
    assert comptage, "le plafond n'est pas compté"
    assert_operator verrou, :<, comptage, "le verrou doit précéder le comptage du plafond"
  end

  test "la fusion de comptes jette les demandes de l'absorbé" do
    assert_includes UserMerge::DISCARDS, "login_codes.user_id"
  end
end
